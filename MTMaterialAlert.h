#import <UIKit/UIKit.h>

// App 内安卓 Material 风格方形弹窗（设置「安卓 alerts」开启后替代系统 UIAlertController）
@interface MTMaterialAlert : UIViewController

// 输入框弹窗（安卓风格）：用于重命名/新建等
+ (void)inputInViewController:(UIViewController *)vc
                         title:(NSString *)title
                       initial:(NSString *)initial
                   placeholder:(NSString *)placeholder
                      handler:(void (^)(NSString *text))handler;

// 搜索弹窗：输入框 + 「搜索子目录」开关
+ (void)searchInViewController:(UIViewController *)vc
                         title:(NSString *)title
                        toggle:(NSString *)toggleTitle
                    toggleOn:(BOOL)toggleOn
                       handler:(void (^)(NSString *text, BOOL recursive))handler;

// 单按钮提示
+ (void)showInViewController:(UIViewController *)vc
                       title:(NSString *)title
                     message:(NSString *)message;

// 双按钮确认
+ (void)confirmInViewController:(UIViewController *)vc
                           title:(NSString *)title
                         message:(NSString *)message
                    confirmTitle:(NSString *)confirmTitle
                     cancelTitle:(NSString *)cancelTitle
                         handler:(void (^)(BOOL confirmed))handler;

@end
