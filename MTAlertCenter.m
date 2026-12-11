// MTAlertCenter — MT 管理器弹窗中心
// 开启「插件联动」且 MTAlertBridge 已安装时：弹窗通过 Darwin 通知在 SpringBoard 上显示（LiquidAss 同款机制）
// 未开启/未安装：回退应用内 UIAlertController，行为不变

#import <UIKit/UIKit.h>
#import "MTJBPath.h"
#import "MTMaterialAlert.h"
#import <notify.h>

static NSString *const kMTAlertNote  = @"com.lgyz.mtfile.alert";
static NSString *const kMTResultNote = @"com.lgyz.mtfile.alert.result";
static NSString *const kMTPayloadPath = @"/var/mobile/Documents/MTFile/alert_payload.plist";
static NSString *const kMTResultPath  = @"/var/mobile/Documents/MTFile/alert_result.plist";

static void MTResultCallback(CFNotificationCenterRef center, void *observer,
                             CFStringRef name, const void *object, CFDictionaryRef userInfo);

@interface MTAlertCenter : NSObject
+ (BOOL)bridgeAvailable;
+ (BOOL)linked;
+ (void)showWithTitle:(NSString *)title message:(NSString *)message;
+ (void)confirmWithTitle:(NSString *)title message:(NSString *)message
             confirmTitle:(NSString *)confirmTitle cancelTitle:(NSString *)cancelTitle
                  handler:(void (^)(BOOL confirmed))handler;
@end

@implementation MTAlertCenter {
}

static NSMutableDictionary *sConfirmBlocks = nil;
static BOOL sObserverReady = NO;

+ (void)ensureObserver {
    if (sObserverReady) return;
    sObserverReady = YES;
    sConfirmBlocks = [NSMutableDictionary dictionary];
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL,
                                    MTResultCallback, (__bridge CFStringRef)kMTResultNote,
                                    NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
}

static void MTResultCallback(CFNotificationCenterRef center, void *observer,
                             CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSDictionary *res = [NSDictionary dictionaryWithContentsOfFile:kMTResultPath];
        if (!res) return;
        NSNumber *seqN = res[@"seq"];
        NSString *button = res[@"button"];
        NSInteger seq = seqN ? seqN.integerValue : -1;
        void (^blk)(BOOL) = sConfirmBlocks[@(seq)];
        if (blk) {
            [sConfirmBlocks removeObjectForKey:@(seq)];
            blk([button isEqualToString:@"ok"]);
        }
        unlink(kMTResultPath.UTF8String);
    });
}

+ (BOOL)bridgeAvailable {
    static NSArray *paths = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        paths = @[
            MTJBPath(@"Library/MobileSubstrate/DynamicLibraries/MTAlertBridge.dylib"),
            @"/Library/MobileSubstrate/DynamicLibraries/MTAlertBridge.dylib",
            MTJBPath(@"usr/lib/MTAlertBridge.dylib"),
        ];
    });
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *p in paths) if ([fm fileExistsAtPath:p]) return YES;
    return NO;
}

+ (BOOL)linked {
    if (![self bridgeAvailable]) return NO;
    return [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_alert_bridge"] == nil ||
           [[NSUserDefaults standardUserDefaults] boolForKey:@"mt_alert_bridge"];
}

+ (NSInteger)nextSeq {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSInteger v = [ud integerForKey:@"mt_alert_seq"];
    v += 1;
    [ud setInteger:v forKey:@"mt_alert_seq"];
    return v;
}

+ (void)postPayload:(NSDictionary *)payload {
    NSMutableDictionary *p = [payload mutableCopy];
    NSInteger seq = [self nextSeq];
    p[@"seq"] = @(seq);
    [p writeToFile:kMTPayloadPath atomically:YES];
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)kMTAlertNote, NULL, NULL, YES);
}

+ (BOOL)androidAlertEnabled {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSNumber *v = [ud objectForKey:@"mt_android_alert"];
    return v ? [v boolValue] : YES;   // 默认开启应用内安卓弹窗
}

+ (void)showWithTitle:(NSString *)title message:(NSString *)message {
    if ([self androidAlertEnabled]) {
        UIViewController *vc = [self topVC];
        if (vc) [MTMaterialAlert showInViewController:vc title:title message:message];
        return;
    }
    if ([self linked]) {
        [self ensureObserver];
        [self postPayload:@{@"title": title ?: @"", @"message": message ?: @"", @"confirm": @NO}];
        return;
    }
    UIViewController *vc = [self topVC];
    if (!vc) return;
    UIAlertController *al = [UIAlertController alertControllerWithTitle:title
                                                                message:message
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [al addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
    [vc presentViewController:al animated:YES completion:nil];
}

+ (void)confirmWithTitle:(NSString *)title message:(NSString *)message
             confirmTitle:(NSString *)confirmTitle cancelTitle:(NSString *)cancelTitle
                  handler:(void (^)(BOOL))handler {
    if ([self androidAlertEnabled]) {
        UIViewController *vc = [self topVC];
        if (vc) {
            [MTMaterialAlert confirmInViewController:vc title:title message:message
                                        confirmTitle:confirmTitle cancelTitle:cancelTitle
                                             handler:handler];
        } else if (handler) { handler(NO); }
        return;
    }
    if ([self linked]) {
        [self ensureObserver];
        NSInteger seq = [self nextSeq];
        if (handler) sConfirmBlocks[@(seq)] = handler;
        NSMutableDictionary *p = [@{@"title": title ?: @"", @"message": message ?: @"",
                                    @"confirm": @YES,
                                    @"confirmTitle": confirmTitle ?: @"确定",
                                    @"cancelTitle": cancelTitle ?: @"取消",
                                    @"seq": @(seq)} mutableCopy];
        [p writeToFile:kMTPayloadPath atomically:YES];
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             (__bridge CFStringRef)kMTAlertNote, NULL, NULL, YES);
        return;
    }
    UIViewController *vc = [self topVC];
    if (!vc) return;
    UIAlertController *al = [UIAlertController alertControllerWithTitle:title
                                                                message:message
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [al addAction:[UIAlertAction actionWithTitle:cancelTitle ?: @"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        if (handler) handler(NO);
    }]];
    [al addAction:[UIAlertAction actionWithTitle:confirmTitle ?: @"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        if (handler) handler(YES);
    }]];
    [vc presentViewController:al animated:YES completion:nil];
}

+ (UIViewController *)topVC {
    UIViewController *root = nil;
    if (@available(iOS 13.0, *)) {
        for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
            if (![sc isKindOfClass:UIWindowScene.class]) continue;
            for (UIWindow *w in ((UIWindowScene *)sc).windows) {
                if (!w.hidden && w.isKeyWindow && w.rootViewController) { root = w.rootViewController; break; }
            }
            if (root) break;
        }
    }
    while (root.presentedViewController) root = root.presentedViewController;
    return root;
}

@end
