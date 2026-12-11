#import <UIKit/UIKit.h>

@interface MTFileViewController : UIViewController
- (BOOL)canSwipeBack;       // 供内置返回手势判断：模态/面板/目录能否退回
- (void)performSwipeBack;   // 执行返回（模态 → 面板 → 侧栏 → 上级目录）
- (void)checkUpdateOnLaunch;   // 启动后静默检查一次 version.json
- (void)showIPAInfo:(NSString *)ipaPath;   // 打开方式里的「IPA 功能」磁贴复用这个面板   // 启动后静默检查一次 version.json
@end
