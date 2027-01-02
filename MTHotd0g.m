#import "MTHotd0g.h"
#import "Hotd0gShim.h"
#import <unistd.h>
#import <stdatomic.h>
#import <stdarg.h>

static NSString *gHDLastError = nil;
static NSMutableArray<NSString *> *gHDLog = nil;

static void MTHDLogSink(void *_Nullable context, const char *_Nullable message) {
    if (!message) return;
    NSString *line = [NSString stringWithUTF8String:message];
    if (!line.length) return;
    @synchronized (gHDLog) {
        if (!gHDLog) gHDLog = [NSMutableArray array];
        if (gHDLog.count > 300) [gHDLog removeObjectAtIndex:0];
        [gHDLog addObject:line];
    }
}

static void MTHDLogInit(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        @synchronized (gHDLog) { gHDLog = [NSMutableArray array]; }
        hd_set_logger(MTHDLogSink);
        NSData *saved = [[NSUserDefaults standardUserDefaults] dataForKey:@"mt_hd_carrier"];
        if (saved.length) {
            hd_set_carrier_bookmark(saved);
        }
    });
}

static NSString *MTHDDesc(id obj) {
    if (!obj) return @"(null)";
    if ([obj isKindOfClass:NSDictionary.class]) {
        NSMutableArray *kv = [NSMutableArray array];
        [(NSDictionary *)obj enumerateKeysAndObjectsUsingBlock:^(id k, id v, BOOL *stop) {
            [kv addObject:[NSString stringWithFormat:@"%@=%@", k, v]];
        }];
        return [kv componentsJoinedByString:@", "];
    }
    return [obj description];
}

static NSString *MTHDWhy(NSDictionary *r) {
    NSString *stage = r[@"stage"] ?: @"?";
    NSString *detail = r[@"detail"] ?: r[@"error"] ?: @"?";
    return [NSString stringWithFormat:@"%@：%@", stage, detail];
}

static BOOL MTHDIsHotdRoot(NSString *p) {
    return [p hasPrefix:@"/private/var/mobile/Containers"] || [p hasPrefix:@"/var/mobile/Containers"] ||
           [p hasPrefix:@"/private/var/mobile/Media"]      || [p hasPrefix:@"/var/mobile/Media"]      ||
           [p hasPrefix:@"/private/var/mobile/Library"]    || [p hasPrefix:@"/var/mobile/Library"];
}

void MTHotdSetCarrierBookmark(NSData *bookmark) {
    MTHDLogInit();
    hd_set_carrier_bookmark(bookmark);
}

BOOL MTHotdCarrierReady(void) {
    MTHDLogInit();
    return hd_carrier_ready();
}

BOOL MTHotdAvailable(void) {
    static dispatch_once_t once;
    static BOOL ok = NO;
    dispatch_once(&once, ^{
        if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion < 15) {
            gHDLastError = @"hotd0g 需要 iOS 15 以上";
            return;
        }
        MTHDLogInit();
        NSDictionary *r = hd_connect();
        ok = [r[@"ok"] boolValue];
        if (!ok) gHDLastError = MTHDWhy(r);
    });
    return ok;
}

BOOL MTHotdGrant(NSString *path) {
    if (!path.length || !MTHotdAvailable()) return NO;

    // 新版 shim 内部已按路径类型分派：Library 走 LocalStorage fid，
    // Containers/Media 走 PhotosFileProvider 相对穿越，其它走 bookmark，
    // 而且每个分支都会 consume 之后真的 access() 校验一次。
    NSDictionary *r = hd_grant_path(path);
    if ([r[@"ok"] boolValue]) return YES;

    if (MTHDIsHotdRoot(path)) {
        NSDictionary *p = hd_photos_grant(path);
        if ([p[@"ok"] boolValue]) return YES;
        gHDLastError = [NSString stringWithFormat:@"%@ ｜ photos %@",
                        MTHDWhy(r), MTHDWhy(p)];
        return NO;
    }

    gHDLastError = MTHDWhy(r);
    return NO;
}

void MTHotdGrantRoots(void) {
    if (!MTHotdAvailable()) return;
    for (NSString *root in @[@"/var/mobile/Containers/Data/Application",
                             @"/var/mobile/Containers/Shared/AppGroup",
                             @"/var/mobile/Media",
                             @"/var/mobile/Library"]) {
        MTHotdGrant(root);
    }
    // hotd0g 够不到 Bundle 目录，这一项失败是正常的，留在循环外不污染 LastError
    hd_grant_path(@"/var/containers/Bundle/Application");
}

NSString *MTHotdStatusText(void) {
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion < 15)
        return @"hotd0g 需要 iOS 15 以上";
    if (!MTHotdAvailable())
        return [@"hotd0g 连不上 siriactionsd：" stringByAppendingString:gHDLastError ?: @"未知原因"];
    return gHDLastError.length ? [@"hotd0g：" stringByAppendingString:gHDLastError] : @"hotd0g 可用";
}

NSString *MTHotdLogText(void) {
    MTHDLogInit();
    @synchronized (gHDLog) {
        if (!gHDLog.count) return @"(shim 没有输出任何日志)";
        return [gHDLog componentsJoinedByString:@"\n"];
    }
}

NSString *MTHotdSelftest(void) {
    MTHDLogInit();
    NSMutableString *s = [NSMutableString string];
    void (^add)(NSString *, ...) = ^(NSString *fmt, ...) {
        va_list ap; va_start(ap, fmt);
        NSString *line = [[NSString alloc] initWithFormat:fmt arguments:ap];
        va_end(ap);
        [s appendFormat:@"%@\n", line];
    };

    NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
    [s appendFormat:@"系统：iOS %ld.%ld.%ld\n", (long)v.majorVersion, (long)v.minorVersion, (long)v.patchVersion];
    [s appendFormat:@"进程：uid=%d euid=%d 沙盒容器=%s\n\n", getuid(), geteuid(), NSHomeDirectory().UTF8String];

    add(@"① 签名：");
    add(@"   %@", MTHDDesc(hd_signing_info()));

    add(@"② connect：");
    NSDictionary *c = hd_connect();
    add(@"   %@", MTHDDesc(c));

    if ([c[@"ok"] boolValue]) {
        add(@"③ grant → 立即 readdir 校验（新版 shim）：");
        NSFileManager *fm = NSFileManager.defaultManager;
        for (NSString *p in @[@"/var/mobile/Containers/Data/Application",
                              @"/var/mobile/Containers/Shared/AppGroup",
                              @"/var/mobile/Media",
                              @"/var/mobile/Library",
                              @"/var/containers/Bundle/Application"]) {
            NSDictionary *g = hd_grant_path(p);
            if (![g[@"ok"] boolValue] && MTHDIsHotdRoot(p)) {
                NSDictionary *ph = hd_photos_grant(p);
                if ([ph[@"ok"] boolValue]) g = ph;
            }
            NSError *err = nil;
            NSArray *items = [fm contentsOfDirectoryAtPath:p error:&err];
            add(@"   %@\n      grant: %@\n      readdir: %lu 项%@", p, MTHDDesc(g), (unsigned long)items.count,
                items.count ? @"" : [NSString stringWithFormat:@"  (err %ld %@)", (long)err.code,
                                     err.localizedFailureReason ?: @""]);
        }
    }

    [s appendString:@"\n—— shim 日志 ——\n"];
    [s appendString:MTHotdLogText()];
    return s;
}
