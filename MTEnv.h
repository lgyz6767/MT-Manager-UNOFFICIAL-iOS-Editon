//
//  MTEnv.h — 运行环境探测（万用版用）
//  一个 ipa 跑遍：worse_query / TrollStore / 纯沙盒 / 越狱 rootless / roothide / rootful
//  1.2.2-1：把「环境」升级成「当前利用方式」——同机多套漏洞时可点架构切换实际走哪一套
//

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, MTEnvKind) {
    MTEnvSandbox = 0,   // 纯沙盒（侧载、无额外权限）
    MTEnvTrollStore,    // TrollStore 安装（有平台权限，但无 root）
    MTEnvRootless,      // Dopamine / 普通 rootless 越狱（/var/jb）
    MTEnvRoothide,      // roothide 越狱（.jbroot- 前缀）
    MTEnvRootful        // palera1n rootful（/usr/bin 直接装）
};

/// 具体「利用方式」：设备上可能同时存在多套，当前生效的那套决定 MT 怎么拿权限
typedef NS_ENUM(NSInteger, MTExploitMode) {
    MTExploitSandbox = 0,   // 无漏洞，纯沙盒
    MTExploitRootless,      // Dopamine / 无根越狱（/var/jb）
    MTExploitRoothide,      // roothide（.jbroot-）
    MTExploitRootful,       // 有根越狱（/usr/bin 里的 dpkg / sbreload / cydia）
    MTExploitTrollStore,    // TrollStore（CoreTrust，有平台权限）
    MTExploitHotd0g,        // hotd0g（siriactionsd / PhotosFileProvider）
    MTExploitWQ             // worse_query（iOS 26/27 + App Group）
};

/// 当前环境（随「当前利用方式」变化，切换后立即生效）
MTEnvKind MTEnvCurrent(void);

/// 大写标签：SANDBOX / TROLLSTORE / ROOTLESS / ROOTHIDE / ROOTFUL
NSString *MTEnvTitle(void);

/// 是否已拿到 root（euid 0 或 setuid 助手可用）
BOOL MTEnvHasRoot(void);

/// 是否有越狱根目录（rootless/roothide/rootful 任一）
BOOL MTEnvHasJB(void);

/// 是否 TrollStore 安装（编译/签名方式，与越狱判定独立）
BOOL MTEnvIsTrollStore(void);
/// app 是否落在 TrollStore 容器里（越狱设备上也可能为 YES）
BOOL MTEnvIsTrollStoreInstalled(void);

/// 设备上实测可用的利用方式（轻量：只查文件系统，按优先级排序，至少含 MTExploitSandbox）
NSArray<NSNumber *> *MTEnvAvailableExploits(void);
/// 同上但会真的探测 hotd0g / worse_query（首次有 XPC 开销，进程内缓存），关于面板切换列表用
NSArray<NSNumber *> *MTEnvAvailableExploitsDeep(void);
/// 当前生效的利用方式（用户选择过且仍可用则用它，否则用检测到的最优一个）
MTExploitMode MTEnvActiveExploit(void);
/// 切换当前利用方式（写入 NSUserDefaults 键 mt_exploit_mode，并让环境缓存失效）
void MTEnvSetActiveExploit(MTExploitMode mode);
/// 利用方式显示名，如「Dopamine（rootless）」「roothide bootstrap」
NSString *MTEnvExploitName(MTExploitMode mode);
/// 利用方式对应到的环境种类
MTEnvKind MTEnvKindForExploit(MTExploitMode mode);

/// 关于页副标题用的一行：环境 + 能力
NSString *MTEnvSummaryLine(void);
