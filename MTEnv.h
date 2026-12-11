//
//  MTEnv.h — 运行环境探测（万用版用）
//  一个 ipa 跑遍：worse_query / TrollStore / 纯沙盒 / 越狱 rootless / roothide / rootful
//

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, MTEnvKind) {
    MTEnvSandbox = 0,   // 纯沙盒（侧载、无额外权限）
    MTEnvTrollStore,    // TrollStore 安装（有平台权限，但无 root）
    MTEnvRootless,      // Dopamine / 普通 rootless 越狱（/var/jb）
    MTEnvRoothide,      // roothide 越狱（.jbroot- 前缀）
    MTEnvRootful        // palera1n rootful（/usr/bin 直接装）
};

/// 当前环境（每次调用都从文件系统实测，已缓存）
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

/// 关于页副标题用的一行：环境 + 能力
NSString *MTEnvSummaryLine(void);
