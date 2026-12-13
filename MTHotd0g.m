#import "MTHotd0g.h"
#import "Hotd0gShim.h"

static NSString *gHDLastError = nil;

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
        NSDictionary *r = hd_connect();
        ok = [r[@"ok"] boolValue];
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