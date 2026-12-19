#import "MTExtSafety.h"
#import <UIKit/UIKit.h>
#include <objc/runtime.h>

// ============================================================
//  守卫文件：/var/mobile/Documents/MTFile/ext_safety.plist
//  沙盒环境写不了 /var/mobile，退回容器 Documents。
//  每次都整文件原子写（只有加载扩展/打开扩展页时才写，频率很低）。
// ============================================================

static NSMutableDictionary *gGuard = nil;
static NSString *gGuardPath = nil;

static NSString *MTSafetyPath(void) {
    if (gGuardPath) return gGuardPath;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray *dirs = @[@"/var/mobile/Documents/MTFile",
                     [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/MTFile"]];
    for (NSString *d in dirs) {
        NSError *e = nil;
        if ([fm createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:&e]) {
            gGuardPath = [d stringByAppendingPathComponent:@"ext_safety.plist"];
            return gGuardPath;
        }
    }
    gGuardPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ext_safety.plist"];
    return gGuardPath;
}

static void MTSafetyLoad(void) {
    if (gGuard) return;
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:MTSafetyPath()];
    gGuard = [d isKindOfClass:[NSDictionary class]] ? [d mutableCopy] : [NSMutableDictionary dictionary];
    for (NSString *k in @[@"pendingExt", @"activeExt"]) {
        if (![gGuard[k] isKindOfClass:[NSString class]]) gGuard[k] = @"";
    }
    if (![gGuard[@"disabled"] isKindOfClass:[NSArray class]]) gGuard[@"disabled"] = @[];
    if (!gGuard[@"reports"]) gGuard[@"reports"] = @[];
    if (![gGuard[@"strikes"] isKindOfClass:[NSDictionary class]]) gGuard[@"strikes"] = @{};
    if (![gGuard[@"classOwners"] isKindOfClass:[NSDictionary class]]) gGuard[@"classOwners"] = @{};
    if (![gGuard[@"trusted"] isKindOfClass:[NSDictionary class]]) gGuard[@"trusted"] = @{};
    if (!gGuard[@"crashCount"]) gGuard[@"crashCount"] = @0;
    if (!gGuard[@"safeMode"]) gGuard[@"safeMode"] = @NO;
}

static void MTSafetySave(void) {
    MTSafetyLoad();
    [gGuard writeToFile:MTSafetyPath() atomically:YES];
}

static NSMutableArray *MTSafetyList(NSString *key) {
    MTSafetyLoad();
    NSArray *a = gGuard[key];
    if (![a isKindOfClass:[NSArray class]]) a = @[];
    gGuard[key] = [a mutableCopy];
    return gGuard[key];
}

static NSMutableDictionary *MTSafetyDict(NSString *key) {
    MTSafetyLoad();
    NSDictionary *d = gGuard[key];
    if (![d isKindOfClass:[NSDictionary class]]) d = @{};
    gGuard[key] = [d mutableCopy];
    return gGuard[key];
}

// 24 小时内连续两次扩展崩溃才升级安全模式；超过 24 小时视为旧账清零
static void MTSafetyDecay(void) {
    NSNumber *ts = gGuard[@"lastCrash"];
    if (ts && [[NSDate date] timeIntervalSince1970] - ts.doubleValue > 24 * 3600) {
        gGuard[@"crashCount"] = @0;
        gGuard[@"strikes"] = [NSMutableDictionary dictionary];
    }
}

void MTExtSafetyBeginLaunch(void) {
    MTSafetyLoad();
    MTSafetyDecay();
    NSString *pending = gGuard[@"pendingExt"] ?: @"";
    NSString *active = gGuard[@"activeExt"] ?: @"";
    NSString *culprit = pending.length ? pending : active;
    if (culprit.length) {
        NSMutableArray *reports = MTSafetyList(@"reports");
        NSMutableArray *disabled = MTSafetyList(@"disabled");
        NSMutableDictionary *strikes = MTSafetyDict(@"strikes");
        NSInteger crashes = [gGuard[@"crashCount"] integerValue] + 1;
        gGuard[@"crashCount"] = @(crashes);
        gGuard[@"lastCrash"] = @([[NSDate date] timeIntervalSince1970]);
        strikes[culprit] = @([strikes[culprit] integerValue] + 1);
        if (![disabled containsObject:culprit]) [disabled addObject:culprit];
        NSString *kind = pending.length ? @"load" : @"page";
        [reports addObject:@{@"ext": culprit, @"kind": kind, @"count": @(crashes)}];
        NSLog(@"[MTExtSafety] 上次启动在扩展 %@ 的%@阶段崩溃，已禁用", culprit, pending.length ? @"加载" : @"页面");
        if (crashes >= 2) {
            gGuard[@"safeMode"] = @YES;
            NSLog(@"[MTExtSafety] 连续 %ld 次扩展崩溃，进入安全模式：禁用所有扩展", (long)crashes);
        }
    }
    gGuard[@"pendingExt"] = @"";
    gGuard[@"activeExt"] = @"";
    gGuard[@"launchedAt"] = @([[NSDate date] timeIntervalSince1970]);
    MTSafetySave();
}

NSArray<NSDictionary *> *MTExtSafetyPendingReports(void) {
    MTSafetyLoad();
    NSArray *r = gGuard[@"reports"];
    return [r isKindOfClass:[NSArray class]] ? r : @[];
}

void MTExtSafetyAcknowledgeReports(void) {
    MTSafetyLoad();
    gGuard[@"reports"] = @[];
    MTSafetySave();
}

BOOL MTExtSafetySafeMode(void) {
    MTSafetyLoad();
    return [gGuard[@"safeMode"] boolValue];
}

void MTExtSafetyExitSafeMode(void) {
    MTSafetyLoad();
    gGuard[@"safeMode"] = @NO;
    gGuard[@"disabled"] = @[];
    gGuard[@"strikes"] = [NSMutableDictionary dictionary];
    gGuard[@"crashCount"] = @0;
    MTSafetySave();
}

BOOL MTExtSafetyIsDisabled(NSString *eid) {
    if (!eid.length) return NO;
    MTSafetyLoad();
    if ([gGuard[@"safeMode"] boolValue]) return YES;
    return [MTSafetyList(@"disabled") containsObject:eid];
}

NSInteger MTExtSafetyStrikes(NSString *eid) {
    MTSafetyLoad();
    return [MTSafetyDict(@"strikes")[eid] integerValue];
}

void MTExtSafetySetDisabled(NSString *eid, BOOL disabled) {
    if (!eid.length) return;
    MTSafetyLoad();
    NSMutableArray *list = MTSafetyList(@"disabled");
    if (disabled) { if (![list containsObject:eid]) [list addObject:eid]; }
    else {
        [list removeObject:eid];
        NSMutableDictionary *st = MTSafetyDict(@"strikes");
        [st removeObjectForKey:eid];
        if (!list.count) gGuard[@"safeMode"] = @NO;   // 手动逐个恢复即可退出安全模式
    }
    MTSafetySave();
}

void MTExtSafetyMarkLoading(NSString *eid) {
    MTSafetyLoad();
    gGuard[@"pendingExt"] = eid ?: @"";
    MTSafetySave();
}

void MTExtSafetyClearLoading(void) {
    MTSafetyLoad();
    if (![gGuard[@"pendingExt"] length]) return;
    gGuard[@"pendingExt"] = @"";
    MTSafetySave();
}

void MTExtSafetyMarkActive(NSString *eid) {
    MTSafetyLoad();
    gGuard[@"activeExt"] = eid ?: @"";
    MTSafetySave();
}

void MTExtSafetyClearActive(void) {
    MTSafetyLoad();
    if (![gGuard[@"activeExt"] length]) return;
    gGuard[@"activeExt"] = @"";
    MTSafetySave();
}

void MTExtSafetyWatchActiveController(id vc, NSString *eid) {
    if (!vc || !eid.length) return;
    MTExtSafetyMarkActive(eid);
    __weak id wvc = vc;
    __block void (^poll)(void);
    poll = ^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIViewController *v = (UIViewController *)wvc;
            if (!v) { MTExtSafetyClearActive(); return; }
            BOOL visible = (v.view.window != nil) || (v.presentingViewController != nil) || (v.presentedViewController != nil);
            if (!visible) { MTExtSafetyClearActive(); return; }
            poll();
        });
    };
    poll();
}

// ObjC 类名登记：同一进程内 dylib 各自定义同名类时，后加载的会覆盖前者，
// 方法实现、静态变量都会串。加载前先查这张表，冲突就拒绝加载。
NSString *MTExtSafetyClaimClasses(NSString *eid, NSArray<NSString *> *classes) {
    if (!eid.length) return nil;
    MTSafetyLoad();
    NSMutableDictionary *owners = MTSafetyDict(@"classOwners");
    for (NSString *name in classes) {
        if (![name isKindOfClass:[NSString class]] || !name.length) continue;
        NSString *owner = owners[name];
        if (owner.length && ![owner isEqualToString:eid]) return owner;
    }
    for (NSString *name in classes) {
        if (![name isKindOfClass:[NSString class]] || !name.length) continue;
        owners[name] = eid;
    }
    MTSafetySave();
    return nil;
}

NSDictionary<NSString *, NSString *> *MTExtSafetyClassOwners(void) {
    MTSafetyLoad();
    return [gGuard[@"classOwners"] copy] ?: @{};
}

BOOL MTExtSafetyTrusted(NSString *eid) {
    if (!eid.length) return NO;
    MTSafetyLoad();
    return [MTSafetyDict(@"trusted")[eid] boolValue];
}

void MTExtSafetySetTrusted(NSString *eid, BOOL trusted) {
    if (!eid.length) return;
    MTSafetyLoad();
    NSMutableDictionary *t = MTSafetyDict(@"trusted");
    t[eid] = @(trusted);
    MTSafetySave();
}

// 清掉所有守卫状态（调试用；扩展管理里「全部恢复」也会用到）
void MTExtSafetyResetAll(void) {
    MTSafetyLoad();
    gGuard[@"pendingExt"] = @"";
    gGuard[@"activeExt"] = @"";
    gGuard[@"disabled"] = @[];
    gGuard[@"reports"] = @[];
    gGuard[@"strikes"] = [NSMutableDictionary dictionary];
    gGuard[@"crashCount"] = @0;
    gGuard[@"safeMode"] = @NO;
    MTSafetySave();
}
