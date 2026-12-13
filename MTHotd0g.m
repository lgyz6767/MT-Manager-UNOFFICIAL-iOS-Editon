#import "MTHotd0g.h"
#import "Hotd0gShim.h"
#import <unistd.h>

static NSString *gHDLastError = nil;
static NSMutableArray<NSString *> *gHDLog = nil;

static void MTHDLogInit(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gHDLog = [NSMutableArray array];
        hd_set_logger(^(NSString *line) {
            if (!line.length) return;
            if (gHDLog.count > 300) [gHDLog removeObjectAtIndex:0];
            [gHDLog addObject:line];
        });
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

static BOOL MTHDIsContainersPath(NSString *p) {
    return [p hasPrefix:@"/private/var/mobile/Containers"] || [p hasPrefix:@"/var/mobile/Containers"] ||
           [p hasPrefix:@"/private/var/mobile/Media"]      || [p hasPrefix:@"/var/mobile/Media"];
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
        [gHDLog addObject:[NSString stringWithFormat:@"connect → %@", MTHDDesc(r)]];
        if (!ok) gHDLastError = r[@"error"] ?: @"siriactionsd 连接失败";
    });
    return ok;
}

BOOL MTHotdGrant(NSString *path) {
    if (!path.length || !MTHotdAvailable()) return NO;

    NSDictionary *r = hd_grant(path);
    if ([r[@"ok"] boolValue]) return YES;
    NSString *why = [NSString stringWithFormat:@"bookmark[%@] %@", r[@"stage"] ?: @"?", r[@"error"] ?: @"?"];

    // 别的 App 的容器没法 bookmark（lstat 就失败），走 PhotosFileProvider 相对穿越
    if (MTHDIsContainersPath(path)) {
        NSDictionary *p = hd_photos_grant(path);
        if ([p[@"ok"] boolValue]) return YES;
        if (p[@"error"]) why = [NSString stringWithFormat:@"bookmark[%@] %@ | photos %@",
                                r[@"stage"] ?: @"?", r[@"error"] ?: @"?", p[@"error"]];
    }

    // /private/var/mobile/Library 这类用 LocalStorage 的 fid 路线
    NSString *canonical = path;
    if ([canonical hasPrefix:@"/var/"]) canonical = [@"/private" stringByAppendingString:canonical];
    if ([canonical hasPrefix:@"/private/var/mobile/Library"]) {
        NSDictionary *f = hd_fid_grant(path);
        if ([f[@"ok"] boolValue]) return YES;
        if (f[@"detail"]) why = f[@"detail"];
    }

    gHDLastError = why ?: @"授权被拒绝";
    return NO;
}

void MTHotdGrantRoots(void) {
    if (!MTHotdAvailable()) return;
    for (NSString *root in @[@"/var/mobile/Containers/Data/Application",
                             @"/var/mobile/Containers/Shared/AppGroup",
                             @"/var/containers/Bundle/Application",
                             @"/var/mobile/Media"]) {
        MTHotdGrant(root);
    }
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
    if (!gHDLog.count) return @"(shim 没有输出任何日志)";
    return [gHDLog componentsJoinedByString:@"\n"];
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
    [s appendFormat:@"系统：iOS %ld.%ld.%ld  机型：%@\n", (long)v.majorVersion, (long)v.minorVersion, (long)v.patchVersion, @"—"];
    [s appendFormat:@"进程：uid=%d euid=%d 沙盒容器=%s\n\n", getuid(), geteuid(),
     NSHomeDirectory().UTF8String];

    add(@"① identity：", nil);
    add(@"   %@", MTHDDesc(hd_identity()));

    add(@"② connect：", nil);
    NSDictionary *c = hd_connect();
    BOOL connected = [c[@"ok"] boolValue];
    add(@"   %@", MTHDDesc(c));

    if (connected) {
        add(@"③ status：", nil);
        for (NSString *p in @[@"/var/mobile", @"/var/mobile/Containers",
                              @"/var/mobile/Containers/Data/Application", @"/var/mobile/Media"]) {
            add(@"   %@ → %@", p, MTHDDesc(hd_status(p)));
        }

        add(@"④ grant → 立即 readdir 校验：", nil);
        NSFileManager *fm = NSFileManager.defaultManager;
        for (NSString *p in @[@"/var/mobile/Containers/Data/Application",
                              @"/var/mobile/Containers/Shared/AppGroup",
                              @"/var/containers/Bundle/Application",
                              @"/var/mobile/Media",
                              @"/var/mobile/Library"]) {
            NSDictionary *g = hd_grant(p);
            NSError *err = nil;
            NSUInteger n = [fm contentsOfDirectoryAtPath:p error:&err].count;
            add(@"   %@\n      grant: %@\n      readdir: %lu 项%@", p, MTHDDesc(g), (unsigned long)n,
                n ? @"" : [NSString stringWithFormat:@"  (err %ld %@)", (long)err.code, err.localizedFailureReason ?: @""]);
            if (![g[@"ok"] boolValue] && MTHDIsContainersPath(p)) {
                add(@"      photos: %@", MTHDDesc(hd_photos_grant(p)));
            }
        }
    }

    [s appendString:@"\n—— shim 日志 ——\n"];
    [s appendString:MTHotdLogText()];
    return s;
}
