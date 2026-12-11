#import "MTIconScale.h"

CGFloat MTToolbarIconScale(void) {
    NSNumber *v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_icon_scale2"];
    CGFloat s = v ? [v floatValue] : 1.0;
    return MAX(0.6, MIN(1.6, s));
}

void MTApplyToolbarIconScale(UIButton *button) {
    if (!button) return;
    UIImageView *iv = button.imageView;
    if (!iv || !iv.image) return;
    CGFloat s = MTToolbarIconScale();
    // 先记下中心：layer.anchorPoint 一改，position 语义就变了，不修正会跳到左上
    CGPoint c = iv.center;
    iv.layer.anchorPoint = CGPointMake(0.5, 0.5);
    iv.center = c;
    iv.transform = (fabs(s - 1.0) < 0.001) ? CGAffineTransformIdentity : CGAffineTransformMakeScale(s, s);
}
