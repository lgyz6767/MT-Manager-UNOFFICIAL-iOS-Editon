#import "MTEnv.h"
#import "MTJBPath.h"
#import "MTShell.h"
#import "MTWQAccess.h"
#import <unistd.h>
#import <UIKit/UIKit.h>

static BOOL MTLooksLikeTrollStore(void) {
    NSString *bp = [NSBundle mainBundle].bundlePath;
    if (![bp hasPrefix:@"/var/containers/Bundle/Application/"]) return NO;
    NSFileManager *fm = NSFileManager.defaultManager;
    // TrollStore 的持久化助手；或 entitlements 真生效（能列系统 Preferences）
    if ([fm fileExistsAtPath:@"/var/mobile/Library/Preferences/com.opa334.trollstorepersistencehelper.plist"]) return YES;
    if ([[fm contentsOfDirectoryAtPath:@"/var/mobile/Library/Preferences" error:NULL] count] > 0) return YES;
    return NO;
}

MTEnvKind MTEnvCurrent(void) {
    static MTEnvKind kind = (MTEnvKind)-1;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *root = MTJBRoot();
        NSFileManager *fm = NSFileManager.defaultManager;
        if ([root rangeOfString:@".jbroot-"].length > 0) {
            kind = MTEnvRoothide;
        } else if ([fm fileExistsAtPath:@"/var/jb"]) {
            kind = MTEnvRootless;
        } else if ([fm isExecutableFileAtPath:@"/usr/bin/dpkg"] ||
                   [fm isExecutableFileAtPath:@"/usr/bin/sbreload"] ||
                   [fm isExecutableFileAtPath:@"/usr/libexec/cydia"]) {
            kind = MTEnvRootful;
        } else if (MTLooksLikeTrollStore()) {
            kind = MTEnvTrollStore;
        } else if ([[NSBundle mainBundle].bundlePath hasPrefix:@"/var/containers/Bundle/Application/"]) {
            kind = MTEnvSandbox;
        } else {
            kind = MTEnvSandbox;
        }
    });
    return kind;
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
    [parts addObject:MTEnvTitle()];
    if (MTEnvHasRoot()) [parts addObject:@"root"];
    if (MTLooksLikeTrollStore() && MTEnvCurrent() != MTEnvTrollStore) [parts addObject:@"TrollStore 签名"];
    if (MTWQAvailable()) [parts addObject:@"WQ"];
    return [parts componentsJoinedByString:@" · "];
}
