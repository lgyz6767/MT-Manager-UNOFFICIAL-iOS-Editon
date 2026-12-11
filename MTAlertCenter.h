// MTAlertCenter — MT 管理器弹窗中心（系统级弹窗桥接）
#import <UIKit/UIKit.h>

@interface MTAlertCenter : NSObject
/// MTAlertBridge.dylib 是否已安装
+ (BOOL)bridgeAvailable;
/// 联动开关是否开启（桥未装返回 NO）
+ (BOOL)linked;
/// 信息弹窗：联动开启时发到 SpringBoard 显示
+ (void)showWithTitle:(NSString *)title message:(NSString *)message;
/// 确认弹窗：按钮结果通过 Darwin 通知回传 handler
+ (void)confirmWithTitle:(NSString *)title message:(NSString *)message
             confirmTitle:(NSString *)confirmTitle cancelTitle:(NSString *)cancelTitle
                  handler:(void (^)(BOOL confirmed))handler;
@end
