#import "MTTextViewerController.h"
#include <string.h>
#import "MTRootFS.h"
#import "MTZipEdit.h"
#import "MTAlertCenter.h"
#import "MTFileVectorIcon.h"
#import "MTTheme.h"
#import "MTAndroidBackLink.h"
#import "MTWebViewController.h"
#import "MTMaterialRipple.h"

static const long long kMaxEditableSize = 2 * 1024 * 1024;
static const NSUInteger kMTWindowLines = 1200;   // 大文件窗口行数（可编辑窗口）
static const CGFloat kGutterW = 28.0;   // 截图比例 78/1080 ≈ 7.2%，375pt 屏约 27pt

@interface MTGutterView : UIView
@property (nonatomic, strong) UIFont *numFont;
@property (nonatomic, strong) UIColor *numColor;
@property (nonatomic, assign) NSInteger lineCount;
@property (nonatomic, copy) NSArray<NSNumber *> *lineTops;   // 每个逻辑行首行的 y（自动换行后仍对齐）
@property (nonatomic, assign) CGFloat lineHeight;
@property (nonatomic, assign) CGFloat offsetY;
@property (nonatomic, assign) NSInteger firstLineNumber;   // 大文件窗口模式下窗口首行的真实行号
@property (nonatomic, assign) CGFloat gutterW;               // 行号栏宽度（按位数自适应）
@end

@implementation MTGutterView
- (void)drawRect:(CGRect)rect {
    if (!self.numFont || self.lineCount <= 0) return;
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
    ps.alignment = NSTextAlignmentRight;
    NSDictionary *attrs = @{NSFontAttributeName: self.numFont,
                            NSForegroundColorAttributeName: self.numColor ?: [UIColor grayColor],
                            NSParagraphStyleAttributeName: ps};
    CGFloat h = self.lineHeight;
    CGFloat top = self.offsetY;
    CGFloat right = CGRectGetWidth(self.bounds) - 5.0;
    if (self.lineTops.count == 0) {
        CGFloat top0 = top;
        NSInteger first0 = MAX(0, (NSInteger)floor(-top0 / h));
        NSInteger last0 = MIN(self.lineCount - 1, (NSInteger)ceil((CGRectGetHeight(self.bounds) - top0) / h));
        for (NSInteger i = first0; i <= last0; i++) {
            NSString *str = [NSString stringWithFormat:@"%ld", (long)(i + MAX(1, self.firstLineNumber))];
            CGSize sz = [str sizeWithAttributes:attrs];
            if (sz.width <= right) [str drawAtPoint:CGPointMake(right - sz.width, top0 + i * h) withAttributes:attrs];
            else [str drawAtPoint:CGPointMake(0, top0 + i * h) withAttributes:attrs];
        }
        return;
    }
    for (NSInteger i = 0; i < (NSInteger)self.lineTops.count; i++) {
        CGFloat y = top + [self.lineTops[i] doubleValue];
        if (y + h < -h || y > CGRectGetHeight(self.bounds)) continue;
        NSString *str = [NSString stringWithFormat:@"%ld", (long)(i + MAX(1, self.firstLineNumber))];
        CGSize sz = [str sizeWithAttributes:attrs];
        CGFloat x = right - sz.width;
        if (x < 0) x = 0;      // 行号太宽就贴左画全，宁可靠边也不截断
        [str drawAtPoint:CGPointMake(x, y) withAttributes:attrs];
    }
}
@end

static UIColor *MTEdColor(NSUInteger rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0 alpha:1.0];
}


// 大文件右侧缩略进度条：拖动直接跳行
@interface MTWinThumbView : UIView
@property (nonatomic, copy) void (^onDrag)(CGFloat frac);
@property (nonatomic, assign) CGFloat frac;
@end

@implementation MTWinThumbView {
    UIPanGestureRecognizer *_pan;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor colorWithWhite:0.72 alpha:0.42];
        self.layer.cornerRadius = 2.0;
        self.userInteractionEnabled = YES;
        _pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(mtHandlePan:)];
        [self addGestureRecognizer:_pan];
    }
    return self;
}
- (void)mtHandlePan:(UIPanGestureRecognizer *)g {
    UIView *sup = self.superview;
    if (!sup) return;
    CGPoint p = [g locationInView:sup];
    CGFloat trackTop = self.frame.origin.y - (self.frame.origin.y - 24.0);
    CGFloat inner = (p.y - self.frame.size.height / 2.0);
    CGFloat span = MAX(1.0, sup.bounds.size.height - self.frame.size.height);
    CGFloat frac = MAX(0.0, MIN(1.0, inner / span));
    (void)trackTop;
    self.frac = frac;
    if (self.onDrag) self.onDrag(frac);
}
@end

@interface MTTextViewerController () <UITextViewDelegate, MTBackable>
@property (nonatomic, assign) BOOL layingGutter;
@property (nonatomic, copy) NSString *path;
@property (nonatomic, strong) UITextView *textView;
@property (nonatomic, strong) MTGutterView *gutterView;
@property (nonatomic, strong) UIView *gutter;
@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UIView *infoBar;
@property (nonatomic, strong) UILabel *infoLabel;
@property (nonatomic, strong) UIView *symBar;
@property (nonatomic, assign) BOOL readOnly;
@property (nonatomic, assign) BOOL forceHex;
@property (nonatomic, assign) BOOL wrapOn;
@property (nonatomic, assign) BOOL smooth;
@property (nonatomic, assign) BOOL pinned;
@property (nonatomic, assign) BOOL dirty;
@property (nonatomic, assign) CGFloat lineH;
@property (nonatomic, assign) CGFloat topH;
@property (nonatomic, assign) CGFloat kbOverlap;
@property (nonatomic, assign) NSRange curLineRange;
@property (nonatomic, assign) BOOL highlighting;
@property (nonatomic, strong) dispatch_block_t highlightBlock;

// 大文件窗口模式
@property (nonatomic, assign) BOOL windowed;
@property (nonatomic, assign, getter=isWindowing) BOOL windowing;   // 程序性改文本时置位，避免误判
@property (nonatomic, assign) unsigned long long fileSizeBytes;
@property (nonatomic, assign) unsigned long long workSize;
@property (nonatomic, strong) NSMutableData *lineOffs;              // 工作副本里的行首字节偏移
@property (nonatomic, copy) NSString *workPath;                     // tmp 工作副本
@property (nonatomic, assign) unsigned long long winStartByte;
@property (nonatomic, assign) unsigned long long winEndByte;
@property (nonatomic, assign) NSUInteger winFirstLine;
@property (nonatomic, assign) NSUInteger winLineCount;
@property (nonatomic, copy) NSString *winOrig;
@property (nonatomic, strong) UIView *thumb;
@property (nonatomic, assign) CFTimeInterval suppressShiftUntil;   // 换窗口后短暂抑制边界触发，避免连环翻页
@end

@implementation MTTextViewerController

- (instancetype)initWithPath:(NSString *)path {
    return [self initWithPath:path forceHex:NO];
}

- (instancetype)initWithPath:(NSString *)path forceHex:(BOOL)forceHex {
    self = [super init];
    if (self) {
        _path = [path copy];
        _forceHex = forceHex;
        _wrapOn = YES;
        _curLineRange = NSMakeRange(NSNotFound, 0);
        self.title = path.lastPathComponent;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [MTTheme bg];
    if (self.navigationController) self.navigationController.navigationBarHidden = YES;

    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    CGFloat fs = [ud objectForKey:@"mt_text_size"] ? [ud floatForKey:@"mt_text_size"] : 13.0;
    BOOL mono = [ud objectForKey:@"mt_text_mono"] ? [ud boolForKey:@"mt_text_mono"] : YES;
    UIFont *font = mono ? ([UIFont fontWithName:@"Menlo" size:fs] ?: [UIFont monospacedSystemFontOfSize:fs weight:UIFontWeightRegular])
                        : [UIFont systemFontOfSize:fs];
    self.lineH = font.lineHeight;   // 不取整，否则每行累计误差导致行号漂移

    [self buildBars];

    _textView = [[UITextView alloc] initWithFrame:CGRectZero];
    _textView.backgroundColor = MTEdColor(0x2B2B2B);
    _textView.textColor = MTEdColor(0xBDBDBD);
    _textView.font = font;
    _textView.keyboardAppearance = UIKeyboardAppearanceDark;
    _textView.autocorrectionType = UITextAutocorrectionTypeNo;
    _textView.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _textView.delegate = self;
    _textView.textContainerInset = UIEdgeInsetsMake(8, 8, 8, 8);
    _textView.tintColor = [MTTheme accent];
    [self.view addSubview:_textView];

    _gutter = [[UIView alloc] initWithFrame:CGRectZero];
    _gutter.backgroundColor = MTEdColor(0x36383A);
    _gutter.clipsToBounds = YES;
    [self.view addSubview:_gutter];

    _gutterView = [[MTGutterView alloc] initWithFrame:CGRectZero];
    _gutterView.backgroundColor = [UIColor clearColor];
    _gutterView.opaque = NO;
    _gutterView.numFont = font;
    _gutterView.numColor = MTEdColor(0x76787A);
    _gutterView.lineHeight = self.lineH;
    _gutterView.gutterW = kGutterW;
    [_gutter addSubview:_gutterView];

    UIView *gutterSep = [[UIView alloc] initWithFrame:CGRectZero];
    gutterSep.backgroundColor = MTEdColor(0x434547);
    gutterSep.tag = 820;
    [self.view addSubview:gutterSep];

    [_textView addObserver:self forKeyPath:@"contentOffset" options:NSKeyValueObservingOptionNew context:NULL];

    [self loadContent];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardChanged:)
                                                 name:UIKeyboardWillChangeFrameNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardChanged:)
                                                 name:UIKeyboardWillHideNotification object:nil];
    [self applySyntaxHighlight];
    [self updateGutter];
    [self updateInfo];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.navigationController) self.navigationController.navigationBarHidden = NO;
}

- (void)dealloc {
    [_textView removeObserver:self forKeyPath:@"contentOffset"];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)keyboardChanged:(NSNotification *)n {
    if ([n.name isEqualToString:UIKeyboardWillHideNotification]) {
        self.kbOverlap = 0;
    } else {
        CGRect kb = [n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
        CGRect r = [self.view convertRect:kb fromView:nil];
        self.kbOverlap = MAX(0, CGRectGetMaxY(self.view.bounds) - CGRectGetMinY(r));
    }
    [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        [self layoutContent];
    } completion:nil];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self applySyntaxHighlight];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self layoutContent];
    [self syncTextContainerWidth];
}

// 换行宽度必须显式算：之前只把 size 设成 bounds.width，没扣 textContainerInset +
// lineFragmentPadding，容器比可视区宽，行尾被裁；关掉换行时又要彻底放开成无限宽。
- (void)syncTextContainerWidth {
    NSTextContainer *tc = _textView.textContainer;
    UIEdgeInsets inset = _textView.textContainerInset;
    tc.lineFragmentPadding = 0;
    if (self.wrapOn) {
        // 交给 UITextView 自己跟踪宽度：它会正确处理 textContainerInset / lineFragmentPadding
        tc.widthTracksTextView = YES;
        tc.size = CGSizeMake(_textView.bounds.size.width, CGFLOAT_MAX);
    } else {
        tc.widthTracksTextView = NO;
        tc.size = CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX);
    }
}

// 顶栏/信息栏/行号/底栏统一按安全区与键盘重新摆放
- (void)layoutContent {
    CGFloat w = self.view.bounds.size.width, h = self.view.bounds.size.height;
    CGFloat safeTop = 0, safeBot = 0;
    if (@available(iOS 11.0, *)) { safeTop = self.view.safeAreaInsets.top; safeBot = self.view.safeAreaInsets.bottom; }

    _topBar.frame = CGRectMake(0, 0, w, safeTop + 48);
    _infoBar.frame = CGRectMake(0, safeTop + 48, w, 26);

    NSInteger n = 7;   // 顶栏 7 个图标
    CGFloat step = (w - 16) / n;
    for (NSInteger i = 0; i < n; i++) {
        UIView *b = [_topBar viewWithTag:800 + i];
        b.frame = CGRectMake(8 + i * step, safeTop, step, 48);   // 刘海屏下坠到安全区内
    }

    CGFloat kb = self.kbOverlap;
    BOOL kbUp = kb > 0.5;
    CGFloat symH = 44 + (kbUp ? 0 : safeBot);
    CGFloat symY = h - symH - kb;
    _symBar.frame = CGRectMake(0, symY, w, symH);
    CGFloat sw = w / 8.0;
    for (NSInteger i = 0; i < 8; i++) {
        UIView *b = [_symBar viewWithTag:810 + i];
        b.frame = CGRectMake(i * sw, 0, sw, 44);   // 底栏在键盘上方
    }

    CGFloat contentTop = CGRectGetMaxY(_infoBar.frame);
    CGFloat contentH = MAX(CGRectGetMinY(_symBar.frame) - contentTop, 40);
    CGFloat gw = _gutterView.gutterW > 0 ? _gutterView.gutterW : kGutterW;
    _gutter.frame = CGRectMake(0, contentTop, gw, contentH);
    [self.view viewWithTag:820].frame = CGRectMake(gw - 0.5, contentTop, 0.5, contentH);
    _textView.frame = CGRectMake(gw, contentTop, w - gw, contentH);
    [self syncTextContainerWidth];
    [self updateGutter];
    [self updateInfo];
    [self mtUpdateThumb];
}

#pragma mark - 顶部 / 信息 / 底栏

- (void)buildBars {
    CGFloat safeTop = 0;
    if (@available(iOS 11.0, *)) safeTop = self.view.safeAreaInsets.top;

    _topBar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, safeTop + 48)];
    _topBar.backgroundColor = MTEdColor(0x151515);
    [self.view addSubview:_topBar];

    NSArray *labels = @[@"close", @"pin", @"undo", @"redo", @"save", @"pen", @"more"];
    CGFloat w = self.view.bounds.size.width;
    CGFloat step = (w - 16) / labels.count;
    CGFloat iconPx = 20;
    for (NSInteger i = 0; i < labels.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(8 + i * step, safeTop, step, 48);
        UIImage *ic = nil;
        NSString *key = labels[i];
        if ([key isEqualToString:@"save"]) {
            ic = [[UIImage imageNamed:@"mt_action_save"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        } else if ([key isEqualToString:@"pin"]) {
            ic = [MTFileVectorIcon iconNamed:@"pin" size:iconPx color:MTEdColor(0xE3E3E3)];
        } else if ([key isEqualToString:@"undo"]) {
            ic = [MTFileVectorIcon iconNamed:@"step_back" size:iconPx color:MTEdColor(0x727272)];
        } else if ([key isEqualToString:@"redo"]) {
            ic = [MTFileVectorIcon iconNamed:@"step_back" size:iconPx color:MTEdColor(0x727272) flippedH:YES];
        } else if ([key isEqualToString:@"pen"]) {
            ic = [MTFileVectorIcon iconNamed:@"pen" size:iconPx color:MTEdColor(0xE3E3E3)];
        } else if ([key isEqualToString:@"close"]) {
            ic = [UIImage systemImageNamed:@"line.3.horizontal"];
        } else if ([key isEqualToString:@"more"]) {
            ic = [UIImage systemImageNamed:@"ellipsis"];
        }
        [b setImage:ic forState:UIControlStateNormal];
        b.tintColor = (i == 2 || i == 3 || i == 4) ? MTEdColor(0x727272) : MTEdColor(0xE3E3E3);
        b.accessibilityLabel = labels[i];
        b.tag = 800 + i;
        [b addTarget:self action:@selector(toolTapped:) forControlEvents:UIControlEventTouchUpInside];
        if ([labels[i] isEqualToString:@"save"] || [labels[i] isEqualToString:@"undo"] || [labels[i] isEqualToString:@"redo"]) {
            b.alpha = 0.42;
            b.enabled = NO;
        }
        [_topBar addSubview:b];
    }
    [self updateSaveButton];

    _infoBar = [[UIView alloc] initWithFrame:CGRectZero];
    _infoBar.backgroundColor = MTEdColor(0x151515);
    [self.view addSubview:_infoBar];

    UILabel *name = [[UILabel alloc] initWithFrame:CGRectZero];
    name.text = self.path.lastPathComponent;
    name.font = [UIFont systemFontOfSize:12];
    name.textColor = MTEdColor(0xBDBDBD);
    name.tag = 8801;
    [_infoBar addSubview:name];

    _infoLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _infoLabel.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    _infoLabel.textColor = MTEdColor(0xB3B3B3);
    _infoLabel.textAlignment = NSTextAlignmentRight;
    _infoLabel.tag = 8802;
    [_infoBar addSubview:_infoLabel];

    _symBar = [[UIView alloc] initWithFrame:CGRectZero];
    _symBar.backgroundColor = MTEdColor(0x2B2B2B);
    [self.view addSubview:_symBar];

    NSArray *syms = @[@"→", @"/", @"+", @"-", @"*", @"=", @"<", @">"];
    CGFloat sw = w / syms.count;
    for (NSInteger i = 0; i < syms.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(i * sw, 0, sw, 44);
        [b setTitle:syms[i] forState:UIControlStateNormal];
        [b setTitleColor:MTEdColor(0xB5BAC3) forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont monospacedSystemFontOfSize:17 weight:UIFontWeightMedium];
        b.accessibilityLabel = syms[i];
        b.tag = 810 + i;
        [b addTarget:self action:@selector(symTapped:) forControlEvents:UIControlEventTouchUpInside];
        [MTBandPress attachToButton:b];   // 底栏：从键位中心展开的大圆，超出底栏部分被裁掉
        [_symBar addSubview:b];
    }
}

- (void)layoutInfoBarContents {
    CGFloat w = _infoBar.bounds.size.width;
    [_infoBar viewWithTag:8801].frame = CGRectMake(10, 0, w * 0.6, 26);
    _infoLabel.frame = CGRectMake(w * 0.55, 0, w * 0.42 - 10, 26);
}

- (void)toolTapped:(UIButton *)b {
    NSString *key = b.accessibilityLabel;
    if ([key isEqualToString:@"close"]) { [self closeTapped]; return; }
    if ([key isEqualToString:@"undo"]) { [_textView.undoManager undo]; return; }
    if ([key isEqualToString:@"redo"]) { [_textView.undoManager redo]; return; }
    if ([key isEqualToString:@"save"]) { [self saveTapped]; return; }
    if ([key isEqualToString:@"pin"]) {
        _pinned = !_pinned;
        b.tintColor = _pinned ? [MTTheme accent] : [MTTheme text];
        [self toast:(_pinned ? @"已固定" : @"已取消固定")];
        return;
    }
    if ([key isEqualToString:@"pen"]) { [self showPenMenu]; return; }
    if ([key isEqualToString:@"more"]) { [self showMoreMenu]; return; }
}

- (void)symTapped:(UIButton *)b {
    NSString *s = b.accessibilityLabel;
    if ([s isEqualToString:@"→"]) { [self insert:@"    "]; return; }
    [self insert:s];
}

- (void)insert:(NSString *)s {
    if (_textView.isEditable == NO) { [self toast:@"只读模式"]; return; }
    NSRange r = _textView.selectedRange;
    [_textView.textStorage replaceCharactersInRange:r withString:s];
    _textView.selectedRange = NSMakeRange(r.location + s.length, 0);
    [self textViewDidChange:_textView];
}

#pragma mark - 内容

- (void)loadContent {
    NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:self.path error:NULL];
    long long size = [attrs[NSFileSize] longLongValue];
    _fileSizeBytes = (unsigned long long)MAX(0LL, size);
    if (size > kMaxEditableSize && !self.forceHex) {
        // 大文件：不进内存、也不锁成只读——按窗口装载，窗口内照常编辑
        _windowed = YES;
        if (![self mtMakeWorkingCopy]) {
            _windowed = NO;
            _readOnly = YES;
            _textView.editable = NO;
            _textView.text = @"（无法创建临时副本，文件过大）";
            return;
        }
        [self mtBuildLineIndex];
        [self mtSetupThumb];
        // 窗口模式用自绘的 4pt 进度条，系统原生指示条要关掉（否则右边两条并排）
        _textView.showsVerticalScrollIndicator = NO;
        _textView.showsHorizontalScrollIndicator = NO;
        [self mtLoadWindowFirstLine:0 anchorLine:0];
        self.dirty = NO;
        self.readOnly = self->_textView.isEditable == NO;
        return;
    }
    _textView.showsVerticalScrollIndicator = YES;
    _textView.showsHorizontalScrollIndicator = YES;
    if (self.forceHex) {
        _readOnly = YES;
        _textView.editable = NO;
        NSData *data = [NSData dataWithContentsOfFile:self.path options:NSDataReadingMappedIfSafe error:NULL];
        _textView.text = data ? [self hexDump:data limit:0] : @"（无法读取文件）";
        return;
    }
    NSString *content = [NSString stringWithContentsOfFile:self.path encoding:NSUTF8StringEncoding error:NULL];
    if (!content) content = [NSString stringWithContentsOfFile:self.path encoding:NSUnicodeStringEncoding error:NULL];
    if (!content) content = [NSString stringWithContentsOfFile:self.path encoding:NSISOLatin1StringEncoding error:NULL];
    if (!content) {
        NSData *data = [NSData dataWithContentsOfFile:self.path options:NSDataReadingMappedIfSafe error:NULL];
        if (!data && [MTRootFS available]) data = [MTRootFS readDataAtPath:self.path error:NULL];
        if (data) { _readOnly = YES; _textView.editable = NO; content = [self hexDump:data limit:4096]; }
        if (!data) _textView.text = @"（无法读取文件：权限不足，且 root 服务不可用）";
    }
    _textView.text = content ?: @"（无法读取文件）";
    if (content.length && !self.forceHex) {
        [_textView.textStorage setAttributes:[self baseTextAttributes] range:NSMakeRange(0, _textView.textStorage.length)];
    }
    if (_textView.editable) _textView.editable = !_readOnly;
    self.dirty = NO;
}

- (NSString *)hexDump:(NSData *)data limit:(NSUInteger)limit {
    NSUInteger n = (limit == 0) ? data.length : MIN(data.length, limit);
    NSMutableString *out = [NSMutableString string];
    const uint8_t *bytes = data.bytes;
    for (NSUInteger row = 0; row < n; row += 16) {
        [out appendFormat:@"%08llx  ", (unsigned long long)row];
        for (NSUInteger i = 0; i < 16; i++) {
            if (row + i < n) [out appendFormat:@"%02x ", bytes[row + i]];
            else [out appendString:@"   "];
            if (i == 7) [out appendString:@" "];
        }
        [out appendString:@" |"];
        for (NSUInteger i = 0; i < 16 && row + i < n; i++) {
            uint8_t c = bytes[row + i];
            [out appendFormat:@"%c", (c >= 32 && c < 127) ? c : '.'];
        }
        [out appendString:@"|\n"];
    }
    if (limit && data.length > limit) [out appendFormat:@"\n…（共 %llu 字节，仅预览前 %lu 字节）\n", (unsigned long long)data.length, (unsigned long)limit];
    return out;
}

#pragma mark - 语法高亮

- (NSDictionary *)baseTextAttributes {
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
    ps.minimumLineHeight = self.lineH;
    ps.maximumLineHeight = self.lineH;
    ps.lineBreakMode = self.wrapOn ? NSLineBreakByWordWrapping : NSLineBreakByClipping;
    return @{NSFontAttributeName: _textView.font ?: [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular],
             NSForegroundColorAttributeName: MTEdColor(0xBDBDBD),
             NSParagraphStyleAttributeName: ps};
}

- (void)colorMatches:(NSString *)pattern color:(UIColor *)color option:(NSRegularExpressionOptions)opt in:(NSMutableAttributedString *)as {
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern options:opt error:NULL];
    if (!re) return;
    [re enumerateMatchesInString:as.string options:0 range:NSMakeRange(0, as.length) usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags flags, BOOL *stop) {
        if (m.range.location != NSNotFound) [as addAttribute:NSForegroundColorAttributeName value:color range:m.range];
    }];
}

static BOOL MTIsIdentStart(unichar c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || c == '$';
}
static BOOL MTIsIdentChar(unichar c) {
    return MTIsIdentStart(c) || (c >= '0' && c <= '9');
}

// 标记语言（HTML/XML/plist/SVG）用正则整体着色：标签名、属性名、属性值、注释、实体
- (void)applyMarkupHighlightTo:(NSMutableAttributedString *)as text:(NSString *)text css:(BOOL)css {
    NSRange all = NSMakeRange(0, as.length);
    UIColor *cTag = MTEdColor(0x569CD6), *cAttr = MTEdColor(0x9CDCFE), *cStr = MTEdColor(0xCE9178);
    UIColor *cCmt = MTEdColor(0x6A9955), *cNum = MTEdColor(0xB5CEA8), *cProp = MTEdColor(0x9CDCFE);

    void (^paint)(NSString *, UIColor *, NSRegularExpressionOptions) = ^(NSString *pat, UIColor *col, NSRegularExpressionOptions opt) {
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pat options:opt error:NULL];
        if (!re) return;
        [re enumerateMatchesInString:text options:0 range:all usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags flags, BOOL *stop) {
            if (m.range.location != NSNotFound) [as addAttribute:NSForegroundColorAttributeName value:col range:m.range];
        }];
    };

    if (css) {
        [self applyCSSHighlightTo:as text:text range:all];
        return;
    }

    // 注释
    paint(@"<!--[\\s\\S]*?-->", cCmt, 0);
    // 实体
    paint(@"&[A-Za-z0-9#]+;", cNum, 0);

    // 标签：先整体标标签名，再在标签体内找属性名和属性值
    NSRegularExpression *tagRe = [NSRegularExpression regularExpressionWithPattern:@"<[!?]?[^<>]*>" options:0 error:NULL];
    NSRegularExpression *nameRe = [NSRegularExpression regularExpressionWithPattern:@"^<[!?]?/?\\s*[A-Za-z][A-Za-z0-9:._-]*" options:0 error:NULL];
    NSRegularExpression *attrRe = [NSRegularExpression regularExpressionWithPattern:@"([A-Za-z_:][A-Za-z0-9:_.-]*)\\s*=" options:0 error:NULL];
    NSRegularExpression *valRe = [NSRegularExpression regularExpressionWithPattern:@"\"([^\"\\\\]|\\\\.)*\"|'([^'\\\\]|\\\\.)*'" options:0 error:NULL];
    [tagRe enumerateMatchesInString:text options:0 range:all usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags flags, BOOL *stop) {
        if (m.range.location == NSNotFound) return;
        NSString *seg = [text substringWithRange:m.range];
        NSRange nr = [nameRe rangeOfFirstMatchInString:seg options:0 range:NSMakeRange(0, seg.length)];
        if (nr.location != NSNotFound) {
            NSRange abs = NSMakeRange(m.range.location + nr.location, nr.length);
            unichar first = [text characterAtIndex:abs.location];
            NSUInteger skip = 0;
            if (first == '<') { skip = 1; if (abs.length > 1 && [text characterAtIndex:abs.location + 1] == '!') skip = 2; else if ([text characterAtIndex:abs.location + 1] == '?') skip = 2; else if ([text characterAtIndex:abs.location + 1] == '/') skip = 2; }
            abs = NSMakeRange(abs.location + skip, abs.length - skip);
            while (abs.length && [[NSCharacterSet whitespaceCharacterSet] characterIsMember:[text characterAtIndex:abs.location]]) {
                abs = NSMakeRange(abs.location + 1, abs.length - 1);
            }
            if (abs.length) [as addAttribute:NSForegroundColorAttributeName value:cTag range:abs];
        }
        [attrRe enumerateMatchesInString:seg options:0 range:NSMakeRange(0, seg.length) usingBlock:^(NSTextCheckingResult *am, NSMatchingFlags f2, BOOL *s2) {
            NSRange ar = [am rangeAtIndex:1];
            if (ar.location != NSNotFound) [as addAttribute:NSForegroundColorAttributeName value:cAttr range:NSMakeRange(m.range.location + ar.location, ar.length)];
        }];
        [valRe enumerateMatchesInString:seg options:0 range:NSMakeRange(0, seg.length) usingBlock:^(NSTextCheckingResult *vm, NSMatchingFlags f2, BOOL *s2) {
            if (vm.range.location != NSNotFound) [as addAttribute:NSForegroundColorAttributeName value:cStr range:NSMakeRange(m.range.location + vm.range.location, vm.range.length)];
        }];
    }];

    // <style> 里的 CSS / <script> 里的 JS 单独着色（标签本身已经标过）
    NSRegularExpression *styleRe = [NSRegularExpression regularExpressionWithPattern:@"<style[^>]*>([\\s\\S]*?)</style>" options:NSRegularExpressionCaseInsensitive error:NULL];
    [styleRe enumerateMatchesInString:text options:0 range:all usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags flags, BOOL *stop) {
        NSRange r = [m rangeAtIndex:1];
        if (r.location != NSNotFound && r.length) [self applyCSSHighlightTo:as text:text range:r];
    }];
    NSRegularExpression *scriptRe = [NSRegularExpression regularExpressionWithPattern:@"<script[^>]*>([\\s\\S]*?)</script>" options:NSRegularExpressionCaseInsensitive error:NULL];
    [scriptRe enumerateMatchesInString:text options:0 range:all usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags flags, BOOL *stop) {
        NSRange r = [m rangeAtIndex:1];
        if (r.location != NSNotFound && r.length) [self applyJSHighlightTo:as text:text range:r];
    }];
}

// 指定范围内的 CSS 着色
- (void)applyCSSHighlightTo:(NSMutableAttributedString *)as text:(NSString *)text range:(NSRange)region {
    UIColor *cCmt = MTEdColor(0x6A9955), *cStr = MTEdColor(0xCE9178);
    UIColor *cNum = MTEdColor(0xB5CEA8), *cProp = MTEdColor(0x9CDCFE);
    void (^paint)(NSString *, UIColor *) = ^(NSString *pat, UIColor *col) {
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pat options:0 error:NULL];
        if (!re) return;
        [re enumerateMatchesInString:text options:0 range:region usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags flags, BOOL *stop) {
            if (m.range.location != NSNotFound) [as addAttribute:NSForegroundColorAttributeName value:col range:m.range];
        }];
    };
    paint(@"/*[\\s\\S]*?*/", cCmt);
    paint(@"([A-Za-z-]+)\\s*:", cProp);
    paint(@"\"([^\"\\\\]|\\\\.)*\"|'([^'\\\\]|\\\\.)*'", cStr);
    paint(@"#[0-9A-Fa-f]{3,8}\\b|\\b[0-9.]+(px|em|rem|%|vh|vw|s|ms)?\\b", cNum);
}

// 指定范围内的 JavaScript 着色
- (void)applyJSHighlightTo:(NSMutableAttributedString *)as text:(NSString *)text range:(NSRange)region {
    UIColor *cKw = MTEdColor(0x569CD6), *cCtrl = MTEdColor(0xC586C0), *cStr = MTEdColor(0xCE9178);
    UIColor *cCmt = MTEdColor(0x6A9955), *cNum = MTEdColor(0xB5CEA8), *cFunc = MTEdColor(0xDCDCAA);
    void (^paint)(NSString *, UIColor *) = ^(NSString *pat, UIColor *col) {
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pat options:0 error:NULL];
        if (!re) return;
        [re enumerateMatchesInString:text options:0 range:region usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags flags, BOOL *stop) {
            if (m.range.location != NSNotFound) [as addAttribute:NSForegroundColorAttributeName value:col range:m.range];
        }];
    };
    paint(@"//[^\\n]*", cCmt);
    paint(@"/*[\\s\\S]*?*/", cCmt);
    paint(@"\"([^\"\\\\]|\\\\.)*\"|'([^'\\\\]|\\\\.)*'|`([^`\\\\]|\\\\.)*`", cStr);
    paint(@"\\b(if|else|for|while|do|switch|case|default|break|continue|return|throw|try|catch|finally|new|delete|typeof|instanceof|in|of|this|super|var|let|const|function|class|extends|static|get|set|async|await|yield|import|export|from|as)\\b", cKw);
    paint(@"\\b(true|false|null|undefined|NaN|Infinity)\\b", cCtrl);
    paint(@"\\b[0-9]+(\\.[0-9]+)?\\b", cNum);
    paint(@"\\b([A-Za-z_$][A-Za-z0-9_$]*)\\s*\\(", cFunc);
}

- (void)applySyntaxHighlight {
    if (self.forceHex) return;
    NSString *text = _textView.text ?: @"";
    if (!text.length) return;
    if (text.length > 3 * 1024 * 1024) return;   // 单文件 HTML 常带 base64，放宽上限
    NSString *ext = self.path.pathExtension.lowercaseString;
    NSString *lname = self.path.lastPathComponent.lowercaseString;

    // 语言判定
    static NSSet *cExts, *pyExts, *shExts, *markupExts, *jsonExts, *yamlExts, *sqlExts, *luaExts;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cExts = [NSSet setWithArray:@[@"m", @"mm", @"h", @"hh", @"hpp", @"c", @"cc", @"cpp", @"cxx", @"swift",
                                      @"java", @"kt", @"js", @"mjs", @"ts", @"tsx", @"jsx", @"go", @"rs", @"php", @"rb"]];
        pyExts = [NSSet setWithArray:@[@"py", @"pyw"]];
        shExts = [NSSet setWithArray:@[@"sh", @"bash", @"zsh", @"fish"]];
        markupExts = [NSSet setWithArray:@[@"html", @"htm", @"xml", @"plist", @"xhtml", @"svg", @"css", @"scss"]];
        jsonExts = [NSSet setWithArray:@[@"json", @"json5", @"geojson"]];
        yamlExts = [NSSet setWithArray:@[@"yml", @"yaml", @"conf", @"ini", @"cfg", @"toml", @"properties"]];
        sqlExts = [NSSet setWithArray:@[@"sql"]];
        luaExts = [NSSet setWithArray:@[@"lua", @"md"]];
    });

    NSInteger lang = 0;   // 0 其他/C 系
    if ([pyExts containsObject:ext]) lang = 1;
    else if ([shExts containsObject:ext] || [lname isEqualToString:@"control"] || [lname isEqualToString:@"makefile"] || [lname hasPrefix:@"makefile"]) lang = 2;
    else if ([markupExts containsObject:ext]) lang = 3;
    else if ([jsonExts containsObject:ext]) lang = 4;
    else if ([yamlExts containsObject:ext]) lang = 5;
    else if ([sqlExts containsObject:ext]) lang = 6;
    else if ([luaExts containsObject:ext]) lang = 7;
    else {
        static NSSet *others;
        static dispatch_once_t o2;
        dispatch_once(&o2, ^{ others = [NSSet setWithArray:@[@"md", @"markdown", @"txt", @"log", @"diff", @"patch"]]; });
        if (![cExts containsObject:ext] && ![others containsObject:ext]) return;   // 纯文本不高亮
    }

    // VS Code Dark+ 风格配色
    UIColor *cKw    = MTEdColor(0x569CD6);
    UIColor *cCtrl  = MTEdColor(0xC586C0);
    UIColor *cStr   = MTEdColor(0xCE9178);
    UIColor *cCmt   = MTEdColor(0x6A9955);
    UIColor *cNum   = MTEdColor(0xB5CEA8);
    UIColor *cType  = MTEdColor(0x4EC9B0);
    UIColor *cFunc  = MTEdColor(0xDCDCAA);
    UIColor *cTag   = MTEdColor(0x569CD6);
    UIColor *cAttr  = MTEdColor(0x9CDCFE);
    UIColor *cKey   = MTEdColor(0x9CDCFE);

    static NSSet *kwSet, *ctrlSet, *typeSet, *constSet;
    static dispatch_once_t o3;
    dispatch_once(&o3, ^{
        kwSet = [NSSet setWithArray:@[@"if", @"else", @"elif", @"for", @"foreach", @"while", @"do", @"switch", @"case",
            @"default", @"break", @"continue", @"return", @"goto", @"throw", @"throws", @"try", @"catch", @"finally",
            @"function", @"func", @"def", @"fn", @"lambda", @"class", @"struct", @"enum", @"union", @"interface",
            @"protocol", @"extension", @"impl", @"trait", @"namespace", @"using", @"package", @"import", @"include",
            @"require", @"from", @"export", @"as", @"in", @"is", @"not", @"and", @"or", @"new", @"delete", @"typeof",
            @"instanceof", @"await", @"async", @"yield", @"static", @"const", @"let", @"var", @"public", @"private",
            @"protected", @"internal", @"virtual", @"override", @"final", @"abstract", @"synchronized", @"volatile",
            @"transient", @"native", @"inline", @"extern", @"typedef", @"sizeof", @"operator", @"template", @"typename",
            @"defer", @"guard", @"where", @"match", @"with", @"pass", @"raise", @"assert", @"del", @"global", @"nonlocal",
            @"then", @"fi", @"esac", @"done", @"elif", @"local", @"export", @"readonly", @"unset", @"alias", @"source",
            @"echo", @"printf", @"exit", @"set", @"shift", @"trap", @"until", @"select", @"time", @"coproc"]];
        ctrlSet = [NSSet setWithArray:@[@"if", @"else", @"elif", @"for", @"foreach", @"while", @"do", @"switch", @"case",
            @"default", @"break", @"continue", @"return", @"goto", @"throw", @"try", @"catch", @"finally", @"yield",
            @"await", @"then", @"fi", @"esac", @"done", @"until", @"match"]];
        typeSet = [NSSet setWithArray:@[@"void", @"int", @"float", @"double", @"char", @"long", @"short", @"unsigned",
            @"signed", @"bool", @"BOOL", @"id", @"CGFloat", @"NSInteger", @"NSUInteger", @"NSString", @"NSArray",
            @"NSDictionary", @"NSMutableArray", @"NSMutableDictionary", @"NSObject", @"NSError", @"NSData", @"UIColor",
            @"UIFont", @"UIView", @"UIViewController", @"CGRect", @"CGPoint", @"CGSize", @"string", @"number", @"boolean",
            @"any", @"unknown", @"never", @"string", @"number", @"boolean", @"byte", @"rune", @"float32", @"float64",
            @"int8", @"int16", @"int32", @"int64", @"uint8", @"uint16", @"uint32", @"uint64", @"usize", @"isize",
            @"str", @"String", @"Vec", @"Option", @"Result", @"auto", @"self", @"super", @"this", @"nil", @"null",
            @"None", @"undefined", @"True", @"False", @"YES", @"NO", @"TRUE", @"FALSE", @"NULL"]];
        constSet = [NSSet setWithArray:@[@"true", @"false", @"YES", @"NO", @"nil", @"NULL", @"null", @"None",
            @"True", @"False", @"TRUE", @"FALSE", @"undefined", @"NaN", @"INFINITY"]];
    });

    NSMutableAttributedString *as = _textView.textStorage;
    self.highlighting = YES;
    [as beginEditing];
    [as setAttributes:[self baseTextAttributes] range:NSMakeRange(0, as.length)];

    if (lang == 3 || [@[@"css", @"scss", @"less"] containsObject:ext]) {
        [self applyMarkupHighlightTo:as text:text css:[@[@"css", @"scss", @"less"] containsObject:ext]];
        [as endEditing];
        self.highlighting = NO;
        [self updateCurrentLineHighlight];
        _textView.typingAttributes = [self baseTextAttributes];
        return;
    }

    NSUInteger n = text.length;
    NSUInteger i = 0;
    while (i < n) {
        unichar c = [text characterAtIndex:i];
        unichar c1 = (i + 1 < n) ? [text characterAtIndex:i + 1] : 0;

        if (c == '\n' || c == ' ' || c == '\t') { i++; continue; }

        // 行注释
        BOOL hashComment = (c == '#' && (lang == 1 || lang == 2 || lang == 5));
        if (hashComment) {
            NSUInteger e = i;
            while (e < n && [text characterAtIndex:e] != '\n') e++;
            [as addAttribute:NSForegroundColorAttributeName value:cCmt range:NSMakeRange(i, e - i)];
            i = e;
            continue;
        }
        if (c == '-' && c1 == '-' && (lang == 6 || lang == 7)) {
            NSUInteger e = i;
            while (e < n && [text characterAtIndex:e] != '\n') e++;
            [as addAttribute:NSForegroundColorAttributeName value:cCmt range:NSMakeRange(i, e - i)];
            i = e;
            continue;
        }

        // 块注释
        if (c == '/' && c1 == '*') {
            NSUInteger e = i + 2;
            while (e + 1 < n && !([text characterAtIndex:e] == '*' && [text characterAtIndex:e + 1] == '/')) e++;
            e = MIN(n, e + 2);
            [as addAttribute:NSForegroundColorAttributeName value:cCmt range:NSMakeRange(i, e - i)];
            i = e;
            continue;
        }
        if (c == '/' && c1 == '/') {
            NSUInteger e = i;
            while (e < n && [text characterAtIndex:e] != '\n') e++;
            [as addAttribute:NSForegroundColorAttributeName value:cCmt range:NSMakeRange(i, e - i)];
            i = e;
            continue;
        }
        if (lang == 3 && c == '<' && c1 == '!') {
            NSUInteger e = i;
            if (i + 4 <= n && [[text substringWithRange:NSMakeRange(i, 4)] isEqualToString:@"<!--"]) {
                NSRange r = [text rangeOfString:@"-->" options:0 range:NSMakeRange(i, n - i)];
                e = (r.location != NSNotFound) ? NSMaxRange(r) : n;
                [as addAttribute:NSForegroundColorAttributeName value:cCmt range:NSMakeRange(i, e - i)];
                i = e;
                continue;
            }
        }

        // 字符串
        if (c == '"' || c == '\'' || (c == '`' && lang != 2) || ((c == '`' || c == '\'') && lang == 2)) {
            NSUInteger e = i + 1;
            while (e < n) {
                unichar d = [text characterAtIndex:e];
                if (d == '\\' && e + 1 < n) { e += 2; continue; }
                if (d == c) { e++; break; }
                if (d == '\n' && c != '`') break;
                e++;
            }
            NSRange sr = NSMakeRange(i, e - i);
            // JSON / YAML 的 key 用属性色
            BOOL isKey = NO;
            if ((lang == 4 || lang == 5) && c == '"') {
                NSUInteger q = e;
                while (q < n && ([text characterAtIndex:q] == ' ' || [text characterAtIndex:q] == '\t')) q++;
                if (q < n && [text characterAtIndex:q] == ':') isKey = YES;
            }
            [as addAttribute:NSForegroundColorAttributeName value:(isKey ? cKey : cStr) range:sr];
            i = e;
            continue;
        }

        // 数字
        if (c >= '0' && c <= '9') {
            NSUInteger e = i;
            while (e < n) {
                unichar d = [text characterAtIndex:e];
                if ((d >= '0' && d <= '9') || (d >= 'a' && d <= 'f') || (d >= 'A' && d <= 'F') ||
                    d == 'x' || d == 'X' || d == '.' || d == '_') e++;
                else break;
            }
            [as addAttribute:NSForegroundColorAttributeName value:cNum range:NSMakeRange(i, e - i)];
            i = e;
            continue;
        }

        // 标签（HTML/XML/plist）
        if (lang == 3 && c == '<') {
            NSUInteger e = i + 1;
            while (e < n && [text characterAtIndex:e] != '>') {
                unichar d = [text characterAtIndex:e];
                if (d == '"' || d == '\'') {
                    NSUInteger q = e + 1;
                    while (q < n && [text characterAtIndex:q] != d) q++;
                    q = MIN(n, q + 1);
                    [as addAttribute:NSForegroundColorAttributeName value:cStr range:NSMakeRange(e, q - e)];
                    e = q;
                    continue;
                }
                e++;
            }
            e = MIN(n, e + 1);
            NSUInteger p = i;
            if (p < e && [text characterAtIndex:p] == '<') p++;
            if (p < e && [text characterAtIndex:p] == '/') p++;
            NSUInteger ts = p;
            while (p < e && MTIsIdentChar([text characterAtIndex:p])) p++;
            if (p > ts) [as addAttribute:NSForegroundColorAttributeName value:cTag range:NSMakeRange(ts, p - ts)];
            // 属性名
            NSUInteger q = p;
            while (q < e) {
                unichar d = [text characterAtIndex:q];
                if (MTIsIdentStart(d)) {
                    NSUInteger a = q;
                    while (q < e && MTIsIdentChar([text characterAtIndex:q])) q++;
                    [as addAttribute:NSForegroundColorAttributeName value:cAttr range:NSMakeRange(a, q - a)];
                } else q++;
            }
            i = e;
            continue;
        }

        // 标识符
        if (MTIsIdentStart(c)) {
            NSUInteger e = i;
            while (e < n && MTIsIdentChar([text characterAtIndex:e])) e++;
            NSString *w = [text substringWithRange:NSMakeRange(i, e - i)];
            unichar prev = (i > 0) ? [text characterAtIndex:i - 1] : 0;
            unichar next = (e < n) ? [text characterAtIndex:e] : 0;
            BOOL pathLike = (prev == '/' || prev == '.' || next == '/');

            if (!pathLike) {
                NSString *low = [w lowercaseString];
                if ([ctrlSet containsObject:low] && [kwSet containsObject:low]) {
                    [as addAttribute:NSForegroundColorAttributeName value:cCtrl range:NSMakeRange(i, e - i)];
                } else if ([kwSet containsObject:low]) {
                    [as addAttribute:NSForegroundColorAttributeName value:cKw range:NSMakeRange(i, e - i)];
                } else if ([constSet containsObject:w] || [constSet containsObject:low]) {
                    [as addAttribute:NSForegroundColorAttributeName value:cNum range:NSMakeRange(i, e - i)];
                } else if ([typeSet containsObject:w] || [typeSet containsObject:low]) {
                    [as addAttribute:NSForegroundColorAttributeName value:cType range:NSMakeRange(i, e - i)];
                } else {
                    NSUInteger q = e;
                    while (q < n && ([text characterAtIndex:q] == ' ' || [text characterAtIndex:q] == '\t')) q++;
                    if (q < n && [text characterAtIndex:q] == '(') {
                        [as addAttribute:NSForegroundColorAttributeName value:cFunc range:NSMakeRange(i, e - i)];
                    } else if (lang == 5 && next == ':') {
                        [as addAttribute:NSForegroundColorAttributeName value:cKey range:NSMakeRange(i, e - i)];
                    }
                }
            }
            i = e;
            continue;
        }
        i++;
    }
    [as endEditing];
    self.highlighting = NO;
    [self updateCurrentLineHighlight];
    _textView.typingAttributes = [self baseTextAttributes];
}

#pragma mark - 行号 / 状态

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if ([keyPath isEqualToString:@"contentOffset"]) {
        [self updateGutter];
        if (_windowed) { [self mtCheckWindowScroll]; [self mtUpdateThumb]; }
    }
}

- (void)updateGutter {
    NSString *text = _textView.text ?: @"";
    NSInteger lines = (NSInteger)[[text componentsSeparatedByString:@"\n"] count];
    if (lines < 1) lines = 1;
    // 自动换行后一个逻辑行会占多个视觉行：行号必须画在“逻辑行首行”的位置，
    // 否则行号会按固定行高堆叠，和文字完全对不上（看起来就像一行被拆成好几行）。
    NSLayoutManager *lm = _textView.layoutManager;
    NSTextContainer *tc = _textView.textContainer;
    [lm ensureLayoutForTextContainer:tc];
    NSMutableArray<NSNumber *> *tops = [NSMutableArray array];
    NSUInteger glyphCount = lm.numberOfGlyphs;
    NSInteger total = 0;
    for (NSUInteger g = 0; g < glyphCount; g++) {
        NSRange lineGlyphRange;
        CGRect frag = [lm lineFragmentRectForGlyphAtIndex:g effectiveRange:&lineGlyphRange];
        NSRange charRange = [lm characterRangeForGlyphRange:lineGlyphRange actualGlyphRange:NULL];
        BOOL newLine = (g == 0);
        if (!newLine && charRange.location > 0 && charRange.location <= text.length)
            newLine = ([text characterAtIndex:charRange.location - 1] == '\n');
        if (newLine) {
            [tops addObject:@(frag.origin.y + _textView.textContainerInset.top)];
            total++;
        }
        if (NSMaxRange(lineGlyphRange) <= g) break;
        g = NSMaxRange(lineGlyphRange) - 1;
    }
    if (total == 0) { [tops addObject:@(_textView.textContainerInset.top)]; total = 1; }
    _gutterView.lineTops = tops;
    _gutterView.firstLineNumber = _windowed ? (NSInteger)_winFirstLine + 1 : 1;
    _gutterView.lineCount = MAX(lines, total);
    _gutterView.frame = _gutter.bounds;
    _gutterView.lineHeight = self.lineH;
    _gutterView.offsetY = -_textView.contentOffset.y;   // tops 里已经含 textContainerInset.top
    // 行号位数会变（2101 → 314001），栏宽跟着长，否则数字被压成两截
    NSInteger maxNo = MAX(1, (NSInteger)MAX(1, _gutterView.firstLineNumber) + (NSInteger)total - 1);
    NSString *widest = [NSString stringWithFormat:@"%ld", (long)maxNo];
    CGFloat need = ceil([widest sizeWithAttributes:@{NSFontAttributeName: _gutterView.numFont ?: [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular]}].width) + 10.0;
    need = MAX(kGutterW, MIN(need, 64.0));
    if (fabs(need - _gutterView.gutterW) > 0.5) {
        _gutterView.gutterW = need;
        if (!self.layingGutter) {
            self.layingGutter = YES;
            [self layoutContent];
            self.layingGutter = NO;
        }
    }
    [_gutterView setNeedsDisplay];
}

- (void)updateInfo {
    [self layoutInfoBarContents];
    [self updateCurrentLineHighlight];
    NSRange r = _textView.selectedRange;
    NSString *text = _textView.text ?: @"";
    NSUInteger loc = MIN(r.location, text.length);
    NSString *pre = [text substringToIndex:loc];
    NSInteger line = [[pre componentsSeparatedByString:@"\n"] count];
    if (_windowed) line += (NSInteger)_winFirstLine;
    NSUInteger lastNL = [pre rangeOfString:@"\n" options:NSBackwardsSearch].location;
    NSInteger col = (lastNL == NSNotFound) ? (NSInteger)loc + 1 : (NSInteger)(loc - lastNL);
    if (_windowed) {
        NSUInteger total = MAX((NSUInteger)1, [self mtLineCount]);
        _infoLabel.text = [NSString stringWithFormat:@"%ld/%lu  %ld:%ld", (long)line, (unsigned long)total, (long)line, (long)col];
    } else {
        _infoLabel.text = [NSString stringWithFormat:@"%ld:%ld   UTF-8", (long)line, (long)col];
    }
}

- (void)textViewDidChangeSelection:(UITextView *)tv { [self updateInfo]; }

// 光标所在行铺一层 #373737（截图里的当前行底色）
- (void)updateCurrentLineHighlight {
    if (self.forceHex) return;
    BOOL was = self.highlighting;
    self.highlighting = YES;
    NSMutableAttributedString *as = _textView.textStorage;
    NSUInteger len = as.length;
    if (self.curLineRange.location != NSNotFound && NSMaxRange(self.curLineRange) <= len) {
        [as removeAttribute:NSBackgroundColorAttributeName range:self.curLineRange];
    }
    self.curLineRange = NSMakeRange(NSNotFound, 0);
    if (!len) { self.highlighting = was; return; }
    NSUInteger loc = MIN(_textView.selectedRange.location, len);
    NSRange lineR = [as.string lineRangeForRange:NSMakeRange(loc, 0)];
    self.curLineRange = lineR;
    [as addAttribute:NSBackgroundColorAttributeName value:MTEdColor(0x373737) range:lineR];
    self.highlighting = was;
}

- (void)setDirty:(BOOL)dirty {
    _dirty = dirty;
    [self updateSaveButton];
}

- (void)updateSaveButton {
    UIButton *save = [self->_topBar viewWithTag:804];
    if (!save) return;
    BOOL on = self->_dirty && !self->_readOnly;
    if (self->_windowed) on = self->_dirty;
    save.enabled = on;
    save.alpha = on ? 1.0 : 0.42;
    save.tintColor = MTEdColor(on ? 0xE3E3E3 : 0x727272);
    // 撤销/重做也跟着可用性变灰
    UIButton *undo = [self->_topBar viewWithTag:802];
    UIButton *redo = [self->_topBar viewWithTag:803];
    BOOL canU = self->_textView.undoManager.canUndo, canR = self->_textView.undoManager.canRedo;
    undo.enabled = canU; undo.alpha = canU ? 1.0 : 0.42;
    redo.enabled = canR; redo.alpha = canR ? 1.0 : 0.42;
}

- (void)textViewDidChange:(UITextView *)tv {
    if (self.windowing) return;
    if (!self.highlighting) self.dirty = YES;
    [self updateSaveButton];
    [self updateGutter];
    [self updateInfo];
    if (self.highlighting) return;
    if (self.highlightBlock) dispatch_block_cancel(self.highlightBlock);
    __weak typeof(self) ws = self;
    self.highlightBlock = dispatch_block_create(0, ^{ [ws applySyntaxHighlight]; });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), self.highlightBlock);
}

#pragma mark - 菜单

- (void)showMenuWithItems:(NSArray<NSArray *> *)items {
    UIWindow *win = self.view.window;
    UIView *mask = [[UIView alloc] initWithFrame:win.bounds];
    mask.backgroundColor = [UIColor colorWithWhite:0 alpha:0.15];
    mask.tag = 9901;
    [mask addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissMenu)]];

    UIFont *mf = [UIFont systemFontOfSize:15];
    CGFloat maxText = 0;
    for (NSArray *it in items) {
        CGFloat tw = [it[0] sizeWithAttributes:@{NSFontAttributeName: mf}].width;
        if (tw > maxText) maxText = tw;
    }
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    NSNumber *wm = [ud objectForKey:@"mt_menu_width_mode"];
    CGFloat w;
    if (wm && [wm integerValue] == 1) {
        NSNumber *mv = [ud objectForKey:@"mt_menu_width"];
        w = mv ? [mv floatValue] : 280.0;
    } else {
        w = maxText + 58;   // 图标 22 + 间距 8 + 左右留白 28
    }
    w = MAX(150, MIN(w, win.bounds.size.width - 24));
    CGFloat rowH = 46, y = 0;
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(win.bounds.size.width - w, CGRectGetMaxY(_topBar.frame) + 4, w, 0)];
    card.backgroundColor = [MTTheme isGlass] ? [UIColor colorWithWhite:0.12 alpha:0.96] : [MTTheme panel];
    card.layer.cornerRadius = 6;
    card.clipsToBounds = YES;
    card.tag = 9902;

    for (NSArray *it in items) {
        NSString *title = it[0], *icon = it[1];
        NSInteger tag = [it[2] integerValue];
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(0, y, w, rowH);
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        b.tag = tag;
        b.accessibilityLabel = title;
        [b setTitle:title forState:UIControlStateNormal];
        [b setTitleColor:[MTTheme text] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:15];
        if (icon.length) {
            [b setImage:[UIImage systemImageNamed:icon] forState:UIControlStateNormal];
            b.tintColor = [MTTheme textDim];
        }
        [b addTarget:self action:@selector(menuItemTapped:) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:b];
        y += rowH;
        UIView *ln = [[UIView alloc] initWithFrame:CGRectMake(16, y - 0.5, w - 16, 0.5)];
        ln.backgroundColor = [MTTheme listDividerColor];
        [card addSubview:ln];
    }
    card.frame = CGRectMake(win.bounds.size.width - w, CGRectGetMaxY(_topBar.frame) + 4, w, y);
    [mask addSubview:card];
    [win addSubview:mask];
}

- (void)dismissMenu {
    for (UIView *v in self.view.window.subviews) if (v.tag == 9901) [v removeFromSuperview];
}

- (void)showMoreMenu {
    NSArray *items = @[
        @[@"文件", @"doc", @100],
        @[@"搜索", @"magnifyingglass", @101],
        @[@"预览", @"eye", @102],
        @[@"语法", @"chevron.left.forwardslash.chevron.right", @103],
        @[@"上个位置", @"arrow.left", @104],
        @[@"下个位置", @"arrow.right", @105],
        @[@"转到指定行", @"list.number", @106],
        @[_wrapOn ? @"自动换行  ✓" : @"自动换行  ✗", @"text.word.spacing", @107],
        @[_readOnly ? @"只读模式  ✓" : @"只读模式  ✗", @"", @108],
        @[_smooth ? @"流畅模式  ✓" : @"流畅模式  ✗", @"", @109],
    ];
    [self showMenuWithItems:items];
}

- (void)showPenMenu {
    [self showMenuWithItems:@[
        @[@"复制行", @"doc.on.doc", @200],
        @[@"剪切行", @"scissors", @201],
        @[@"删除行", @"trash", @202],
        @[@"清空行", @"eraser", @203],
        @[@"替换行", @"arrow.left.arrow.right", @204],
        @[@"重复行", @"plus.square.on.square", @205],
        @[@"转为大写", @"textformat.size.larger", @206],
        @[@"转为小写", @"textformat.size.smaller", @207],
        @[@"增加缩进", @"arrow.right.to.line", @208],
        @[@"减小缩进", @"arrow.left.to.line", @209],
    ]];
}

- (NSRange)currentLineRange {
    NSString *t = _textView.text ?: @"";
    NSUInteger loc = MIN(_textView.selectedRange.location, t.length);
    NSRange lineRange = [t lineRangeForRange:NSMakeRange(loc, 0)];
    return lineRange;
}

- (void)menuItemTapped:(UIButton *)b {
    [self dismissMenu];
    NSInteger tag = b.tag;
    if (tag == 100) { [self showFileSubmenu]; return; }
    if (tag == 101) { [self promptSearch]; return; }
    if (tag == 102) { [self preview]; return; }
    if (tag == 103) { [self toast:@"语法高亮：当前为纯文本模式"]; return; }
    if (tag == 104) { [self gotoPrevOccurrence]; return; }
    if (tag == 105) { [self gotoNextOccurrence]; return; }
    if (tag == 106) { [self promptGotoLine]; return; }
    if (tag == 107) {
        _wrapOn = !_wrapOn;
        [self syncTextContainerWidth];
        // 关键：换行开关只改容器宽度不够，已写入的段落样式里 lineBreakMode 还是旧值（关闭时是 Clipping），
        // 不重建属性就完全不换行。这里重跑一次高亮，让段落样式按当前开关重新生成。
        [self applySyntaxHighlight];
        [self toast:(_wrapOn ? @"自动换行 开" : @"自动换行 关")];
        return;
    }
    if (tag == 108) {
        _readOnly = !_readOnly;
        [self updateSaveButton];
        _textView.editable = !_readOnly;
        [self toast:(_readOnly ? @"只读模式 开" : @"只读模式 关")];
        return;
    }
    if (tag == 109) {
        _smooth = !_smooth;
        _textView.scrollIndicatorInsets = UIEdgeInsetsZero;
        [self toast:(_smooth ? @"流畅模式 开" : @"流畅模式 关")];
        return;
    }

    if (_readOnly) { [self toast:@"只读模式，先关闭再编辑"]; return; }
    NSString *t = _textView.text ?: @"";
    NSRange lr = [self currentLineRange];
    switch (tag) {
        case 200: {   // 复制行
            NSString *line = [t substringWithRange:lr];
            [self insertAtLineEnd:[line hasSuffix:@"\n"] ? line : [line stringByAppendingString:@"\n"]];
            break;
        }
        case 201: {   // 剪切行
            UIPasteboard.generalPasteboard.string = [t substringWithRange:lr];
            [self deleteCurrentLine];
            break;
        }
        case 202: [self deleteCurrentLine]; break;
        case 203: [self replaceCurrentLineWith:@""]; break;
        case 204: [self promptReplaceLine]; break;
        case 205: {   // 重复行
            NSString *line = [t substringWithRange:lr];
            [self insertAtLineEnd:[line hasSuffix:@"\n"] ? line : [line stringByAppendingString:@"\n"]];
            break;
        }
        case 206: [self replaceCurrentLineWith:[[t substringWithRange:lr] uppercaseString]]; break;
        case 207: [self replaceCurrentLineWith:[[t substringWithRange:lr] lowercaseString]]; break;
        case 208: [self replaceCurrentLineWith:[@"    " stringByAppendingString:[t substringWithRange:lr]]]; break;
        case 209: {
            NSString *line = [t substringWithRange:lr];
            NSString *trim = line;
            if ([trim hasPrefix:@"    "]) trim = [trim substringFromIndex:4];
            else if ([trim hasPrefix:@"\t"]) trim = [trim substringFromIndex:1];
            [self replaceCurrentLineWith:trim];
            break;
        }
        default: break;
    }
}

- (void)insertAtLineEnd:(NSString *)s {
    NSRange lr = [self currentLineRange];
    NSUInteger pos = NSMaxRange(lr);
    [_textView.textStorage replaceCharactersInRange:NSMakeRange(pos, 0) withString:s];
    [self textViewDidChange:_textView];
}

- (void)deleteCurrentLine {
    NSRange lr = [self currentLineRange];
    [_textView.textStorage replaceCharactersInRange:lr withString:@""];
    [self textViewDidChange:_textView];
}

- (void)replaceCurrentLineWith:(NSString *)s {
    NSRange lr = [self currentLineRange];
    NSString *withNL = [s hasSuffix:@"\n"] ? s : [s stringByAppendingString:@"\n"];
    [_textView.textStorage replaceCharactersInRange:lr withString:withNL];
    [self textViewDidChange:_textView];
}

- (void)promptReplaceLine {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"替换行" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = [self->_textView.text substringWithRange:[self currentLineRange]];
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"替换" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        UITextField *tf = ac.textFields.firstObject;
        if (tf.text.length) [self replaceCurrentLineWith:tf.text];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptGotoLine {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"转到指定行" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.keyboardType = UIKeyboardTypeNumberPad; }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"跳转" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSInteger line = [ac.textFields.firstObject.text integerValue];
        if (self->_windowed) {
            NSUInteger total = [self mtLineCount];
            if (line < 1 || line > (NSInteger)total) { [self toast:@"行号超出范围"]; return; }
            [self mtCommitWindowEdits];
            NSInteger idx = line - 1;
            [self mtLoadWindowFirstLine:MAX(0, idx - 6) anchorLine:idx];
            return;
        }
        NSString *t = self->_textView.text ?: @"";
        NSArray *lines = [t componentsSeparatedByString:@"\n"];
        if (line < 1 || line > (NSInteger)lines.count) { [self toast:@"行号超出范围"]; return; }
        NSUInteger loc = 0;
        for (NSInteger i = 0; i < line - 1; i++) loc += [lines[i] length] + 1;
        [self->_textView setSelectedRange:NSMakeRange(loc, 0)];
        [self->_textView scrollRangeToVisible:NSMakeRange(loc, 0)];
        [self updateInfo];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptSearch {
    if (_windowed) { [self mtSearchPromptWindowed]; return; }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"搜索" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:nil];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"查找" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *q = ac.textFields.firstObject.text;
        if (!q.length) return;
        NSString *t = self->_textView.text ?: @"";
        NSRange r = [t rangeOfString:q options:NSCaseInsensitiveSearch range:NSMakeRange(0, t.length)];
        if (r.location == NSNotFound) { [self toast:@"未找到"]; return; }
        [self->_textView setSelectedRange:r];
        [self->_textView scrollRangeToVisible:r];
        [self updateInfo];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)gotoNextOccurrence {
    if (_windowed) {
        NSString *sel0 = [_textView.text substringWithRange:_textView.selectedRange];
        if (!sel0.length) { [self toast:@"先选中一段文字再查找"]; return; }
        unsigned long long vStart = [self mtOffsetOfLine:_winFirstLine];
        unsigned long long pre = [[_winOrig substringToIndex:MIN(_textView.selectedRange.location, _winOrig.length)]
                                  lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        unsigned long long cur = vStart + pre + [[_textView.text substringWithRange:_textView.selectedRange] lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        [self toast:@"搜索中…"];
        __weak typeof(self) ws = self;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSUInteger len = 0;
            unsigned long long v = [ws mtFind:sel0 fromVirtual:cur forward:YES foundLength:&len];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (v == ULLONG_MAX) { [ws toast:@"没有更多"]; return; }
                [ws mtSelectVirtualOffset:v length:len];
            });
        });
        return;
    }
    NSString *sel = [_textView.text substringWithRange:_textView.selectedRange];
    if (!sel.length) { [self toast:@"先选中一段文字再查找"]; return; }
    NSString *t = _textView.text;
    NSRange r = [t rangeOfString:sel options:0 range:NSMakeRange(NSMaxRange(_textView.selectedRange), t.length - NSMaxRange(_textView.selectedRange))];
    if (r.location == NSNotFound) { [self toast:@"没有更多"]; return; }
    [_textView setSelectedRange:r];
    [_textView scrollRangeToVisible:r];
    [self updateInfo];
}

- (void)gotoPrevOccurrence {
    if (_windowed) {
        NSString *sel0 = [_textView.text substringWithRange:_textView.selectedRange];
        if (!sel0.length) { [self toast:@"先选中一段文字再查找"]; return; }
        unsigned long long vStart = [self mtOffsetOfLine:_winFirstLine];
        unsigned long long pre = [[_winOrig substringToIndex:MIN(_textView.selectedRange.location, _winOrig.length)]
                                  lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        unsigned long long cur = vStart + pre;
        [self toast:@"搜索中…"];
        __weak typeof(self) ws = self;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSUInteger len = 0;
            unsigned long long v = [ws mtFind:sel0 fromVirtual:cur forward:NO foundLength:&len];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (v == ULLONG_MAX) { [ws toast:@"没有更早的匹配"]; return; }
                [ws mtSelectVirtualOffset:v length:len];
            });
        });
        return;
    }
    NSString *sel = [_textView.text substringWithRange:_textView.selectedRange];
    if (!sel.length) { [self toast:@"先选中一段文字再查找"]; return; }
    NSString *t = _textView.text;
    NSUInteger start = _textView.selectedRange.location;
    NSRange best = NSMakeRange(NSNotFound, 0);
    NSUInteger i = 0;
    while (i < start) {
        NSRange r = [t rangeOfString:sel options:0 range:NSMakeRange(i, start - i)];
        if (r.location == NSNotFound) break;
        best = r; i = NSMaxRange(r);
    }
    if (best.location == NSNotFound) { [self toast:@"没有更早的匹配"]; return; }
    [_textView setSelectedRange:best];
    [_textView scrollRangeToVisible:best];
    [self updateInfo];
}

- (void)showFileSubmenu {
    [self showMenuWithItems:@[
        @[@"保存", @"square.and.arrow.down", @300],
        @[@"另存为", @"doc.badge.plus", @301],
        @[@"分享", @"square.and.arrow.up", @302],
        @[@"重新载入", @"arrow.clockwise", @303],
    ]];
}

- (void)preview {
    if ([[self.path pathExtension].lowercaseString isEqualToString:@"html"] ||
        [[self.path pathExtension].lowercaseString isEqualToString:@"htm"]) {
        MTWebViewController *w = [[MTWebViewController alloc] initWithPath:self.path];
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:w];
        [self presentViewController:nav animated:YES completion:nil];
        return;
    }
    [self toast:@"该类型暂不支持预览"];
}

#pragma mark - 保存到压缩包

- (void)confirmSaveToZip {
    NSString *zipName = self.virtualZipPath.lastPathComponent ?: @"压缩包";
    NSString *inner = self.virtualInnerPath ?: @"";
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"保存更改"
                                                                message:[NSString stringWithFormat:@"要把修改写回压缩包吗？\n%@ → %@\n\n会重新打包整包（大包需要一点时间）。", zipName, inner]
                                                         preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) ws = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"不改" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"保存到压缩包" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSData *data = [ws.textView.text dataUsingEncoding:NSUTF8StringEncoding];
        if (!data) { [MTAlertCenter showWithTitle:@"保存失败" message:@"内容无法编码为 UTF-8"]; return; }
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSError *err = nil;
            BOOL ok = MTZipEditWriteEntry(ws.virtualZipPath, ws.virtualInnerPath, data, &err);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (ok) {
                    [ws toast:@"已写回压缩包"];
                    if (ws.onVirtualSave) ws.onVirtualSave();
                } else {
                    [MTAlertCenter showWithTitle:@"写回失败" message:err.localizedDescription ?: @"未知错误"];
                }
            });
        });
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark - 保存 / 关闭

- (void)saveTapped {
    if (self.virtualZipPath.length) { [self confirmSaveToZip]; return; }
    if (_readOnly) { [self toast:@"只读文件，无法保存"]; return; }
    if (_windowed) { [self mtSaveWindowed]; return; }
    NSError *err = nil;
    BOOL ok = [_textView.text writeToFile:self.path atomically:YES encoding:NSUTF8StringEncoding error:&err];
    if (!ok && [MTRootFS available]) {
        NSData *d = [_textView.text dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
        ok = [MTRootFS writeData:d toPath:self.path error:&err];
    }
    if (!ok) { [MTAlertCenter showWithTitle:@"保存失败" message:err.localizedDescription ?: @"无权限"]; return; }
    self.dirty = NO;
    [self updateSaveButton];
    [self toast:@"已保存"];
}

- (BOOL)mtCanBack { return YES; }

- (void)mtBack {
    if (!self.dirty) { [self closeTapped]; return; }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"未保存的修改"
                                                               message:[NSString stringWithFormat:@"%@ 还有未保存的更改。", self.path.lastPathComponent ?: @"当前文件"]
                                                        preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) ws = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"保存并退出" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [ws saveTapped];
        if (!ws.dirty) [ws closeTapped];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"放弃修改" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        ws.dirty = NO;
        [ws closeTapped];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    ac.popoverPresentationController.sourceView = self.view;
    ac.popoverPresentationController.sourceRect = CGRectMake(24, 90, 40, 40);
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)closeTapped {
    if (self.navigationController && self.navigationController.viewControllers.firstObject != self) {
        [self.navigationController popViewControllerAnimated:YES];
        return;
    }
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)toast:(NSString *)msg {
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 180, 40)];
    label.text = msg;
    label.textColor = [UIColor whiteColor];
    label.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.8];
    label.textAlignment = NSTextAlignmentCenter;
    label.layer.cornerRadius = 8;
    label.clipsToBounds = YES;
    label.center = self.view.center;
    [self.view addSubview:label];
    [UIView animateWithDuration:1.5 delay:0.4 options:UIViewAnimationOptionCurveEaseOut animations:^{
        label.alpha = 0;
    } completion:^(BOOL fin) { [label removeFromSuperview]; }];
}


#pragma mark - 大文件窗口模式（工作副本 + 行索引 + 按窗口编辑）

// 做法：
//  1. 超过 2MB 时就地拷一份「工作副本」到 tmp，之后所有读写都针对工作副本。
//  2. 行索引 = 工作副本里每个逻辑行的首字节偏移（8 字节/行），1MB 分块流式扫出来。
//  3. 编辑器里只放当前窗口的若干行；窗口内照常编辑、撤销、输入法。
//  4. 离开窗口 / 保存时，把「新窗口文本」按字节直接替换工作副本里对应区间（流式重写），
//     再重扫行索引。全程内存恒定，代价是一次顺序读写，和文件大小成正比、与窗口无关。
//  5. 保存 = 工作副本覆盖原文件（保留权限/属主），不经过内存。

- (NSUInteger)mtLineCount {
    return _lineOffs.length / sizeof(unsigned long long);
}

- (unsigned long long)mtOffsetOfLine:(NSUInteger)i {
    NSUInteger n = [self mtLineCount];
    if (!n) return 0;
    if (i >= n) return _workSize;
    const unsigned long long *p = _lineOffs.bytes;
    return p[i];
}

- (NSString *)mtWorkPath {
    if (!_workPath) {
        NSString *name = [NSString stringWithFormat:@"mt_lf_%lu.bin", (unsigned long)[self.path hash]];
        _workPath = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
    }
    return _workPath;
}

// 建工作副本（流式，1MB 一块）
- (BOOL)mtMakeWorkingCopy {
    NSString *dst = [self mtWorkPath];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:dst error:NULL];
    NSFileHandle *in = [NSFileHandle fileHandleForReadingAtPath:self.path];
    if (!in) return NO;
    [fm createFileAtPath:dst contents:[NSData data] attributes:nil];
    NSFileHandle *out = [NSFileHandle fileHandleForWritingAtPath:dst];
    if (!out) { [in closeFile]; return NO; }
    BOOL ok = YES;
    @try {
        while (1) {
            @autoreleasepool {
                NSData *d = [in readDataOfLength:(1 << 20)];
                if (!d.length) break;
                [out writeData:d];
            }
        }
    } @catch (NSException *e) { ok = NO; }
    [out closeFile];
    [in closeFile];
    return ok;
}

// 扫工作副本建行索引
- (void)mtBuildLineIndex {
    _lineOffs = [NSMutableData data];
    unsigned long long zero = 0;
    [_lineOffs appendBytes:&zero length:sizeof(zero)];
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:[self mtWorkPath]];
    if (!fh) { _workSize = 0; return; }
    unsigned long long abs = 0;
    NSData *chunk = nil;
    while ((chunk = [fh readDataOfLength:(1 << 20)]).length > 0) {
        const char *b = chunk.bytes;
        NSUInteger n = chunk.length;
        for (NSUInteger i = 0; i < n; i++) {
            if (b[i] == '\n') {
                unsigned long long off = abs + i + 1;
                [_lineOffs appendBytes:&off length:sizeof(off)];
            }
        }
        abs += n;
    }
    [fh closeFile];
    _workSize = abs;
}

// 窗口文本覆盖的行数（文本总落在行首边界上，末尾那个 '\n' 不算新行）
- (NSUInteger)mtLineCountOfWindowText:(NSString *)t {
    NSUInteger n = t.length;
    if (!n) return 1;
    NSUInteger nl = 0;
    for (NSUInteger i = 0; i < n; i++) if ([t characterAtIndex:i] == '\n') nl++;
    if (![t hasSuffix:@"\n"]) nl += 1;
    return MAX((NSUInteger)1, nl);
}

- (NSString *)mtTextForVirtualStart:(unsigned long long)vStart length:(unsigned long long)vLen {
    if (vStart > _workSize) return @"";
    if (vStart + vLen > _workSize) vLen = _workSize - vStart;
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:[self mtWorkPath]];
    if (!fh) return @"";
    NSData *d = nil;
    @try {
        [fh seekToFileOffset:vStart];
        d = [fh readDataOfLength:(NSUInteger)vLen];
    } @catch (__unused NSException *e) { d = nil; }
    [fh closeFile];
    NSString *s = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    if (!s) s = [[NSString alloc] initWithData:d encoding:NSISOLatin1StringEncoding];
    return s ?: @"";
}

- (void)mtLoadWindowFirstLine:(NSUInteger)first anchorLine:(NSInteger)anchor {
    NSUInteger total = [self mtLineCount];
    if (!total) return;
    if (first >= total) first = total - 1;
    NSUInteger end = MIN(first + kMTWindowLines, total);
    if (end <= first) end = first + 1;
    unsigned long long vStart = [self mtOffsetOfLine:first];
    unsigned long long vEnd = (end < total) ? [self mtOffsetOfLine:end] : _workSize;
    NSString *text = [self mtTextForVirtualStart:vStart length:(vEnd - vStart)];

    self.windowing = YES;
    _textView.showsVerticalScrollIndicator = NO;
    _textView.showsHorizontalScrollIndicator = NO;
    self.suppressShiftUntil = CACurrentMediaTime() + 0.8;
    _winFirstLine = first;
    _winOrig = [text copy];
    _textView.text = text;
    _textView.editable = !_readOnly;
    [_textView.undoManager removeAllActions];
    self.windowing = NO;
    _winLineCount = [self mtLineCountOfWindowText:text];
    _winStartByte = vStart;
    _winEndByte = vStart + (unsigned long long)[text lengthOfBytesUsingEncoding:NSUTF8StringEncoding];

    [self applySyntaxHighlight];
    [self updateGutter];
    [self updateInfo];

    NSInteger lineInWin = (anchor >= 0) ? (anchor - (NSInteger)first) : 0;
    lineInWin = MAX(0, MIN(lineInWin, (NSInteger)_winLineCount - 1));
    dispatch_async(dispatch_get_main_queue(), ^{
        [self mtScrollToLineInWindow:lineInWin animated:NO];
        [self updateGutter];
        [self mtUpdateThumb];
    });
}

- (void)mtScrollToLineInWindow:(NSInteger)lineInWin animated:(BOOL)animated {
    NSString *t = _textView.text ?: @"";
    if (!t.length) return;
    NSInteger want = MAX(0, lineInWin);
    NSUInteger loc = 0, seen = 0;
    while (seen < want) {
        NSRange r = [t rangeOfString:@"\n" options:0 range:NSMakeRange(loc, t.length - loc)];
        if (r.location == NSNotFound) break;
        loc = NSMaxRange(r);
        seen++;
    }
    NSLayoutManager *lm = _textView.layoutManager;
    [lm ensureLayoutForTextContainer:_textView.textContainer];
    if (loc >= t.length) {
        CGFloat maxY = MAX(0, _textView.contentSize.height - _textView.bounds.size.height);
        [_textView setContentOffset:CGPointMake(0, maxY) animated:animated];
        return;
    }
    NSRange gl = [lm glyphRangeForCharacterRange:NSMakeRange(loc, 1) actualCharacterRange:NULL];
    CGRect r = [lm boundingRectForGlyphRange:gl inTextContainer:_textView.textContainer];
    CGFloat y = MAX(0, r.origin.y + _textView.textContainerInset.top);
    [_textView setContentOffset:CGPointMake(0, y) animated:animated];
}

// 把工作副本里 [start, end) 换成 data（流式重写，内存恒定）
- (BOOL)mtReplaceWorkingRange:(unsigned long long)start end:(unsigned long long)end withData:(NSData *)data {
    NSString *work = [self mtWorkPath];
    NSString *tmp = [work stringByAppendingString:@".new"];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:tmp error:NULL];
    [fm createFileAtPath:tmp contents:[NSData data] attributes:nil];
    NSFileHandle *src = [NSFileHandle fileHandleForReadingAtPath:work];
    NSFileHandle *dst = [NSFileHandle fileHandleForWritingAtPath:tmp];
    if (!src || !dst) { [src closeFile]; [dst closeFile]; return NO; }
    BOOL ok = YES;
    @try {
        unsigned long long cursor = 0;
        while (cursor < start) {
            @autoreleasepool {
                unsigned long long n = MIN((unsigned long long)(1 << 20), start - cursor);
                [src seekToFileOffset:cursor];
                NSData *d = [src readDataOfLength:(NSUInteger)n];
                if (!d.length) { ok = NO; break; }
                [dst writeData:d];
                cursor += d.length;
            }
        }
        if (ok && data.length) [dst writeData:data];
        if (ok) {
            cursor = end;
            while (cursor < _workSize) {
                @autoreleasepool {
                    unsigned long long n = MIN((unsigned long long)(1 << 20), _workSize - cursor);
                    [src seekToFileOffset:cursor];
                    NSData *d = [src readDataOfLength:(NSUInteger)n];
                    if (!d.length) break;
                    [dst writeData:d];
                    cursor += d.length;
                }
            }
        }
    } @catch (NSException *e) { ok = NO; }
    [dst closeFile];
    [src closeFile];
    if (!ok) { [fm removeItemAtPath:tmp error:NULL]; return NO; }
    [fm removeItemAtPath:work error:NULL];
    return [fm moveItemAtPath:tmp toPath:work error:NULL];
}

// 提交窗口编辑：文本 diff → 直接替换工作副本里的窗口字节区间 → 重扫索引
- (void)mtCommitWindowEdits {
    if (!_windowed || self.windowing) return;
    NSString *now = _textView.text ?: @"";
    NSString *orig = _winOrig ?: @"";
    if ([now isEqualToString:orig]) return;
    if (!now.length || !orig.length) { _winOrig = [now copy]; return; }

    NSUInteger maxPre = MIN(now.length, orig.length);
    NSUInteger pre = 0;
    while (pre < maxPre && [now characterAtIndex:pre] == [orig characterAtIndex:pre]) pre++;
    NSUInteger maxSuf = maxPre - pre;
    NSUInteger suf = 0;
    while (suf < maxSuf &&
           [now characterAtIndex:now.length - 1 - suf] == [orig characterAtIndex:orig.length - 1 - suf]) suf++;

    NSString *preStr = [orig substringToIndex:pre];
    NSString *midStr = [now substringWithRange:NSMakeRange(pre, now.length - pre - suf)];
    NSString *oldMid = [orig substringWithRange:NSMakeRange(pre, orig.length - pre - suf)];
    unsigned long long delStart = _winStartByte + [preStr lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    unsigned long long delLen = [oldMid lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    NSData *ins = [midStr dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];

    if (![self mtReplaceWorkingRange:delStart end:(delStart + delLen) withData:ins]) {
        [self toast:@"写入工作副本失败"];
        return;
    }
    _winOrig = [now copy];
    [self mtBuildLineIndex];   // 行索引重扫（顺序读，很快）
    _winLineCount = [self mtLineCountOfWindowText:now];
    _winEndByte = _winStartByte + [now lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    [self updateGutter];
}

// 滚到窗口两头时整体换窗口
- (void)mtCheckWindowScroll {
    if (!_windowed || self.windowing || self.highlighting) return;
    if (CACurrentMediaTime() < self.suppressShiftUntil) return;
    CGFloat y = _textView.contentOffset.y;
    CGFloat h = _textView.bounds.size.height;
    CGFloat contentH = _textView.contentSize.height;
    if (contentH <= h + 1) return;
    NSUInteger total = [self mtLineCount];
    if (y + h > contentH - 160) {
        if (_winFirstLine + _winLineCount >= total) return;
        NSInteger topLine = (NSInteger)_winFirstLine + [self mtTopLineInWindow];
        [self mtCommitWindowEdits];
        NSUInteger nf = MAX(0, (NSInteger)_winFirstLine + (NSInteger)kMTWindowLines - 300);
        [self mtLoadWindowFirstLine:nf anchorLine:topLine];
    } else if (y < 40) {
        if (_winFirstLine == 0) return;
        NSInteger topLine = (NSInteger)_winFirstLine + [self mtTopLineInWindow];
        [self mtCommitWindowEdits];
        NSUInteger nf = (NSUInteger)MAX(0, (NSInteger)_winFirstLine - 300);
        [self mtLoadWindowFirstLine:nf anchorLine:topLine];
    }
}

- (NSInteger)mtTopLineInWindow {
    NSString *t = _textView.text ?: @"";
    if (!t.length) return 0;
    NSLayoutManager *lm = _textView.layoutManager;
    if (lm.numberOfGlyphs == 0) return 0;
    CGFloat y = _textView.contentOffset.y + _textView.textContainerInset.top + 2;
    NSUInteger gi = [lm glyphIndexForPoint:CGPointMake(4, y) inTextContainer:_textView.textContainer
                fractionOfDistanceThroughGlyph:NULL];
    NSUInteger ci = [lm characterIndexForGlyphAtIndex:MIN(gi, MAX((NSUInteger)0, lm.numberOfGlyphs - 1))];
    ci = MIN(ci, t.length);
    NSInteger lines = 0;
    for (NSUInteger i = 0; i < ci; i++) if ([t characterAtIndex:i] == '\n') lines++;
    return lines;
}

#pragma mark 缩略进度条

- (void)mtSetupThumb {
    if (_thumb) return;
    _thumb = [[MTWinThumbView alloc] initWithFrame:CGRectZero];
    __weak typeof(self) ws = self;
    ((MTWinThumbView *)_thumb).onDrag = ^(CGFloat frac) { [ws mtJumpToFraction:frac]; };
    [self.view addSubview:_thumb];
}

- (void)mtUpdateThumb {
    if (!_thumb) return;
    _thumb.hidden = !_windowed;
    if (!_windowed) return;
    NSUInteger total = MAX((NSUInteger)1, [self mtLineCount]);
    CGFloat h = MAX(_textView.bounds.size.height, 1);
    CGFloat contentH = MAX(_textView.contentSize.height, 1);
    CGFloat visible = MIN(1.0, h / contentH);
    CGFloat maxScroll = MAX(1, contentH - h);
    CGFloat inner = MIN(1.0, MAX(0.0, _textView.contentOffset.y / maxScroll));
    CGFloat frac = ((CGFloat)_winFirstLine + inner * (CGFloat)_winLineCount) / (CGFloat)total;
    CGFloat trackH = MAX(80, h - 48);
    CGFloat thumbH = MAX(36, trackH * visible);
    CGFloat y = _textView.frame.origin.y + 24 + (trackH - thumbH) * MIN(1.0, MAX(0.0, frac));
    _thumb.frame = CGRectMake(CGRectGetMaxX(_textView.frame) - 5, y, 4, thumbH);
    ((MTWinThumbView *)_thumb).frac = frac;
}

- (void)mtJumpToFraction:(CGFloat)frac {
    if (!_windowed) return;
    NSUInteger total = [self mtLineCount];
    if (!total) return;
    [self mtCommitWindowEdits];
    NSUInteger line = (NSUInteger)(frac * (CGFloat)(total - 1));
    line = MIN(line, total - 1);
    [self mtLoadWindowFirstLine:line anchorLine:-1];
    [_textView setContentOffset:CGPointMake(0, 0) animated:NO];
    [self updateInfo];
}

#pragma mark 保存（工作副本覆盖原文件）

- (void)mtSaveWindowed {
    [self mtCommitWindowEdits];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDictionary *attrs = [fm attributesOfItemAtPath:self.path error:NULL];
    NSString *work = [self mtWorkPath];
    NSError *err = nil;
    // 先尝试原子替换（同卷、可写时一步到位）
    NSURL *src = [NSURL fileURLWithPath:work];
    NSURL *dst = [NSURL fileURLWithPath:self.path];
    BOOL ok = [fm replaceItemAtURL:dst withItemAtURL:src backupItemName:nil options:0 resultingItemURL:NULL error:&err];
    if (!ok) {
        // 无写权限（rootless 的系统路径）：交给 root 服务整份拷回去
        NSString *copyFrom = [NSTemporaryDirectory() stringByAppendingPathComponent:@"mt_lf_install.bin"];
        [fm removeItemAtPath:copyFrom error:NULL];
        if ([fm copyItemAtPath:work toPath:copyFrom error:NULL] &&
            [MTRootFS available] &&
            [MTRootFS copyItemAtPath:copyFrom toPath:self.path error:&err]) {
            [MTRootFS chmodPath:self.path mode:(int)[attrs[NSFilePosixPermissions] unsignedShortValue] error:NULL];
            [MTRootFS chownPath:self.path uid:(int)[attrs[NSFileOwnerAccountID] intValue]
                            gid:(int)[attrs[NSFileGroupOwnerAccountID] intValue] error:NULL];
            ok = YES;
        }
        [fm removeItemAtPath:copyFrom error:NULL];
    }
    if (!ok) {
        [MTAlertCenter showWithTitle:@"保存失败" message:err.localizedDescription ?: @"无权限写入该路径"];
        return;
    }
    NSDictionary *a2 = [fm attributesOfItemAtPath:self.path error:NULL];
    _fileSizeBytes = [a2[NSFileSize] longLongValue];
    // 保存后原文件就是工作副本，重建工作副本 + 索引，保持后续编辑继续可用
    [self mtMakeWorkingCopy];
    [self mtBuildLineIndex];
    self.dirty = NO;
    [self updateSaveButton];
    NSUInteger keep = MIN(_winFirstLine, MAX((NSUInteger)0, [self mtLineCount] - 1));
    [self mtLoadWindowFirstLine:keep anchorLine:(NSInteger)keep];
    [self toast:@"已保存"];
}

#pragma mark 全文搜索（按行块流式）

- (unsigned long long)mtFind:(NSString *)q fromVirtual:(unsigned long long)from forward:(BOOL)forward foundLength:(NSUInteger *)foundLen {
    if (!q.length) return ULLONG_MAX;
    NSUInteger total = [self mtLineCount];
    if (!total) return ULLONG_MAX;
    const NSUInteger step = 300;
    NSUInteger qLen = [q lengthOfBytesUsingEncoding:NSUTF8StringEncoding];

    NSUInteger lo = 0, hi = total - 1;
    while (lo < hi) {
        NSUInteger mid = (lo + hi + 1) / 2;
        if ([self mtOffsetOfLine:mid] <= from) lo = mid; else hi = mid - 1;
    }
    NSUInteger startLine = lo;

    unsigned long long best = ULLONG_MAX;
    NSUInteger i = forward ? startLine : 0;
    while (i < total) {
        NSUInteger j = MIN(i + step, total);
        unsigned long long a = [self mtOffsetOfLine:i];
        unsigned long long b = (j < total) ? [self mtOffsetOfLine:MIN(j + 2, total)] : _workSize;
        NSString *s = [self mtTextForVirtualStart:a length:(b - a)];
        if (s.length) {
            NSRange scan = NSMakeRange(0, s.length);
            while (scan.length) {
                NSRange r = [s rangeOfString:q options:NSCaseInsensitiveSearch range:scan];
                if (r.location == NSNotFound) break;
                unsigned long long absOff = a + [[s substringToIndex:r.location] lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
                if (forward) {
                    if (absOff >= from) {
                        if (foundLen) *foundLen = qLen;
                        return absOff;
                    }
                } else if (absOff < from) {
                    best = absOff;
                    if (foundLen) *foundLen = qLen;
                }
                NSUInteger next = NSMaxRange(r);
                if (next >= scan.length) break;
                scan = NSMakeRange(next, s.length - next);
            }
        }
        if (j >= total) break;
        i += step;
    }
    return best;
}

- (NSUInteger)mtCharOffsetInString:(NSString *)s forUTF8Bytes:(unsigned long long)bytes {
    NSUInteger i = 0, used = 0;
    while (i < s.length && used < bytes) {
        unichar c = [s characterAtIndex:i];
        NSUInteger n = 1, adv;
        if (c >= 0xD800 && c <= 0xDBFF && i + 1 < s.length) {
            unichar c2 = [s characterAtIndex:i + 1];
            if (c2 >= 0xDC00 && c2 <= 0xDFFF) n = 2;
        }
        if (n == 2) adv = 4;
        else if (c < 0x80) adv = 1;
        else if (c < 0x800) adv = 2;
        else adv = 3;
        if (used + adv > bytes) break;
        used += adv;
        i += n;
    }
    return i;
}

- (void)mtSelectVirtualOffset:(unsigned long long)v length:(NSUInteger)len {
    NSUInteger total = [self mtLineCount];
    if (!total) return;
    NSUInteger lo = 0, hi = total - 1;
    while (lo < hi) {
        NSUInteger mid = (lo + hi + 1) / 2;
        if ([self mtOffsetOfLine:mid] <= v) lo = mid; else hi = mid - 1;
    }
    NSUInteger line = lo;
    unsigned long long lineStart = [self mtOffsetOfLine:line];
    if (line < _winFirstLine || line >= _winFirstLine + _winLineCount) {
        [self mtCommitWindowEdits];
        [self mtLoadWindowFirstLine:MAX(0, (NSInteger)line - 20) anchorLine:(NSInteger)line];
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSString *t = self->_textView.text ?: @"";
        unsigned long long rel = v - lineStart;
        NSUInteger ci = [self mtCharOffsetInString:t forUTF8Bytes:rel];
        NSUInteger l = MIN(len, t.length > ci ? t.length - ci : 0);
        [self->_textView setSelectedRange:NSMakeRange(ci, l)];
        [self->_textView scrollRangeToVisible:NSMakeRange(ci, 0)];
        [self updateInfo];
    });
}

- (void)mtSearchPromptWindowed {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"搜索整个文件"
                                                               message:@"大文件为流式扫描"
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:nil];
    __weak typeof(self) ws = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"查找" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *q = ac.textFields.firstObject.text;
        if (!q.length) return;
        [ws toast:@"搜索中…"];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSUInteger len = 0;
            unsigned long long v = [ws mtFind:q fromVirtual:0 forward:YES foundLength:&len];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (v == ULLONG_MAX) { [ws toast:@"未找到"]; return; }
                [ws mtSelectVirtualOffset:v length:len];
            });
        });
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end
