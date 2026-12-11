#import "MTFilzaScripts.h"
#import "MTShell.h"
#import <sys/stat.h>

@implementation MTFilzaScript

+ (NSString *)scriptsDirectory {
    return @"/var/mobile/Library/Filza/scripts";
}

+ (NSArray<MTFilzaScript *> *)allScripts {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = [self scriptsDirectory];
    NSArray *names = [fm contentsOfDirectoryAtPath:dir error:NULL];
    if (!names) return @[];
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *n in [names sortedArrayUsingSelector:@selector(localizedStandardCompare:)]) {
        if ([n hasPrefix:@"."]) continue;
        NSString *full = [dir stringByAppendingPathComponent:n];
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:full isDirectory:&isDir] || isDir) continue;
        NSString *ext = n.pathExtension.lowercaseString;
        // Filza 用 .script，社区也常见 .sh
        if (![ext isEqualToString:@"script"] && ![ext isEqualToString:@"sh"]) continue;
        MTFilzaScript *s = [MTFilzaScript new];
        s.path = full;
        s.name = [n stringByDeletingPathExtension];
        [s parseHeader];
        [out addObject:s];
    }
    return out;
}

- (void)parseHeader {
    NSString *text = [NSString stringWithContentsOfFile:self.path encoding:NSUTF8StringEncoding error:NULL];
    NSMutableArray *ins = [NSMutableArray array];
    NSString *warn = nil;
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSString *t = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if ([t hasPrefix:@"#warning:"]) {
            NSString *v = [[t substringFromIndex:9] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if (v.length) warn = v;
        } else if ([t hasPrefix:@"#input:"]) {
            NSString *v = [[t substringFromIndex:7] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            [ins addObject:v.length ? v : @"请输入参数"];
        }
    }
    self.warning = warn ?: @"";
    self.inputs = ins;
}

- (NSDictionary *)runOnPath:(NSString *)filePath inputs:(NSArray<NSString *> *)inputs cwd:(NSString *)cwd argv0:(NSString *)argv0 {
    NSString *dir = filePath.stringByDeletingLastPathComponent ?: @"/var/mobile";
    NSString *fname = filePath.lastPathComponent ?: @"";
    struct stat st;
    NSString *owner = @"501:501";
    if (stat(filePath.fileSystemRepresentation, &st) == 0) {
        owner = [NSString stringWithFormat:@"%d:%d", st.st_uid, st.st_gid];
    }
    NSMutableArray *args = [NSMutableArray array];
    // Filza 用 /bin/sh 直接执行脚本文件，参数由脚本内 $1..$N 读取
    NSString *sh = MTSystemShellPath();
    [args addObject:sh];
    [args addObject:self.path];
    [args addObject:fname];
    [args addObject:owner];
    for (NSString *v in inputs) [args addObject:v ?: @""];

    NSString *cmd = [NSString stringWithFormat:@"cd %@ && PATH=/var/jb/usr/bin:/var/jb/bin:/usr/bin:/bin:/usr/sbin:/sbin \"%@\" \"%@\" \"%@\" \"%@\"",
                     [self shellQuote:dir], self.path, [self shellQuote:fname], owner];
    for (NSString *v in inputs) cmd = [cmd stringByAppendingFormat:@" %@", [self shellQuote:v ?: @""]];
    (void)args;

    if (MTRootHelperAvailable()) return MTShellRunAsRoot(cmd, dir, 60);
    return MTShellRun(@[sh, @"-c", cmd], dir, 60);
}

- (NSString *)shellQuote:(NSString *)s {
    NSMutableString *m = [[NSMutableString alloc] initWithString:@"'"];
    for (NSInteger i = 0; i < (NSInteger)s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if (c == '\'') [m appendString:@"'\\''"];
        else [m appendFormat:@"%C", c];
    }
    [m appendString:@"'"];
    return m;
}

- (NSDictionary *)runOnPath:(NSString *)filePath inputs:(NSArray<NSString *> *)inputs {
    return [self runOnPath:filePath inputs:inputs cwd:nil argv0:nil];
}

@end
