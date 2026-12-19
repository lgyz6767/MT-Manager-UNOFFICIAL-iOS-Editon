#import <Foundation/Foundation.h>

// ============================================================
//  扩展安全（崩溃隔离 / 禁用 / 安全模式 / 依赖隔离）
//
//  原理：宿主在"加载扩展""扩展页面在前台"时写一个守卫文件并立即落盘。
//  正常退到后台 / 退出时清掉守卫。下次启动如果发现守卫还在，说明上一次
//  是在扩展代码里死掉的（dlopen 崩溃 / 页面崩溃），据此禁用对应扩展。
//
//  连续第二次扩展崩溃 → 安全模式：禁用全部扩展，只保留宿主功能。
// ============================================================

FOUNDATION_EXPORT void MTExtSafetyBeginLaunch(void);      // 启动最早调用
FOUNDATION_EXPORT NSArray<NSDictionary *> *MTExtSafetyPendingReports(void); // [{ext,name,kind}]
FOUNDATION_EXPORT void MTExtSafetyAcknowledgeReports(void);
FOUNDATION_EXPORT BOOL MTExtSafetySafeMode(void);
FOUNDATION_EXPORT void MTExtSafetyExitSafeMode(void);

FOUNDATION_EXPORT BOOL MTExtSafetyIsDisabled(NSString *eid);
FOUNDATION_EXPORT void MTExtSafetySetDisabled(NSString *eid, BOOL disabled);
FOUNDATION_EXPORT NSInteger MTExtSafetyStrikes(NSString *eid);

FOUNDATION_EXPORT void MTExtSafetyMarkLoading(NSString *eid);
FOUNDATION_EXPORT void MTExtSafetyClearLoading(void);
FOUNDATION_EXPORT void MTExtSafetyMarkActive(NSString *eid);
FOUNDATION_EXPORT void MTExtSafetyClearActive(void);
// 打开扩展页面后调用：标记 active，并轮询到该页面消失为止再清除（崩溃时来不及清除）
FOUNDATION_EXPORT void MTExtSafetyWatchActiveController(id vc, NSString *eid);

// ObjC 类名隔离：同一个进程里两个 dylib 定义同名类会互相覆盖/方法串味。
// 加载成功立刻登记；重名就返回占用者 id，调用方据此拒绝加载。
FOUNDATION_EXPORT NSString *MTExtSafetyClaimClasses(NSString *eid, NSArray<NSString *> *classes);
FOUNDATION_EXPORT NSDictionary<NSString *, NSString *> *MTExtSafetyClassOwners(void);

// 信任（可改文件）
FOUNDATION_EXPORT void MTExtSafetyResetAll(void);
FOUNDATION_EXPORT BOOL MTExtSafetyTrusted(NSString *eid);
FOUNDATION_EXPORT void MTExtSafetySetTrusted(NSString *eid, BOOL trusted);
