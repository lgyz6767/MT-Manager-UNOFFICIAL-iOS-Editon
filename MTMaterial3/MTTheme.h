#import <UIKit/UIKit.h>

// 全局插件版：不依赖 MTFile 的主题类，直接用系统语义色，深浅色自动跟随
@interface MTTheme : NSObject
+ (UIColor *)panel;
+ (UIColor *)cell;
+ (UIColor *)text;
+ (UIColor *)textDim;
+ (UIColor *)accent;
+ (UIColor *)danger;
@end
