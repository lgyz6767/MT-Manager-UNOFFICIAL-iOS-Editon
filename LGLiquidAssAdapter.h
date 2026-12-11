#import <UIKit/UIKit.h>

// LiquidAss（dylv）液态玻璃 API 适配层：
// 优先 dlopen liquidass.dylib + dlsym 官方 C API；
// 失败则回退 NSClassFromString(@"LGLiveBackdropView") 手动创建（ObjC 类注册不依赖符号导出）。
@interface LGLiquidAssAdapter : NSObject
+ (BOOL)available;
+ (void)injectGlassIntoMaterial:(UIView *)material
                        outset:(UIEdgeInsets)outset
                  cornerRadius:(CGFloat)radius
                         group:(NSString *)group
                        filter:(NSString *)filter;
+ (void)resyncGlassForMaterial:(UIView *)material;
+ (void)removeGlassFromMaterial:(UIView *)material;
@end
