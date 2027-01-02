#import "MTEnv.h"
#import "MTJBPath.h"
#import "MTShell.h"
#import "MTWQAccess.h"
#import "MTHotd0g.h"
#import <unistd.h>
#import <UIKit/UIKit.h>

// SecTask：读本进程的 entitlements（判断 no-sandbox 是否真的生效）
typedef struct __SecTask *SecTaskRef;
extern SecTaskRef SecTaskCreateFromSelf(CFAllocatorRef allocator);
extern CFTypeRef SecTaskCopyValueForEntitlement(SecTaskRef task, CFStringRef entitlement, CFErrorRef *error);

// 去掉 /private 前缀：拿到 no-sandbox 之后 dyld/NSBundle 报的是真实路径
// （/private/var/containers/Bundle/Application/...），直接 hasPrefix("/var/...") 会判错。
static NSString *MTCanonicalBundlePath(void) {
    NSString *bp = [NSBundle mainBundle].bundlePath ?: @"";
    if ([bp hasPrefix:@"/private/"]) bp = [bp substringFromIndex:@"/private".length];
    return bp;
}

// 进程里 no-sandbox entitlement 是否真的生效（TrollStore 用 CoreTrust 签名时保留这份 entitlement）
static BOOL MTHasNoSandboxEntitlement(void) {
    SecTaskRef task = SecTaskCreateFromSelf(kCFAllocatorDefault);
    if (!task) return NO;
    CFTypeRef v = SecTaskCopyValueForEntitlement(task, CFSTR("com.apple.private.security.no-sandbox"), NULL);
    BOOL on = NO;
    if (v) {
        on = (CFGetTypeID(v) == CFBooleanGetTypeID()) && CFBooleanGetValue((CFBooleanRef)v);
        CFRelease(v);
    }
    CFRelease(task);
    return on;
}

static BOOL MTLooksLikeTrollStore(void) {
    NSString *bp = MTCanonicalBundlePath();
    // 只认「装在系统应用目录」的：deb 装的在 /var/jb/Applications 或 /Applications，不算 TrollStore
    if (![bp hasPrefix:@"/var/containers/Bundle/Application/"]) return NO;
    NSFileManager *fm = NSFileManager.defaultManager;
    // 1) entitlements 真生效（TrollStore / 有平台权限的重签工具）
    if (MTHasNoSandboxEntitlement() &&
        [[fm contentsOfDirectoryAtPath:@"/var/mobile/Library/Preferences" error:NULL] count] > 0) return YES;
    // 2) TrollStore 的持久化助手
    if ([fm fileExistsAtPath:@"/var/mobile/Library/Preferences/com.opa334.trollstorepersistencehelper.plist"]) return YES;
    // 3) 沙盒真的没了：能读到别家容器（侧载的普通 App 一定读不到）
    if ([[fm contentsOfDirectoryAtPath:@"/var/mobile/Containers/Data/Application" error:NULL] count] > 0) return YES;
    return NO;
}

static BOOL MTDetectRootless(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *root = MTJBRoot();
    if ([root rangeOfString:@".jbroot-"].length > 0) return NO;   // roothide 走另一条
    return [fm fileExistsAtPath:@"/var/jb"];
}

static BOOL MTDetectRoothide(void) {
    return [MTJBRoot() rangeOfString:@".jbroot-"].length > 0;
}

static BOOL MTDetectRootful(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    return [fm isExecutableFileAtPath:@"/usr/bin/dpkg"] ||
           [fm isExecutableFileAtPath:@"/usr/bin/sbreload"] ||
           [fm isExecutableFileAtPath:@"/usr/libexec/cydia"];
}

// 轻量探测（只查文件系统，不触发 XPC）：列表渲染 / 能力判断走这条
static NSArray<NSNumber *> *MTEnvShallowExploits(void) {
    NSMutableArray<NSNumber *> *list = [NSMutableArray array];
    if (MTDetectRoothide()) [list addObject:@(MTExploitRoothide)];
    if (MTDetectRootless())  [list addObject:@(MTExploitRootless)];
    if (MTDetectRootful())   [list addObject:@(MTExploitRootful)];
    if (MTLooksLikeTrollStore()) [list addObject:@(MTExploitTrollStore)];
    [list addObject:@(MTExploitSandbox)];
    return list;
}

NSArray<NSNumber *> *MTEnvAvailableExploits(void) {
    return MTEnvShallowExploits();
}

// 深度探测：会真的连一次 hotd0g 的 siriactionsd（结果进程内缓存），只在关于面板打开时用
NSArray<NSNumber *> *MTEnvAvailableExploitsDeep(void) {
    static NSArray<NSNumber *> *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray<NSNumber *> *list = [MTEnvShallowExploits() mutableCopy];
        if (MTHotdAvailable()) [list insertObject:@(MTExploitHotd0g) atIndex:list.count - 1];
        if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26 && MTWQAvailable()) {
            if (![list containsObject:@(MTExploitHotd0g)]) [list insertObject:@(MTExploitWQ) atIndex:list.count - 1];
        }
        cached = list;
    });
    return cached;
}

NSString *MTEnvExploitName(MTExploitMode mode) {
    switch (mode) {
        case MTExploitRootless:   return @"Dopamine / rootless";
        case MTExploitRoothide:   return @"roothide bootstrap";
        case MTExploitRootful:    return @"rootful（有根越狱）";
        case MTExploitTrollStore: return @"TrollStore";
        case MTExploitHotd0g:     return @"hotd0g";
        case MTExploitWQ:         return @"WQ（worse_query）";
        default:                  return @"沙盒（无漏洞）";
    }
}

MTEnvKind MTEnvKindForExploit(MTExploitMode mode) {
    switch (mode) {
        case MTExploitRootless:   return MTEnvRootless;
        case MTExploitRoothide:   return MTEnvRoothide;
        case MTExploitRootful:    return MTEnvRootful;
        case MTExploitTrollStore: return MTEnvTrollStore;
        default:                  return MTEnvSandbox;   // hotd0g / WQ / 沙盒：能读写但不算越狱根
    }
}

MTExploitMode MTEnvActiveExploit(void) {
    NSArray<NSNumber *> *avail = MTEnvAvailableExploits();
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud objectForKey:@"mt_exploit_mode"]) {
        NSInteger saved = [ud integerForKey:@"mt_exploit_mode"];
        for (NSNumber *n in avail) {
            if (n.integerValue == saved) return (MTExploitMode)saved;
        }
        // hotd0g / worse_query 只能靠深度探测确认，这里直接信任用户的选择，避免每帧触发 XPC
        if (saved == MTExploitHotd0g || saved == MTExploitWQ) return (MTExploitMode)saved;
    }
    return (MTExploitMode)avail.firstObject.integerValue;
}

void MTEnvSetActiveExploit(MTExploitMode mode) {
    [[NSUserDefaults standardUserDefaults] setInteger:(NSInteger)mode forKey:@"mt_exploit_mode"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

MTEnvKind MTEnvCurrent(void) {
    return MTEnvKindForExploit(MTEnvActiveExploit());
}

BOOL MTEnvIsTrollStore(void) { return MTEnvCurrent() == MTEnvTrollStore; }

BOOL MTEnvHasJB(void) {
    MTEnvKind k = MTEnvCurrent();
    return k == MTEnvRootless || k == MTEnvRoothide || k == MTEnvRootful;
}

BOOL MTEnvHasRoot(void) {
    if (geteuid() == 0) return YES;
    return MTRootHelperAvailable();
}

NSString *MTEnvTitle(void) {
    switch (MTEnvCurrent()) {
        case MTEnvTrollStore: return @"TROLLSTORE";
        case MTEnvRootless:   return @"ROOTLESS";
        case MTEnvRoothide:   return @"ROOTHIDE";
        case MTEnvRootful:    return @"ROOTFUL";
        default:              return @"SANDBOX";
    }
}

BOOL MTEnvIsTrollStoreInstalled(void) { return MTLooksLikeTrollStore(); }

NSString *MTEnvSummaryLine(void) {
    NSMutableArray *parts = [NSMutableArray array];
    // iOS 17/18 上有些能力（TCC、图标服务、兼容内核）表现不同，环境行里直接带上系统版本，方便反馈时定位
    NSString *os = [UIDevice currentDevice].systemVersion ?: @"?";
    [parts addObject:[NSString stringWithFormat:@"iOS %@", os]];
    MTExploitMode mode = MTEnvActiveExploit();
    [parts addObject:[NSString stringWithFormat:@"通过 %@", MTEnvExploitName(mode)]];
    if (MTEnvHasRoot()) [parts addObject:@"root"];
    if (MTLooksLikeTrollStore() && mode != MTExploitTrollStore) [parts addObject:@"也有 TrollStore"];
    if (MTWQAvailable() && mode != MTExploitWQ) [parts addObject:@"WQ 可用"];
    return [parts componentsJoinedByString:@" · "];
}
