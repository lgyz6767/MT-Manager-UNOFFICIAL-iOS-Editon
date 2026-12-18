#import "MTMaterialRipple.h"
#import <objc/runtime.h>
#include <math.h>

// 参数对齐 Material 官方实现（MDCRippleLayer / Android RippleDrawable）：
//   展开 225ms（standard 曲线 cubic-bezier(.4,0,.2,1)）、起手淡入 75ms、
//   松手淡出 150ms、起手半径 = 长边一半 × 0.6、终点半径 = 按压点到最远角、
//   按压态叠色 12%（M3 state layer）。旧版是 30% 白 + 从中心炸开 + 自己淡掉，
//   所以看起来像「闪一下」而不是涟漪。
static const CGFloat kMTRippleDown   = 0.225;
static const CGFloat kMTRippleUp     = 0.150;
static const CGFloat kMTRippleFadeIn = 0.075;
static const CGFloat kMTRippleStart  = 0.6;
static const CGFloat kMTRippleAlpha  = 0.12;

static const void *kMTRippleBinderKey = &kMTRippleBinderKey;

#pragma mark - 单个按钮的波纹宿主

@interface MTRippleBinder : NSObject <UIGestureRecognizerDelegate>
@property (nonatomic, weak) UIButton *button;
@property (nonatomic, assign) NSInteger style;
@property (nonatomic, strong) CALayer *host;        // 裁剪容器：圆角矩形 / 圆形 / 直角
@property (nonatomic, strong) CAShapeLayer *wave;   // 当前这一圈
@end

@implementation MTRippleBinder

- (instancetype)initWithButton:(UIButton *)button style:(NSInteger)style {
    if ((self = [super init])) {
        _button = button;
        _style = style;

        _host = [CALayer layer];
        _host.name = @"mt.material.ripple.host";
        // style 3（底栏块）要“溢出键位”画，不能被自己的 bounds 裁掉
        _host.masksToBounds = (_style != 3);
        _host.backgroundColor = [UIColor clearColor].CGColor;
        [button.layer insertSublayer:_host atIndex:0];   // 压在文字/图标之下，和安卓一致
        if (_style == 3) {
            // 按钮自己和底栏都不能裁，否则高亮块在键位边界被切平
            button.layer.masksToBounds = NO;
            button.clipsToBounds = NO;
            UIView *sv = button.superview;
            while (sv && sv != button.window) {
                sv.clipsToBounds = NO;
                sv.layer.masksToBounds = NO;
                sv = sv.superview;
            }
        }

        UILongPressGestureRecognizer *g =
            [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(pressed:)];
        g.minimumPressDuration = 0;
        g.allowableMovement = CGFLOAT_MAX;   // 按住后手指移开也不取消，保持按压态
        g.cancelsTouchesInView = NO;         // 别吞掉按钮自己的点击事件
        g.delegate = self;
        [button addGestureRecognizer:g];
    }
    return self;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}

- (CGFloat)cornerRadiusForBounds:(CGRect)b {
    if (_style == 1) return MIN(b.size.width, b.size.height) / 2.0;
    if (_style == 2) return 0;
    if (_style == 3) return MIN(20.0, MIN(b.size.width, b.size.height) * 0.42);   // 底栏：方形圆角块
    return 10.0;
}

// style 3（底栏条块）：高亮区比按钮略小一圈，四周留白
- (CGRect)bandRectInBounds:(CGRect)b {
    CGFloat dx = -7.0, dy = -8.0;   // 负值 = 超出键位（安卓 MT 的按压块是溢出底栏的）
    CGFloat w = MAX(8.0, b.size.width - dx * 2);
    CGFloat h = MAX(8.0, b.size.height - dy * 2);
    return CGRectMake((b.size.width - w) / 2.0, (b.size.height - h) / 2.0, w, h);
}

- (void)syncHost:(CGRect)bounds {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (_style == 1) {
        // 圆形按钮：裁剪区取居中的正方形，否则 40×28 的按钮会被裁成胶囊
        CGFloat d = MIN(bounds.size.width, bounds.size.height);
        _host.frame = CGRectMake((bounds.size.width - d) / 2.0,
                                 (bounds.size.height - d) / 2.0, d, d);
        _host.cornerRadius = d / 2.0;
    } else if (_style == 3) {
        CGRect band = [self bandRectInBounds:bounds];
        _host.frame = band;
        _host.cornerRadius = [self cornerRadiusForBounds:band];
    } else {
        _host.frame = bounds;
        _host.cornerRadius = [self cornerRadiusForBounds:bounds];
    }
    [CATransaction commit];
}

- (void)pressed:(UILongPressGestureRecognizer *)g {
    UIButton *b = self.button;
    if (!b) return;
    CGRect bounds = b.bounds;
    if (bounds.size.width < 1 || bounds.size.height < 1) return;
    [self syncHost:bounds];

    if (g.state == UIGestureRecognizerStateBegan) {
        if (!b.enabled) return;
        [self startAt:[g locationInView:b] bounds:bounds];
    } else if (g.state == UIGestureRecognizerStateEnded ||
               g.state == UIGestureRecognizerStateCancelled ||
               g.state == UIGestureRecognizerStateFailed) {
        [self finish];
    }
}

- (void)startAt:(CGPoint)p bounds:(CGRect)bounds {
    [_wave removeFromSuperlayer];   // 连点不叠圈
    _wave = nil;

    if (_style == 3) {          // 底栏：整块圆角矩形高亮，从 92% 弹到 100%
        CGRect band = CGRectMake(0, 0, _host.bounds.size.width, _host.bounds.size.height);
        if (band.size.width < 1 || band.size.height < 1) return;
        CAShapeLayer *wv = [CAShapeLayer layer];
        wv.name = @"mt.material.ripple";
        wv.frame = band;
        UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:band
                                                       cornerRadius:_host.cornerRadius];
        wv.path = path.CGPath;
        wv.fillColor = ([self isDark:band] ? [UIColor whiteColor] : [UIColor blackColor]).CGColor;
        wv.opacity = 0;
        [_host addSublayer:wv];
        _wave = wv;

        CABasicAnimation *sc = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        sc.fromValue = @(0.92);
        sc.toValue = @(1.0);
        sc.duration = kMTRippleDown;
        sc.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.4 :0.0 :0.2 :1.0];
        CABasicAnimation *fi = [CABasicAnimation animationWithKeyPath:@"opacity"];
        fi.fromValue = @(0.0);
        fi.toValue = @(kMTRippleAlpha);
        fi.duration = kMTRippleFadeIn;
        CAAnimationGroup *grp = [CAAnimationGroup animation];
        grp.animations = @[ sc, fi ];
        grp.duration = kMTRippleDown;
        grp.fillMode = kCAFillModeForwards;
        grp.removedOnCompletion = NO;
        [wv addAnimation:grp forKey:@"mt.ripple.down"];
        wv.opacity = kMTRippleAlpha;
        return;
    }

    // 触点换算到裁剪层坐标（style 1 的宿主是居中正方形，有偏移）
    CGRect host = _host.frame;
    p = CGPointMake(p.x - host.origin.x, p.y - host.origin.y);
    bounds = CGRectMake(0, 0, host.size.width, host.size.height);

    // 终点半径 = 按压点到四个角里最远的那一个（Android RippleDrawable 同款）
    CGFloat dxf = bounds.size.width - p.x, dyf = bounds.size.height - p.y;
    CGFloat r = MAX(MAX(hypot(p.x, p.y), hypot(dxf, p.y)),
                    MAX(hypot(p.x, dyf), hypot(dxf, dyf)));
    if (r < 1) r = 1;

    CAShapeLayer *w = [CAShapeLayer layer];
    w.name = @"mt.material.ripple";
    w.bounds = CGRectMake(0, 0, r * 2, r * 2);
    w.position = p;                 // 圆心就是按压点，缩放从这里长出来
    w.path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, r * 2, r * 2)].CGPath;
    w.fillColor = ([self isDark:bounds] ? [UIColor whiteColor] : [UIColor blackColor]).CGColor;
    w.opacity = 0;
    [_host addSublayer:w];
    _wave = w;

    CGFloat startRadius = MAX(bounds.size.width, bounds.size.height) * kMTRippleStart / 2.0;
    CGFloat scale0 = MIN(1.0, startRadius / r);

    CABasicAnimation *sc = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    sc.fromValue = @(scale0);
    sc.toValue = @(1.0);
    sc.duration = kMTRippleDown;
    sc.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.4 :0.0 :0.2 :1.0];

    CABasicAnimation *fi = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fi.fromValue = @(0.0);
    fi.toValue = @(kMTRippleAlpha);
    fi.duration = kMTRippleFadeIn;
    fi.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];

    CAAnimationGroup *grp = [CAAnimationGroup animation];
    grp.animations = @[ sc, fi ];
    grp.duration = kMTRippleDown;
    grp.fillMode = kCAFillModeForwards;
    grp.removedOnCompletion = NO;
    [w addAnimation:grp forKey:@"mt.ripple.down"];
    w.opacity = kMTRippleAlpha;   // 按住期间停在 12%，不会自己消失
}

- (void)finish {
    CAShapeLayer *w = _wave;
    if (!w) return;
    _wave = nil;

    [w removeAnimationForKey:@"mt.ripple.down"];

    CABasicAnimation *fo = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fo.fromValue = @(w.opacity);
    fo.toValue = @(0.0);
    fo.duration = kMTRippleUp;
    fo.fillMode = kCAFillModeForwards;
    fo.removedOnCompletion = NO;
    [w addAnimation:fo forKey:@"mt.ripple.up"];
    w.opacity = 0;

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((kMTRippleUp + 0.02) * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [w removeFromSuperlayer];
    });
}

- (BOOL)isDark:(CGRect)bounds {
    UIColor *bg = self.button.backgroundColor;
    if (!bg || CGColorGetAlpha(bg.CGColor) < 0.05) return YES;   // 透明底：按当前深色界面处理
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![bg getRed:&r green:&g blue:&b alpha:&a]) return YES;
    return (0.299 * r + 0.587 * g + 0.114 * b) < 0.5;
}

@end

#pragma mark - 对外接口

@implementation MTMaterialRipple

+ (void)enableOnButton:(UIButton *)button style:(NSInteger)style {
    if (!button) return;
    if (objc_getAssociatedObject(button, kMTRippleBinderKey)) return;   // 重复调用不叠加
    MTRippleBinder *binder = [[MTRippleBinder alloc] initWithButton:button style:style];
    objc_setAssociatedObject(button, kMTRippleBinderKey, binder, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@end

#pragma mark - 底栏：以按钮为中心展开的大圆（超出底栏的部分被底栏裁掉）

static const void *kMTBandPressKey = &kMTBandPressKey;

@interface MTBandPress () <UIGestureRecognizerDelegate>
@property (nonatomic, weak) UIButton *button;
@property (nonatomic, strong) UIView *dot;      // 大圆
@end

@implementation MTBandPress

+ (void)attachToButton:(UIButton *)button {
    if (!button) return;
    if (objc_getAssociatedObject(button, kMTBandPressKey)) return;
    MTBandPress *bp = [MTBandPress new];
    bp.button = button;

    UIView *dot = [[UIView alloc] initWithFrame:CGRectZero];
    dot.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    dot.userInteractionEnabled = NO;
    dot.hidden = YES;
    dot.alpha = 0;
    bp.dot = dot;

    UILongPressGestureRecognizer *g = [[UILongPressGestureRecognizer alloc] initWithTarget:bp action:@selector(pressed:)];
    g.minimumPressDuration = 0;
    g.allowableMovement = CGFLOAT_MAX;
    g.cancelsTouchesInView = NO;
    g.delegate = bp;
    [button addGestureRecognizer:g];

    objc_setAssociatedObject(button, kMTBandPressKey, bp, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)o { return YES; }

// 圆心 = 按钮中心，直径 = 键位长边 × 1.2（够大，撑满键位并略微外扩），
// 挂在底栏上、底栏负责裁剪，所以只留底栏内的那部分。
- (void)layoutDot {
    UIButton *b = self.button;
    UIView *bar = b.superview;
    if (!b || !bar) return;
    bar.clipsToBounds = YES;             // 超出底栏的圆弧裁掉（安卓同款）
    bar.layer.masksToBounds = YES;
    if (!self.dot.superview) [bar addSubview:self.dot];
    [bar bringSubviewToFront:self.dot];
    CGRect r = [b convertRect:b.bounds toView:bar];
    CGFloat d = MAX(r.size.width, r.size.height) * 1.20;
    self.dot.frame = CGRectMake(CGRectGetMidX(r) - d / 2.0, CGRectGetMidY(r) - d / 2.0, d, d);
    self.dot.layer.cornerRadius = d / 2.0;
}

- (void)pressed:(UILongPressGestureRecognizer *)g {
    UIButton *b = self.button;
    if (!b || !b.enabled) return;
    if (g.state == UIGestureRecognizerStateBegan) {
        [self layoutDot];
        self.dot.hidden = NO;
        self.dot.transform = CGAffineTransformMakeScale(0.55, 0.55);   // 从中心长出来
        self.dot.alpha = 0;
        [UIView animateWithDuration:0.20 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
            self.dot.alpha = 1.0;
            self.dot.transform = CGAffineTransformIdentity;
        } completion:nil];
    } else if (g.state == UIGestureRecognizerStateEnded ||
               g.state == UIGestureRecognizerStateCancelled ||
               g.state == UIGestureRecognizerStateFailed) {
        [UIView animateWithDuration:0.15 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
            self.dot.alpha = 0;
        } completion:^(BOOL f) {
            if (self.dot.alpha <= 0.001) self.dot.hidden = YES;
        }];
    }
}

@end
