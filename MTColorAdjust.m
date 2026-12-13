#import "MTColorAdjust.h"
#import <math.h>

// brightness: -1 … 1（0 为不改变）
// saturation: 0 … 2（1 为不改变，0 为全灰）
UIImage *MTAdjustImage(UIImage *img, CGFloat brightness, CGFloat saturation) {
    if (!img || !img.CGImage) return img;
    BOOL noB = fabs(brightness) < 0.001;
    BOOL noS = fabs(saturation - 1.0) < 0.001;
    if (noB && noS) return img;

    CGSize sz = img.size;
    if (sz.width < 1 || sz.height < 1) return img;
    CGFloat scale = img.scale > 0 ? img.scale : 1.0;

    UIGraphicsBeginImageContextWithOptions(sz, NO, scale);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return img;
    [img drawInRect:CGRectMake(0, 0, sz.width, sz.height)];

    CGRect full = CGRectMake(0, 0, sz.width, sz.height);

    // 降饱和：Saturation 混合模式叠一层中性灰，alpha = 1 - saturation
    if (!noS && saturation < 1.0) {
        CGContextSetBlendMode(ctx, kCGBlendModeSaturation);
        CGFloat a = 1.0 - MAX(0.0, MIN(1.0, saturation));
        CGContextSetRGBFillColor(ctx, 0.5, 0.5, 0.5, a);
        CGContextFillRect(ctx, full);
    }

    // 提亮：白色 plusLighter；压暗：灰色 multiply
    if (brightness > 0.001) {
        CGContextSetBlendMode(ctx, kCGBlendModePlusLighter);
        CGContextSetRGBFillColor(ctx, 1, 1, 1, MIN(brightness, 1.0));
        CGContextFillRect(ctx, full);
    } else if (brightness < -0.001) {
        CGContextSetBlendMode(ctx, kCGBlendModeMultiply);
        CGFloat v = MAX(0.0, 1.0 + brightness);
        CGContextSetRGBFillColor(ctx, v, v, v, 1.0);
        CGContextFillRect(ctx, full);
    }

    CGContextSetBlendMode(ctx, kCGBlendModeNormal);
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out ?: img;
}