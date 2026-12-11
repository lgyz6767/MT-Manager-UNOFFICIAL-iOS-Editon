#import <UIKit/UIKit.h>

@interface MTFileVectorIcon : NSObject
// 图标模式：NO=内置 SVG path 解析（默认），YES=包内 PNG 图片（mt_action_<name>.png，模板着色）
+ (BOOL)usesPNGIcons;
+ (void)setUsesPNGIcons:(BOOL)png;
// 安卓矢量 pathData 图标渲染：透明底，指定尺寸与颜色（自动居中按比例缩放）
+ (UIImage *)iconNamed:(NSString *)name size:(CGFloat)size color:(UIColor *)color;
// 同上，flippedH=YES 时左右镜像（「下一步」复用「上一步」弯箭头）
+ (UIImage *)iconNamed:(NSString *)name size:(CGFloat)size color:(UIColor *)color flippedH:(BOOL)flipH;
// 品牌图标（微信支付 / 支付宝，自带品牌底色，不做模板着色）
+ (UIImage *)brandIconNamed:(NSString *)name size:(CGFloat)size;
// 同步主文件夹图标：上下双箭头，上=up 色（同步方向），下=low 色（灰）
+ (UIImage *)syncIconUpperColor:(UIColor *)up lowerColor:(UIColor *)low size:(CGFloat)size;
@end
