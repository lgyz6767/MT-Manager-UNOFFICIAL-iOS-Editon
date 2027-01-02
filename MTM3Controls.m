#import "MTM3Controls.h"
#import <mach-o/dyld.h>
#include <string.h>
#import "MTTheme.h"
#import "MTMaterialRipple.h"
#import <objc/runtime.h>

static NSString *const kMTM3PrefKey = @"mt_m3_controls";
static const NSInteger kMTM3OverlayTag = 7712;

BOOL MTM3Enabled(void) {
    // 1.2.2 起默认开启；用户手动关掉后以设置为准
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:kMTM3PrefKey] == nil) return YES;
    return [d boolForKey:kMTM3PrefKey];
}

#pragma mark - 图像小工具（一律经典位图上下文，不碰 CoreImage）

static UIImage *MTM3SolidImage(CGSize size, CGFloat radius, UIColor *color) {
    if (size.width <= 0 || size.height <= 0) return nil;
    UIGraphicsBeginImageContextWithOptions(size, NO, [UIScreen mainScreen].scale);
    [color setFill];
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size.width, size.height)
                                cornerRadius:radius] fill];
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    UIEdgeInsets cap = UIEdgeInsetsMake(0, size.height / 2.0, 0, size.height / 2.0);
    return [img resizableImageWithCapInsets:cap resizingMode:UIImageResizingModeStretch];
}

static UIImage *MTM3CircleImage(CGFloat d, UIColor *color, CGFloat halo) {
    CGSize s = CGSizeMake(d + halo * 2, d + halo * 2);
    UIGraphicsBeginImageContextWithOptions(s, NO, [UIScreen mainScreen].scale);
    if (halo > 0) {
        [[color colorWithAlphaComponent:0.12] setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, s.width, s.height)] fill];
    }
    [color setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(halo, halo, d, d)] fill];
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return [img imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

#pragma mark - M3 自绘开关

// Lynx2 同款开关的开启色：iOS 蓝
static UIColor *MTM3SwitchBlue(void) {
    return [UIColor colorWithRed:0.0 green:0.478 blue:1.0 alpha:1.0];   // #007AFF
}

@interface MTM3SwitchView : UIView
@property (nonatomic, assign) BOOL on;
@property (nonatomic, assign) BOOL dimmed;
@end

@implementation MTM3SwitchView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = YES;  // 自己接管触摸（见 MTM3SwitchView+MTM3Tap）
        self.opaque = NO;
    }
    return self;
}
- (void)setOn:(BOOL)on { _on = on; [self setNeedsDisplay]; }
- (void)setDimmed:(BOOL)dimmed { _dimmed = dimmed; [self setNeedsDisplay]; }

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    if (w < 2 || h < 2) return;

    // Lynx2 同款：iOS 原生开关的胶囊轨道 + 大圆 knob；开启态蓝色（#007AFF）
    UIColor *trackOff = [UIColor colorWithRed:0.23 green:0.23 blue:0.24 alpha:1.0];   // #3A3A3D
    UIColor *trackOn  = MTM3SwitchBlue();
    UIColor *knob     = [UIColor whiteColor];
    if (_dimmed) {
        trackOff = [trackOff colorWithAlphaComponent:0.4];
        trackOn = [trackOn colorWithAlphaComponent:0.4];
        knob = [knob colorWithAlphaComponent:0.4];
    }

    UIBezierPath *track = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, w, h)
                                                    cornerRadius:h / 2.0];
    [(_on ? trackOn : trackOff) setFill];
    [track fill];

    // knob：几乎占满轨高（两边各留 2pt），带轻微投影和无阴影区分态
    CGFloat inset = 2.0;
    CGFloat d = h - inset * 2.0;
    CGFloat x = _on ? (w - inset - d) : inset;
    CGRect kr = CGRectMake(x, inset, d, d);
    if (!_dimmed) {
        CGContextSaveGState(ctx);
        CGContextSetShadowWithColor(ctx, CGSizeMake(0, 1.5), 2.5, [UIColor colorWithWhite:0 alpha:0.32].CGColor);
        [[knob colorWithAlphaComponent:1.0] setFill];
        [[UIBezierPath bezierPathWithOvalInRect:kr] fill];
        CGContextRestoreGState(ctx);
    }
    [knob setFill];
    [[UIBezierPath bezierPathWithOvalInRect:kr] fill];
}
@end

#pragma mark - M3 开关触摸接管（直接挂在可见的 M3 开关上）

// 扩展管理页的开关是表格 cell 的 accessoryView，外面还会被美化插件换层，
// 「在开关旁边盖一个透明层」这种办法在这些场景里会失效（层被 cell 布局顶到下面 / 位置错过）。
// 这里改成：M3 开关自身吃触摸，点哪都是它，不依赖任何兄弟视图。
typedef void (^MTM3SwitchTapBlock)(void);

@interface MTM3SwitchView (MTM3Tap)
@property (nonatomic, copy) MTM3SwitchTapBlock mtm3Tap;
@end

@implementation MTM3SwitchView (MTM3Tap)

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (!self.hidden && self.alpha > 0.05 && self.userInteractionEnabled &&
        CGRectContainsPoint(self.bounds, point)) {
        return self;
    }
    return [super hitTest:point withEvent:event];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *t = touches.anyObject;
    CGPoint p = [t locationInView:self];
    if (self.mtm3Tap && CGRectContainsPoint(self.bounds, p)) {
        self.mtm3Tap();
        return;
    }
    [super touchesEnded:touches withEvent:event];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesCancelled:touches withEvent:event];
}

@end

#pragma mark - 调试日志（排障用，普通使用不产生内容）

static void M3Log(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[MTM3] %@", msg);
    NSString *dir = @"/var/mobile/Documents/MTFile";
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *path = [dir stringByAppendingPathComponent:@"m3.log"];
    NSString *line = [NSString stringWithFormat:@"%@ | %@\n", [NSDate date], msg];
    NSData *d = [line dataUsingEncoding:NSUTF8StringEncoding];
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:path]) {
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
        [fh seekToEndOfFile]; [fh writeData:d]; [fh closeFile];
    } else {
        [fm createFileAtPath:path contents:d attributes:nil];
    }
}

// UIAlertAction 的 handler 是私有 ivar（名字在各系统版本里不一定是 _handler），
// 先试 KVC，失败就把所有 block 类型的 ivar 挨个读一遍——取不到 handler 就会出现
// 「点按钮弹窗关了但什么都没发生」，所以这里必须稳。
static id MTM3ActionHandler(UIAlertAction *a) {
    if (!a) return nil;
    id h = nil;
    @try { h = [a valueForKey:@"handler"]; } @catch (NSException *e) { M3Log(@"KVC handler 失败: %@", e.reason); h = nil; }
    if (h) return h;
    // KVC 不行就沿整条类链找 block 类型 ivar：UIAlertAction 的实例常常是私有子类，
    // 只查 [a class] 会漏掉父类里的 _handler
    for (Class c = [a class]; c && c != [NSObject class]; c = class_getSuperclass(c)) {
        unsigned int n = 0;
        Ivar *ivs = class_copyIvarList(c, &n);
        for (unsigned int i = 0; ivs && i < n; i++) {
            const char *t = ivar_getTypeEncoding(ivs[i]);
            if (!t || t[0] != '@' || t[1] != '?') continue;
            @try { h = object_getIvar(a, ivs[i]); } @catch (NSException *e) { h = nil; }
            if (h) { if (ivs) free(ivs); return h; }
        }
        if (ivs) free(ivs);
    }
    return nil;
}

#pragma mark - 开关点击接管层

// 某些插件（开关美化、液态玻璃等）会把原生开关画到本体外面，甚至把触摸吃掉。
// 这里在开关正上方盖一层透明视图，点击直接改开关状态，原生控件即使被包住也点得到。
@interface MTM3SwitchTapCover : UIView
@property (nonatomic, weak) UISwitch *owner;
@end

@implementation MTM3SwitchTapCover

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = YES;
        UITapGestureRecognizer *g = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(coverTapped)];
        [self addGestureRecognizer:g];
    }
    return self;
}

- (void)coverTapped {
    M3Log(@"cover tapped");
    UISwitch *sw = self.owner;
    if (!sw || !sw.enabled || sw.hidden || sw.alpha < 0.05) return;
    BOOL v = !sw.isOn;
    [sw setOn:v animated:YES];
    [sw sendActionsForControlEvents:UIControlEventValueChanged];
    M3Log(@"switch tapped -> %d", (int)v);
}

@end

#pragma mark - M3 文本换行小工具

// 中文 / 长文件名没有空格，默认按词换行会把内容算成一行高度、实际绘制横向溢出卡片，
// 统一改成按字符换行并限制行数，任何超长文本都不再顶出屏幕。
static NSDictionary *M3Attr(UIFont *font, UIColor *color) {
    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
    ps.lineBreakMode = NSLineBreakByCharWrapping;
    return @{ NSFontAttributeName: font,
              NSForegroundColorAttributeName: color ?: [UIColor blackColor],
              NSParagraphStyleAttributeName: ps };
}

static CGFloat M3TextHeight(NSString *text, UIFont *font, CGFloat width, NSInteger maxLines) {
    if (!text.length || width <= 0) return 0;
    CGRect r = [text boundingRectWithSize:CGSizeMake(width, 9999)
                                  options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine
                               attributes:M3Attr(font, nil)
                                  context:nil];
    CGFloat one = ceil(font.lineHeight);
    CGFloat h = ceil(r.size.height);
    if (maxLines > 0 && h > one * maxLines) h = one * maxLines;
    return MAX(h, one);
}

#pragma mark - M3 弹窗（基础对话框 / 底部操作表）

@interface MTM3DialogController : UIViewController
@property (nonatomic, copy) NSString *dlgTitle;
@property (nonatomic, copy) NSString *dlgMessage;
@property (nonatomic, strong) NSArray<UIAlertAction *> *dlgActions;
@property (nonatomic, assign) BOOL asSheet;
@property (nonatomic, strong) NSArray<UITextField *> *dlgFields;   // 原 alert 的真实输入框（delegate/取值都还是它）
@property (nonatomic, strong) UIAlertController *srcAlert;         // 保活：输入框 delegate 就是原 alert
@property (nonatomic, strong) UIView *dlgCard;
@property (nonatomic, assign) CGFloat dlgKeyboardShift;
@end

@implementation MTM3DialogController

+ (instancetype)dialogWithAlert:(UIAlertController *)ac {
    NSArray *acts = ac.actions;
    if (!acts.count) return nil;
    MTM3DialogController *d = [MTM3DialogController new];
    d.dlgTitle = ac.title;
    d.dlgMessage = ac.message;
    d.dlgActions = acts;
    d.asSheet = (ac.preferredStyle == UIAlertControllerStyleActionSheet);
    if (ac.textFields.count && ac.textFields.count <= 2) {
        d.dlgFields = ac.textFields;
    }
    // 原 alert 必须一直持有：alert 释放后它的 action 上的 handler 会被清掉，
    // 表现就是「弹窗里显示正常、点下去 handler=无」，什么都不执行
    d.srcAlert = ac;
    NSInteger hc = 0;
    BOOL broken = NO;
    for (UIAlertAction *a in acts) {
        if (MTM3ActionHandler(a)) hc++;
        else if (a.style != UIAlertActionStyleCancel) broken = YES;   // 非取消项没 handler → 自绘必然点不动
    }
    if (broken) {
        // 兜底：handler 取不到时不要换成自绘弹窗，宁可显示系统弹窗也不能让按钮变哑巴
        M3Log(@"放弃自绘（有动作取不到 handler）title=%@", ac.title);
        return nil;
    }
    M3Log(@"dialog title=%@ actions=%lu withHandler=%ld fields=%lu", ac.title, (unsigned long)acts.count, (long)hc, (unsigned long)ac.textFields.count);
    d.modalPresentationStyle = UIModalPresentationOverFullScreen;
    d.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    return d;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];

    UIWindow *win = self.view.window ?: UIApplication.sharedApplication.keyWindow;
    CGFloat sw = win.bounds.size.width, sh = win.bounds.size.height;

    // 遮罩：M3 scrim 32%
    UIView *scrim = [[UIView alloc] initWithFrame:self.view.bounds];
    scrim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.32];
    scrim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissTapped)];
    [scrim addGestureRecognizer:tap];
    [self.view addSubview:scrim];

    UIColor *surface = [MTTheme panel];
    UIColor *titleColor = [MTTheme text];
    UIColor *bodyColor = [MTTheme textDim];
    UIColor *actionColor = [MTTheme accent];

    if (self.asSheet) {
        CGFloat rowH = 56, handleH = 22, padTop = self.dlgTitle.length ? 8 : 4;
        CGFloat titleH = self.dlgTitle.length ? 40 : 0;
        CGFloat content = padTop + handleH + titleH + rowH * self.dlgActions.count + 20;
        // 动作一多（比如「已选 N 项」有十几项）不能把卡片顶出屏幕，超了就固定高度 + 内部滚动
        CGFloat topSafe = 56;                       // 状态栏下沿
        CGFloat maxH = sh - topSafe - 60;           // 底部留出安全区
        CGFloat h = MIN(content, MAX(maxH, 240));
        BOOL scrollable = content > h + 1;

        UIView *sheet = [[UIView alloc] initWithFrame:CGRectMake(0, sh - h, sw, h)];
        sheet.backgroundColor = surface;
        sheet.layer.cornerRadius = 28;
        sheet.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
        sheet.clipsToBounds = YES;
        [self.view addSubview:sheet];

        UIView *handle = [[UIView alloc] initWithFrame:CGRectMake((sw - 32) / 2.0, padTop + 8, 32, 4)];
        handle.backgroundColor = [[MTTheme textDim] colorWithAlphaComponent:0.5];
        handle.layer.cornerRadius = 2;
        [sheet addSubview:handle];

        CGFloat y = padTop + handleH;
        if (self.dlgTitle.length) {
            UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(24, y, sw - 48, 40)];
            t.text = self.dlgTitle;
            t.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
            t.textColor = titleColor;
            [sheet addSubview:t];
            y += 40;
        }

        // 列表宿主：不超高就是 sheet 本身，超高就套一层滚动视图
        UIView *listHost = sheet;
        UIScrollView *scroll = nil;
        CGFloat listTop = y;
        if (scrollable) {
            CGFloat listH = h - listTop;
            scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, listTop, sw, listH)];
            scroll.showsVerticalScrollIndicator = YES;
            scroll.alwaysBounceVertical = YES;
            scroll.contentSize = CGSizeMake(sw, rowH * self.dlgActions.count + 20);
            scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
            [sheet addSubview:scroll];
            listHost = scroll;
            y = 0;
        }

        for (UIAlertAction *a in self.dlgActions) {
            UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
            b.frame = CGRectMake(0, y, sw, rowH);
            [b setTitle:a.title forState:UIControlStateNormal];
            b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
            b.contentEdgeInsets = UIEdgeInsetsMake(0, 24, 0, 24);
            b.titleLabel.font = [UIFont systemFontOfSize:16];
            [b setTitleColor:(a.style == UIAlertActionStyleDestructive ? [MTTheme danger] : titleColor)
                    forState:UIControlStateNormal];
            b.tag = [self.dlgActions indexOfObject:a];
            UITapGestureRecognizer *tg = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(rowTapped:)];
            [b addGestureRecognizer:tg];
            [MTMaterialRipple enableOnButton:b style:2];
            if (!a.isEnabled) { b.enabled = NO; b.alpha = 0.38; }
            [listHost addSubview:b];
            y += rowH;
        }
        return;
    }

    // 基础对话框：312 宽、28 圆角、标题 24sp、正文 14sp、按钮右对齐竖排
    CGFloat cw = MIN(312, sw - 48);
    CGFloat pad = 24;
    NSMutableArray *heights = [NSMutableArray array];
    CGFloat h = pad;
    UIFont *titleFont = [UIFont systemFontOfSize:24 weight:UIFontWeightMedium];
    if (self.dlgTitle.length) {
        // 标题最多两行、尾部省略，长文件名不会把卡片撑出屏幕
        CGFloat th = M3TextHeight(self.dlgTitle, titleFont, cw - pad * 2, 2);
        [heights addObject:@(th)];
        h += th + 16;
    } else {
        [heights addObject:@0];
    }
    UIFont *msgFont = [UIFont systemFontOfSize:14];
    CGFloat msgH = 0;
    if (self.dlgMessage.length) {
        msgH = M3TextHeight(self.dlgMessage, msgFont, cw - pad * 2, 6);
        h += msgH;
    }
    // M3 规范：按钮横排一行、右对齐（不再竖排三行，卡片过高会被键盘顶到顶栏）
    h += 8 + 52 + 12;

    // 输入框：M3 filled 文本框，直接把原 alert 的真实 UITextField 摆进去，
    // 这样调用方读 alert.textFields.firstObject.text 的写法完全不用改
    CGFloat fieldGap = 0;
    if (self.dlgFields.count) {
        fieldGap = 16;
        h += fieldGap;
        for (NSInteger i = 0; i < (NSInteger)self.dlgFields.count; i++) {
            h += 56 + (i ? 12 : 0);
        }
    }
    // 卡片最高不超过屏幕可视区，超了裁掉
    CGFloat maxCardH = sh - 140;
    if (h > maxCardH) h = maxCardH;
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, cw, h)];
    card.center = CGPointMake(sw / 2.0, sh / 2.0);
    self.dlgCard = card;
    card.backgroundColor = surface;
    card.layer.cornerRadius = 28;
    card.clipsToBounds = YES;
    [self.view addSubview:card];

    CGFloat y = pad;
    if (self.dlgTitle.length) {
        UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(pad, y, cw - pad * 2, [heights[0] floatValue])];
        t.text = self.dlgTitle;
        t.numberOfLines = 2;
        t.lineBreakMode = NSLineBreakByTruncatingTail;
        t.font = titleFont;
        t.textColor = titleColor;
        [card addSubview:t];
        y += [heights[0] floatValue] + 16;
    }
    if (msgH > 0) {
        UILabel *m = [[UILabel alloc] initWithFrame:CGRectMake(pad, y, cw - pad * 2, msgH)];
        m.text = self.dlgMessage;
        m.numberOfLines = 6;
        m.lineBreakMode = NSLineBreakByTruncatingTail;
        m.font = msgFont;
        m.textColor = bodyColor;
        [card addSubview:m];
        y += msgH;
    }
    if (self.dlgFields.count) {
        y += fieldGap;
        for (NSInteger i = 0; i < (NSInteger)self.dlgFields.count; i++) {
            if (i) y += 12;
            UITextField *tf = self.dlgFields[i];
            UIView *box = [[UIView alloc] initWithFrame:CGRectMake(pad, y, cw - pad * 2, 56)];
            box.backgroundColor = [MTTheme cell];
            box.layer.cornerRadius = 4;
            box.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
            box.clipsToBounds = YES;
            UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0, 55, cw - pad * 2, 1)];
            line.backgroundColor = [[MTTheme textDim] colorWithAlphaComponent:0.5];
            [box addSubview:line];
            // 系统 alert 的 textField 自带宽/高约束，搬进卡片后会把输入框撑得比卡片还宽，
            // 长文本时就溢出屏幕；这里摘掉这些约束，改成纯 frame 布局并裁剪
            tf.translatesAutoresizingMaskIntoConstraints = YES;
            for (NSLayoutConstraint *c in [tf.constraints copy]) {
                if (c.firstItem == tf &&
                    (c.firstAttribute == NSLayoutAttributeWidth ||
                     c.firstAttribute == NSLayoutAttributeHeight)) {
                    [tf removeConstraint:c];
                }
            }
            tf.clipsToBounds = YES;
            tf.adjustsFontSizeToFitWidth = NO;
            // 原生输入框只留文字，边框/背景全部交给 M3 容器
            tf.borderStyle = UITextBorderStyleNone;
            tf.backgroundColor = [UIColor clearColor];
            tf.textColor = titleColor;
            tf.tintColor = actionColor;
            if (!tf.font) tf.font = [UIFont systemFontOfSize:16];
            CGRect r = tf.frame;
            tf.frame = CGRectMake(16, (56 - MIN(28, MAX(24, r.size.height))) / 2.0,
                                  cw - pad * 2 - 32, MIN(28, MAX(24, r.size.height)));
            [box addSubview:tf];
            [card addSubview:box];
            y += 56;
        }
    }
    y += 8;
    {
        UIFont *bf = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        CGFloat availW = cw - pad * 2;
        CGFloat gap = 8;
        NSMutableArray *ws = [NSMutableArray array];
        CGFloat total = 0;
        for (UIAlertAction *a in self.dlgActions) {
            CGFloat tw = ceil([a.title sizeWithAttributes:@{NSFontAttributeName:bf}].width);
            CGFloat w = MAX(64, tw + 32);
            [ws addObject:@(w)];
            total += w;
        }
        total += gap * MAX(0, (NSInteger)self.dlgActions.count - 1);
        if (total > availW) {   // 太长就整体等比压缩，保证仍是一行
            CGFloat k = availW / total;
            for (NSInteger i = 0; i < (NSInteger)ws.count; i++) ws[i] = @([ws[i] floatValue] * k);
        }
        // 倒序从右往左摆：数组里最后一个动作在最右边（确定/删除贴右）
        CGFloat bx = cw - pad;
        for (NSInteger i = (NSInteger)self.dlgActions.count - 1; i >= 0; i--) {
            UIAlertAction *a = self.dlgActions[i];
            CGFloat w = [ws[i] floatValue];
            bx -= w;
            UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
            b.frame = CGRectMake(bx, y, w, 52);
            [b setTitle:a.title forState:UIControlStateNormal];
            b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
            b.titleLabel.font = bf;
            b.titleLabel.adjustsFontSizeToFitWidth = YES;
            b.titleLabel.minimumScaleFactor = 0.8;
            b.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
            [b setTitleColor:(a.style == UIAlertActionStyleDestructive ? [MTTheme danger] : actionColor)
                    forState:UIControlStateNormal];
            b.tag = i;
            UITapGestureRecognizer *tg = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(rowTapped:)];
            [b addGestureRecognizer:tg];
            [MTMaterialRipple enableOnButton:b style:2];
            if (!a.isEnabled) { b.enabled = NO; b.alpha = 0.38; }
            [card addSubview:b];
            bx -= gap;
        }
    }

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(dlgKeyboard:)
                                                 name:UIKeyboardWillChangeFrameNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(dlgKeyboard:)
                                                 name:UIKeyboardWillHideNotification object:nil];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!self.dlgFields.count) return;
    // 原 alert 没上屏，键盘要自己拉起来；稍等一拍，确保键盘通知能被我们收到
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        @try { [self.dlgFields.firstObject becomeFirstResponder]; } @catch (NSException *e) {}
    });
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

// 键盘挡住卡片就把整张卡片往上顶
- (void)dlgKeyboard:(NSNotification *)n {
    if (!self.dlgCard) return;
    CGFloat shift = 0;
    if (![n.name isEqualToString:UIKeyboardWillHideNotification]) {
        CGRect kb = [n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
        kb = [self.view convertRect:kb fromView:nil];
        CGFloat kbTop = CGRectGetMinY(kb);
        CGFloat cardH = self.dlgCard.bounds.size.height;
        CGFloat cardTop = self.view.bounds.size.height / 2.0 - cardH / 2.0;   // 居中位置（未位移）
        CGFloat cardBottom = cardTop + cardH;
        if (kbTop < self.view.bounds.size.height - 1 && cardBottom > kbTop - 16) {
            shift = cardBottom - (kbTop - 16);
        }
    }
    [UIView animateWithDuration:0.22 animations:^{
        self.dlgCard.transform = CGAffineTransformMakeTranslation(0, -shift);
    }];
}

- (void)rowTapped:(UITapGestureRecognizer *)g {
    [self actionTapped:(UIButton *)g.view];
}

- (void)actionTapped:(UIButton *)b {
    NSInteger idx = b.tag;
    M3Log(@"rowTap idx=%ld", (long)idx);
    if (idx < 0 || idx >= (NSInteger)self.dlgActions.count) return;
    UIAlertAction *a = self.dlgActions[idx];
    id handler = MTM3ActionHandler(a);
    M3Log(@"tap idx=%ld title=%@ handler=%@", (long)idx, a.title, handler ? @"有" : @"无");
    for (UITextField *tf in self.dlgFields) { if (tf.isFirstResponder) [tf resignFirstResponder]; }
    [self dismissViewControllerAnimated:YES completion:^{
        if (handler) {
            void (^blk)(UIAlertAction *) = handler;
            blk(a);
        }
    }];
}

- (void)dismissTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

#pragma mark - 安装 hook


// 只交换目标类自己的方法：原方法若是从父类继承来的（例如 UIView 的 didMoveToSuperview），
// 直接 exchange 会污染父类，导致所有 UIView 都跑到我们的回调里再 unrecognized selector 崩溃。
static void MTM3Swizzle(Class cls, SEL orig, SEL repl) {
    Method o = class_getInstanceMethod(cls, orig);
    Method r = class_getInstanceMethod(cls, repl);
    if (!o || !r) return;
    if (class_addMethod(cls, orig, method_getImplementation(r), method_getTypeEncoding(r))) {
        class_replaceMethod(cls, repl, method_getImplementation(o), method_getTypeEncoding(o));
    } else {
        method_exchangeImplementations(o, r);
    }
}

@interface UISwitch (MTM3)
@end

// 开关美化插件（liquidass 等）会 swizzle UIView 的 insertSubview:/addSubview:，对我们插入的自绘层
// 调它自己的私有方法 → 抛 unrecognized selector 把整个进程 abort 掉。所以先探一下再决定要不要插。
static int MTM3LiquidassLoaded(void) {
    static int cached = -1;
    if (cached >= 0) return cached;
    cached = 0;
    uint32_t n = _dyld_image_count();
    for (uint32_t i = 0; i < n; i++) {
        const char *nm = _dyld_get_image_name(i);
        if (nm && strstr(nm, "liquidass")) { cached = 1; break; }
    }
    if (!cached && NSClassFromString(@"LGLiquidAssAdapter")) cached = 1;
    return cached;
}

static char kMTM3OverlayKey;
static char kMTM3HiddenKey;
static char kMTM3CoverKey;

// 用户装了开关美化插件（原生开关被拉宽拉长、画到本体 bounds 外面），只靠 overlay 盖不住。
// overlay 铺好之后把原生开关的子视图/子层一起藏掉；关掉 M3 时原样恢复。
static void MTM3HideNative(UISwitch *sw, BOOL hide) {
    if (![sw isKindOfClass:[UISwitch class]]) return;
    // 每次都全量扫一遍：美化插件会在布局之后才把自己画的子视图塞进来，
    // 只藏一次会被它后加的东西漏掉（表现为开关旁边露出一块白色）
    objc_setAssociatedObject(sw, &kMTM3HiddenKey, @(hide), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (UIView *v in sw.subviews) if (v.hidden != hide) v.hidden = hide;
    for (CALayer *l in sw.layer.sublayers) if (l.hidden != hide) l.hidden = hide;
}

@implementation UISwitch (MTM3)

// 关键：overlay 不能在本视图的 layoutSubviews 里 addSubview（会触发再次布局 → 递归，
// 之前的现象就是递归后 overlay 一直没上屏、原生子视图已被藏起来，开关变成"空气"）。
// 现在 overlay 作为兄弟视图插在开关上方，原生外观完全不动，overlay 万一没画出来也还能点。
- (void)mtm3_syncOverlay {
    MTM3SwitchView *ov = objc_getAssociatedObject(self, &kMTM3OverlayKey);
    if (!MTM3Enabled()) {
        [ov removeFromSuperview];
        objc_setAssociatedObject(self, &kMTM3OverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        MTM3HideNative(self, NO);
        [objc_getAssociatedObject(self, &kMTM3CoverKey) removeFromSuperview];
        objc_setAssociatedObject(self, &kMTM3CoverKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!self.superview || self.hidden || self.alpha < 0.05 ||
        self.bounds.size.width < 2 || self.bounds.size.height < 2) {
        ov.hidden = YES;
        MTM3HideNative(self, NO);
        return;
    }
    if (!ov) {
        if (MTM3LiquidassLoaded()) {
            // 装了美化插件：不放自绘层，退回原生开关只改颜色（可点、不崩）
            self.onTintColor = MTM3SwitchBlue();
            MTM3HideNative(self, NO);
            return;
        }
        MTM3SwitchView *fresh = [[MTM3SwitchView alloc] initWithFrame:self.frame];
        @try {
            [self.superview insertSubview:fresh aboveSubview:self];
        } @catch (NSException *e) {
            NSLog(@"[MTM3] overlay 插入被插件拦截，回退原生开关: %@ %@", e.name, e.reason);
            [fresh removeFromSuperview];
            self.onTintColor = MTM3SwitchBlue();
            MTM3HideNative(self, NO);
            return;
        }
        objc_setAssociatedObject(self, &kMTM3OverlayKey, fresh, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ov = fresh;
    }
    ov.hidden = NO;
    if (!CGRectEqualToRect(ov.frame, self.frame)) ov.frame = self.frame;   // 同一 superview 坐标系
    ov.on = self.isOn;
    ov.dimmed = !self.enabled;
    MTM3HideNative(self, YES);

    // 点击回调直接绑在自绘开关上；原生开关没被藏干净时点它自己也能切，两条路都通
    __weak UISwitch *weakSw = self;
    ov.mtm3Tap = ^{
        UISwitch *sw = weakSw;
        if (!sw || !sw.enabled || sw.hidden || sw.alpha < 0.05) return;
        BOOL v = !sw.isOn;
        [sw setOn:v animated:YES];
        [sw sendActionsForControlEvents:UIControlEventValueChanged];
    };
    // 老版本留在视图层级里的盖层清掉，避免挡住别的东西
    UIView *cover = objc_getAssociatedObject(self, &kMTM3CoverKey);
    if (cover) { [cover removeFromSuperview]; objc_setAssociatedObject(self, &kMTM3CoverKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    if ([self.superview.subviews lastObject] != ov) [self.superview bringSubviewToFront:ov];   // 压过美化插件的图层
}

- (void)mtm3_layoutSubviews {
    [self mtm3_layoutSubviews];   // 原实现
    static NSInteger busy = 0;
    if (busy) return;             // 重入直接返回，原实现已经跑过了
    busy++;
    [self mtm3_syncOverlay];
    busy--;
}

- (void)mtm3_sendActionsForControlEvents:(UIControlEvents)events {
    [self mtm3_sendActionsForControlEvents:events];   // 原实现
    if (events & UIControlEventValueChanged) {
        M3Log(@"switch valueChanged isOn=%d", (int)self.isOn);
        [self mtm3_syncOverlay];
    }
}

- (void)mtm3_setOn:(BOOL)on animated:(BOOL)animated {
    [self mtm3_setOn:on animated:animated];
    [self mtm3_syncOverlay];
}

- (void)mtm3_didMoveToSuperview {
    [self mtm3_didMoveToSuperview];
    // 移出层级时把 overlay 一起收掉，避免残影
    if (!self.superview) {
        MTM3SwitchView *ov = objc_getAssociatedObject(self, &kMTM3OverlayKey);
        [ov removeFromSuperview];
        objc_setAssociatedObject(self, &kMTM3OverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [objc_getAssociatedObject(self, &kMTM3CoverKey) removeFromSuperview];
        objc_setAssociatedObject(self, &kMTM3CoverKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    [self mtm3_syncOverlay];
}

@end

@interface UISlider (MTM3)
@end

@implementation UISlider (MTM3)

- (void)mtm3_applyLook {
    BOOL has = [objc_getAssociatedObject(self, @selector(mtm3_applyLook)) boolValue];
    if (!MTM3Enabled()) {
        if (has) {
            [self setMinimumTrackImage:nil forState:UIControlStateNormal];
            [self setMaximumTrackImage:nil forState:UIControlStateNormal];
            [self setThumbImage:nil forState:UIControlStateNormal];
            objc_setAssociatedObject(self, @selector(mtm3_applyLook), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (has) return;
    UIColor *active = [MTTheme accent];
    UIColor *inactive = [[MTTheme textDim] colorWithAlphaComponent:0.28];
    [self setMinimumTrackImage:MTM3SolidImage(CGSizeMake(20, 4), 2, active) forState:UIControlStateNormal];
    [self setMaximumTrackImage:MTM3SolidImage(CGSizeMake(20, 4), 2, inactive) forState:UIControlStateNormal];
    [self setThumbImage:MTM3CircleImage(20, active, 0) forState:UIControlStateNormal];
    objc_setAssociatedObject(self, @selector(mtm3_applyLook), @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void)mtm3_layoutSubviews {
    [self mtm3_layoutSubviews];
    [self mtm3_applyLook];
}

@end

@interface UIViewController (MTM3Present)
@end

@implementation UIViewController (MTM3Present)

- (void)mtm3_presentViewController:(UIViewController *)vc animated:(BOOL)animated completion:(void (^)(void))completion {
    if (MTM3Enabled() && [vc isKindOfClass:[UIAlertController class]]) {
        UIAlertController *ac = (UIAlertController *)vc;
        // 带输入框的（重命名 / 路径 / 搜索…）也走 M3：把真实 UITextField 搬进自绘卡片，键盘照常
        if (ac.textFields.count <= 2) {
            // 自绘弹窗出任何问题都退回系统弹窗，绝不让弹窗本身把 App 拖崩
            MTM3DialogController *dlg = nil;
            @try { dlg = [MTM3DialogController dialogWithAlert:ac]; }
            @catch (NSException *e) { dlg = nil; }
            if (dlg) {
                [self mtm3_presentViewController:dlg animated:animated completion:completion];
                return;
            }
        }
    }
    [self mtm3_presentViewController:vc animated:animated completion:completion];
}

@end

void MTM3Install(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        MTM3Swizzle([UISwitch class], @selector(layoutSubviews), @selector(mtm3_layoutSubviews));
        MTM3Swizzle([UISwitch class], @selector(setOn:animated:), @selector(mtm3_setOn:animated:));
        MTM3Swizzle([UISwitch class], @selector(didMoveToSuperview), @selector(mtm3_didMoveToSuperview));
        MTM3Swizzle([UISwitch class], @selector(sendActionsForControlEvents:), @selector(mtm3_sendActionsForControlEvents:));
        MTM3Swizzle([UISlider class], @selector(layoutSubviews), @selector(mtm3_layoutSubviews));
        MTM3Swizzle([UIViewController class], @selector(presentViewController:animated:completion:),
                    @selector(mtm3_presentViewController:animated:completion:));
    });
}

static void MTM3Walk(UIView *v) {
    if ([v isKindOfClass:[UISwitch class]]) [(UISwitch *)v mtm3_syncOverlay];
    else if ([v isKindOfClass:[UISlider class]]) [(UISlider *)v mtm3_applyLook];
    for (UIView *s in [v.subviews copy]) MTM3Walk(s);   // 插入/移除 overlay 时不能边枚举边改
}

void MTM3RefreshAll(void) {
    for (UIWindow *w in UIApplication.sharedApplication.windows) MTM3Walk(w);
}
