#import <UIKit/UIKit.h>

// 图标编辑器：裁剪 / 任意角度旋转 / 亮度 / 饱和度 / 撤销 / 一次导出全套图标尺寸。
// 面向“做 App 图标”的场景，内置实现（CoreGraphics + CoreImage），不引第三方库。
@interface MTIconEditorController : UIViewController
- (instancetype)initWithPath:(NSString *)path;
@end
