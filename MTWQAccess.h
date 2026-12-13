//
//  MTWQAccess.h
//  MTFile — WQ 文件同款变体
//
//  worse_query 沙盒技术（Taj C / forcequitOS，https://github.com/forcequitOS/worse_query，
//  GPL-3.0-or-later；参考实现 kolbicz/WQFiles）。
//  原理：container_query 请求 part=3（App Group 的 Library/Caches）的 sandbox token，
//  请求前把 Library/Caches 换成指向目标路径的软链接，拿到的 token 就会覆盖目标目录。
//  仅 iOS 26 / 27 有效，Apple 在 iOS 27.3 beta 2 修补；需要 App Group 权限。
//

#import <Foundation/Foundation.h>

/// 当前环境是否具备 worse_query 条件（iOS 版本 + App Group 权限 + libcontainer）
BOOL MTWQAvailable(void);
/// 请求并维持某个路径的访问授权；已授权过直接返回 YES
BOOL MTWQGrant(NSString *path);
/// 供设置页显示的一行状态
NSString *MTWQStatusText(void);
/// 一次性拿齐常用根目录的访问权（应用容器 / 数据容器 / App Group / 系统应用）
/// 扫描类功能（已安装应用、「我的 iPhone」共享目录）在 readdir 前必须先调它
void MTWQGrantRoots(void);
