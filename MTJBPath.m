#import "MTJBPath.h"
#import <limits.h>
#import <string.h>

NSString *MTJBRoot(void) {
    static NSString *cached = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *bp = [NSBundle mainBundle].bundlePath;
        NSRange r = [bp rangeOfString:@".jbroot-"];
        if (r.location != NSNotFound) {
            NSString *tail = [bp substringFromIndex:r.location];
            NSArray *parts = [tail componentsSeparatedByString:@"/"];
            cached = [bp substringToIndex:r.location + [parts.firstObject length]];
        } else if ([[NSFileManager defaultManager] fileExistsAtPath:@"/var/jb"]) {
            // roothide 的 /var/jb 是软链到 .jbroot-xxx，必须解析出真实前缀，否则当 rootless 处理找错路径
            NSString *target = [NSString stringWithContentsOfFile:@"/var/jb/.jbroot-path"
                                                         encoding:NSUTF8StringEncoding error:NULL];
            target = [target stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            NSString *link = [[NSFileManager defaultManager] destinationOfSymbolicLinkAtPath:@"/var/jb" error:NULL];
            if (link.length && [link rangeOfString:@".jbroot-"].length) cached = link;
            else if (target.length && [target rangeOfString:@".jbroot-"].length) cached = target;
            else {
                char resolved[PATH_MAX] = {0};
                if (realpath("/var/jb", resolved) && strstr(resolved, ".jbroot-")) cached = @(resolved);
            }
            if (!cached.length) cached = @"/var/jb";
        } else {
            cached = @"";
        }
    });
    return cached;
}

NSString *MTJBPath(NSString *rel) {
    NSString *root = MTJBRoot();
    if (root.length) return [root stringByAppendingPathComponent:rel];
    return [@"/" stringByAppendingPathComponent:rel];
}

BOOL MTIsRoothide(void) {
    return [MTJBRoot() rangeOfString:@".jbroot-"].length > 0;
}

BOOL MTIsTrollStore(void) {
    NSString *bp = [NSBundle mainBundle].bundlePath;
    if ([bp hasPrefix:@"/var/containers/Bundle/Application/"]) return YES;
    NSString *root = MTJBRoot();
    // 没有越狱根、又不在普通 /Applications：按 TrollStore / 侧载处理
    return root.length == 0 && ![bp hasPrefix:@"/Applications/"];
}
