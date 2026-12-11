#import "MTTextViewerController.h"
#include <string.h>
#import "MTRootFS.h"
#import "MTZipEdit.h"
#import "MTAlertCenter.h"
#import "MTFileVectorIcon.h"
#import "MTTheme.h"
#import "MTAndroidBackLink.h"
#import "MTWebViewController.h"

static const long long kMaxEditableSize = 2 * 1024 * 1024;
static const CGFloat kGutterW = 28.0;   // 截图比例 78/1080 ≈ 7.2%，375pt 屏约 27pt

@interface MTGutterView : UIView
@property (nonatomic, strong) UIFont *numFont;
@property (nonatomic, strong) UIColor *numColor;
@property (nonatomic, assign) NSInteger lineCount;
@property (nonatomic, copy) NSArray<NSNumber *> *lineTops;   // 每个逻辑行首行的 y（自动换行后仍对齐）
@property (nonatomic, assign) CGFloat lineHeight;
@property (nonatomic, assign) CGFloat offsetY;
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
    if (self.lineTops.count == 0) {
        CGFloat top0 = top;
        NSInteger first0 = MAX(0, (NSInteger)floor(-top0 / h));
        NSInteger last0 = MIN(self.lineCount - 1, (NSInteger)ceil((CGRectGetHeight(self.bounds) - top0) / h));
        for (NSInteger i = first0; i <= last0; i++) {
            NSString *str = [NSString stringWithFormat:@"%ld", (long)(i + 1)];
            [str drawInRect:CGRectMake(0, top0 + i * h, self.bounds.size.width - 5, h) withAttributes:attrs];
        }
        return;
    }
    for (NSInteger i = 0; i < (NSInteger)self.lineTops.count; i++) {
        CGFloat y = top + [self.lineTops[i] doubleValue];
        if (y + h < -h || y > CGRectGetHeight(self.bounds)) continue;
        NSString *str = [NSString stringWithFormat:@"%ld", (long)(i + 1)];
        [str drawInRect:CGRectMake(0, y, self.bounds.size.width - 5, h) withAttributes:attrs];
    }
}
@end

static UIColor *MTEdColor(NSUInteger rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0 alpha:1.0];
}

@interface MTTextViewerController () <UITextViewDelegate, MTBackable>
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
    _gutter.frame = CGRectMake(0, contentTop, kGutterW, contentH);
    [self.view viewWithTag:820].frame = CGRectMake(kGutterW - 0.5, contentTop, 0.5, contentH);
    _textView.frame = CGRectMake(kGutterW, contentTop, w - kGutterW, contentH);
    [self syncTextContainerWidth];
    [self updateGutter];
    [self updateInfo];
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
    if (size > kMaxEditableSize) { _readOnly = YES; _textView.editable = NO; }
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
    if ([keyPath isEqualToString:@"contentOffset"]) [self updateGutter];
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
    _gutterView.lineCount = MAX(lines, total);
    _gutterView.frame = _gutter.bounds;
    _gutterView.lineHeight = self.lineH;
    _gutterView.offsetY = -_textView.contentOffset.y;   // tops 里已经含 textContainerInset.top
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
    NSUInteger lastNL = [pre rangeOfString:@"\n" options:NSBackwardsSearch].location;
    NSInteger col = (lastNL == NSNotFound) ? (NSInteger)loc + 1 : (NSInteger)(loc - lastNL);
    _infoLabel.text = [NSString stringWithFormat:@"%ld:%ld   UTF-8", (long)line, (long)col];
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


@end
