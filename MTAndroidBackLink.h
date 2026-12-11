#import <UIKit/UIKit.h>

// 与 AndroidBack（com.local.androidback）插件联动：
//  - 读它的偏好域，手势外观与插件保持一致
//  - 左缘拖动 → 触发 MT 的「返回上级目录」（文件浏览不是 UINavigationController，插件原生手势无法驱动）
//  - 可选把插件本体 dylib 直接 dlopen 进本进程（实验项）
@interface MTBackLink : NSObject
+ (instancetype)shared;
@property (nonatomic, readonly) BOOL enabled;

- (NSString *)loadBundledPlugin;   // 注入随包内置的 AndroidBack.dylib（返回 nil 表示成功）
- (BOOL)pluginInstalled;
- (NSString *)pluginVersion;
- (void)refresh;      // 重读插件偏好
- (void)reloadHUD;    // 仅重绘指示器外观

// 在宿主视图上挂左缘手势；canGoBack/action 由宿主提供
- (void)attachToView:(UIView *)view canGoBack:(BOOL (^)(void))canGoBack action:(void (^)(void))action;

// 把插件 dylib 加载进本进程（先加载 substrate）；返回错误描述，nil 表示成功
- (NSString *)loadPluginBinary;
@end

@protocol MTBackable <NSObject>
- (BOOL)mtCanBack;
- (void)mtBack;
@end

@interface MTBackIndicatorVC : UIViewController
@end
