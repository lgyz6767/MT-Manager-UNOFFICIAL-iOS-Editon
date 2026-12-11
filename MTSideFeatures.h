#import <UIKit/UIKit.h>
void MTActivityLog(NSString *action, NSString *path);
@interface MTInstalledAppsVC : UIViewController @end
@interface MTTextEditorVC : UIViewController
- (instancetype)initWithPath:(NSString *)path;
- (instancetype)initWithDirectory:(NSString *)dir;
@end
@interface MTRemoteVC : UIViewController
- (instancetype)initWithTitle:(NSString *)title body:(NSArray<NSString *> *)lines;
@end
@interface MTActivityVC : UIViewController @end
@interface MTMoreToolsVC : UIViewController @end
@interface MTExtensionPanelVC : UIViewController @end   // 扩展面板：hook 进侧栏的扩展 UI（-44）
@interface MTAIertLinkVC : UIViewController @end   // 插件联动：Alerts 系统级弹窗桥设置（-60）
