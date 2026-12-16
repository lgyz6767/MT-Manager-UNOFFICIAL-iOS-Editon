#import "MTM3Controls.h"
#import "MTTheme.h"
#import "MTMaterialRipple.h"
#import <objc/runtime.h>

static NSString *const kMTM3PrefKey = @"mt_m3_controls";
static const NSInteger kMTM3OverlayTag = 7712;

BOOL MTM3Enabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kMTM3PrefKey];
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

@interface MTM3SwitchView : UIView
@property (nonatomic, assign) BOOL on;
@property (nonatomic, assign) BOOL dimmed;
@end

@implementation MTM3SwitchView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = NO;   // 触摸交给原生 UISwitch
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

    // M3 开关：轨道全圆角，thumb 为直径约 2/3 轨高的圆，关闭态灰、开启态 accent
    UIColor *trackOff = [UIColor colorWithWhite:0.35 alpha:1.0];
    UIColor *trackOn  = [MTTheme accent];
    UIColor *thumbOff = [UIColor colorWithWhite:0.62 alpha:1.0];
    UIColor *thumbOn  = [UIColor colorWithWhite:0.08 alpha:1.0];
    if (_dimmed) {
        trackOff = [trackOff colorWithAlphaComponent:0.38];
        trackOn = [trackOn colorWithAlphaComponent:0.38];
        thumbOff = [thumbOff colorWithAlphaComponent:0.38];
        thumbOn = [thumbOn colorWithAlphaComponent:0.38];
    }
    UIBezierPath *track = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, w, h)
                                                    cornerRadius:h / 2.0];
    [(_on ? trackOn : trackOff) setFill];
    [track fill];

    CGFloat d = h * 0.66;
    CGFloat inset = (h - d) / 2.0;
    CGFloat x = _on ? (w - inset - d) : inset;
    UIBezierPath *thumb = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(x, inset, d, d)];
    [(_on ? thumbOn : thumbOff) setFill];
    [thumb fill];
}
@end

#pragma mark - M3 弹窗（基础对话框 / 底部操作表）

@interface MTM3DialogController : UIViewController
@property (nonatomic, copy) NSString *dlgTitle;
@property (nonatomic, copy) NSString *dlgMessage;
@property (nonatomic, strong) NSArray<UIAlertAction *> *dlgActions;
@property (nonatomic, assign) BOOL asSheet;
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
        CGFloat h = padTop + handleH + (self.dlgTitle.length ? 40 : 0) + rowH * self.dlgActions.count + 20;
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
            [b addTarget:self action:@selector(actionTapped:) forControlEvents:UIControlEventTouchUpInside];
            [MTMaterialRipple enableOnButton:b style:2];
            if (!a.isEnabled) { b.enabled = NO; b.alpha = 0.38; }
            [sheet addSubview:b];
            y += rowH;
        }
        return;
    }

    // 基础对话框：312 宽、28 圆角、标题 24sp、正文 14sp、按钮右对齐竖排
    CGFloat cw = MIN(312, sw - 48);
    CGFloat pad = 24;
    NSMutableArray *heights = [NSMutableArray array];
    CGFloat h = pad;
    if (self.dlgTitle.length) {
        CGSize s = [self.dlgTitle boundingRectWithSize:CGSizeMake(cw - pad * 2, 999)
                                               options:NSStringDrawingUsesLineFragmentOrigin
                                            attributes:@{NSFontAttributeName:[UIFont systemFontOfSize:24 weight:UIFontWeightMedium]}
                                               context:nil].size;
        [heights addObject:@(ceil(s.height))];
        h += ceil(s.height) + 16;
    } else {
        [heights addObject:@0];
    }
    CGFloat msgH = 0;
    if (self.dlgMessage.length) {
        msgH = ceil([self.dlgMessage boundingRectWithSize:CGSizeMake(cw - pad * 2, 999)
                                                  options:NSStringDrawingUsesLineFragmentOrigin
                                               attributes:@{NSFontAttributeName:[UIFont systemFontOfSize:14]}
                                                  context:nil].size.height);
        h += msgH;
    }
    h += 8 + 52 * self.dlgActions.count + 8;

    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, cw, h)];
    card.center = CGPointMake(sw / 2.0, sh / 2.0);
    card.backgroundColor = surface;
    card.layer.cornerRadius = 28;
    card.clipsToBounds = YES;
    [self.view addSubview:card];

    CGFloat y = pad;
    if (self.dlgTitle.length) {
        UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(pad, y, cw - pad * 2, [heights[0] floatValue])];
        t.text = self.dlgTitle;
        t.numberOfLines = 0;
        t.font = [UIFont systemFontOfSize:24 weight:UIFontWeightMedium];
        t.textColor = titleColor;
        [card addSubview:t];
        y += [heights[0] floatValue] + 16;
    }
    if (msgH > 0) {
        UILabel *m = [[UILabel alloc] initWithFrame:CGRectMake(pad, y, cw - pad * 2, msgH)];
        m.text = self.dlgMessage;
        m.numberOfLines = 0;
        m.font = [UIFont systemFontOfSize:14];
        m.textColor = bodyColor;
        [card addSubview:m];
        y += msgH;
    }
    y += 8;
    for (UIAlertAction *a in self.dlgActions) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(0, y, cw, 52);
        [b setTitle:a.title forState:UIControlStateNormal];
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentRight;
        b.contentEdgeInsets = UIEdgeInsetsMake(0, pad, 0, pad);
        b.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        [b setTitleColor:(a.style == UIAlertActionStyleDestructive ? [MTTheme danger] : actionColor)
                forState:UIControlStateNormal];
        b.tag = [self.dlgActions indexOfObject:a];
        [b addTarget:self action:@selector(actionTapped:) forControlEvents:UIControlEventTouchUpInside];
        [MTMaterialRipple enableOnButton:b style:2];
        if (!a.isEnabled) { b.enabled = NO; b.alpha = 0.38; }
        [card addSubview:b];
        y += 52;
    }
}

- (void)actionTapped:(UIButton *)b {
    NSInteger idx = b.tag;
    if (idx < 0 || idx >= (NSInteger)self.dlgActions.count) return;
    UIAlertAction *a = self.dlgActions[idx];
    id handler = nil;
    @try { handler = [a valueForKey:@"handler"]; } @catch (__unused NSException *e) { handler = nil; }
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


static void MTM3Swizzle(Class cls, SEL orig, SEL repl) {
    Method a = class_getInstanceMethod(cls, orig);
    Method b = class_getInstanceMethod(cls, repl);
    if (!a || !b) return;
    method_exchangeImplementations(a, b);
}

@interface UISwitch (MTM3)
@end

@implementation UISwitch (MTM3)

- (void)mtm3_layoutSubviews {
    [self mtm3_layoutSubviews];   // 原实现
    if (!MTM3Enabled()) {
        UIView *ov = [self viewWithTag:kMTM3OverlayTag];
        if (ov) {
            [ov removeFromSuperview];
            for (UIView *v in self.subviews) v.hidden = NO;
        }
        return;
    }
    for (UIView *v in self.subviews) {
        if (v.tag != kMTM3OverlayTag) v.hidden = YES;
    }
    MTM3SwitchView *ov = (MTM3SwitchView *)[self viewWithTag:kMTM3OverlayTag];
    if (!ov) {
        ov = [[MTM3SwitchView alloc] initWithFrame:self.bounds];
        ov.tag = kMTM3OverlayTag;
        [self addSubview:ov];
    }
    ov.frame = self.bounds;
    ov.on = self.isOn;
    ov.dimmed = !self.enabled;
}

- (void)mtm3_setOn:(BOOL)on animated:(BOOL)animated {
    [self mtm3_setOn:on animated:animated];
    [self setNeedsLayout];
    dispatch_async(dispatch_get_main_queue(), ^{ [self setNeedsLayout]; });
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
        // 带输入框的（重命名 / 路径 / 搜索）保留系统键盘弹窗，自绘版没有输入通道
        if (ac.textFields.count == 0) {
            MTM3DialogController *dlg = [MTM3DialogController dialogWithAlert:ac];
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
        MTM3Swizzle([UISlider class], @selector(layoutSubviews), @selector(mtm3_layoutSubviews));
        MTM3Swizzle([UIViewController class], @selector(presentViewController:animated:completion:),
                    @selector(mtm3_presentViewController:animated:completion:));
    });
}

static void MTM3Walk(UIView *v) {
    if ([v isKindOfClass:[UISwitch class]] || [v isKindOfClass:[UISlider class]]) {
        [v setNeedsLayout];
    }
    for (UIView *s in v.subviews) MTM3Walk(s);
}

void MTM3RefreshAll(void) {
    for (UIWindow *w in UIApplication.sharedApplication.windows) MTM3Walk(w);
}
