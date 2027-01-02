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

/// container 父目录（Data/Application、Shared/AppGroup 等）在 iOS 26/27 的 worse_query 下
/// 拿不到授权、列不出内容；这里用 LaunchServices 给出这些父目录里的具体容器路径（其余目录返回 nil）
NSArray<NSString *> *MTWQContainerChildren(NSString *dir);

/// 当前环境是否具备 worse_query 条件（iOS 版本 + App Group 权限 + libcontainer）
BOOL MTWQAvailable(void);
/// 请求并维持某个路径的访问授权；已授权过直接返回 YES
BOOL MTWQGrant(NSString *path);
/// 供设置页显示的一行状态
NSString *MTWQStatusText(void);
/// 一次性拿齐常用根目录的访问权（应用容器 / 数据容器 / App Group / 系统应用）
/// 扫描类功能（已安装应用、「我的 iPhone」共享目录）在 readdir 前必须先调它
void MTWQGrantRoots(void);

/// 手动切换访问路线（0 自动 / 1 geod 优先 / 2 hotd0g 优先 / 3 仅 worse_query）；
/// 切换时释放旧路线的全部授权
void MTWQSetRoute(NSInteger route);
