#import "MTMaterialRipple.h"
#import <objc/runtime.h>

static const void *kMTRippleStyle = &kMTRippleStyle;

@implementation MTMaterialRipple

+ (instancetype)shared {
    static MTMaterialRipple *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [MTMaterialRipple new]; });
    return s;
}

+ (void)enableOnButton:(UIButton *)button style:(NSInteger)style {
    if (!button) return;
    objc_setAssociatedObject(button, kMTRippleStyle, @(style), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [button addTarget:[self shared] action:@selector(touchDown:) forControlEvents:UIControlEventTouchDown];
    [button addTarget:[self shared] action:@selector(touchUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
}

- (void)touchDown:(UIButton *)b {
    CGRect r = b.bounds;
    if (r.size.width <= 1 || r.size.height <= 1) return;
    NSInteger style = [objc_getAssociatedObject(b, kMTRippleStyle) integerValue];
    b.clipsToBounds = YES;
    b.layer.masksToBounds = YES;
    if (style == 1) b.layer.cornerRadius = MIN(r.size.width, r.size.height) / 2.0;
    else if (style == 2) b.layer.cornerRadius = 0;
    else b.layer.cornerRadius = 10.0;
    for (CALayer *l in b.layer.sublayers) {
        if ([l.name isEqualToString:@"mt.material.ripple"]) [l removeFromSuperlayer];
    }
    CAShapeLayer *wave = [CAShapeLayer layer];
    wave.name = @"mt.material.ripple";
    CGFloat rad = hypot(r.size.width, r.size.height) / 2.0;
    CGPoint c = CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r));
    wave.path = [UIBezierPath bezierPathWithArcCenter:c radius:rad startAngle:0 endAngle:M_PI * 2 clockwise:YES].CGPath;
    wave.fillColor = [UIColor colorWithWhite:1.0 alpha:0.30].CGColor;
    wave.frame = r;
    wave.opacity = 0;
    [b.layer addSublayer:wave];
    CABasicAnimation *sc = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    sc.fromValue = @(0.2); sc.toValue = @(1.0); sc.duration = 0.42;
    sc.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    CABasicAnimation *op = [CABasicAnimation animationWithKeyPath:@"opacity"];
    op.fromValue = @(0.92); op.toValue = @(0.0); op.duration = 0.42;
    [wave addAnimation:sc forKey:@"mt.scale"];
    [wave addAnimation:op forKey:@"mt.opacity"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.46 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [wave removeFromSuperlayer];
    });
}

- (void)touchUp:(UIButton *)b {
    // 波纹自然播完；快速点按也保证不残留
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.46 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        for (CALayer *l in b.layer.sublayers) {
            if ([l.name isEqualToString:@"mt.material.ripple"]) [l removeFromSuperlayer];
        }
    });
}

@end
