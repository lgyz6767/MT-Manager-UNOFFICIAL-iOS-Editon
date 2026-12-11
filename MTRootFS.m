#import "MTRootFS.h"
#import <sys/socket.h>
#import <sys/un.h>
#import <sys/wait.h>
#import <spawn.h>
#import <unistd.h>
#import <fcntl.h>
#import <errno.h>
#include <string.h>

extern char **environ;

static NSString *const kMTRootDaemonSockets[] = { @"/var/jb/var/run/mtrootd.sock", @"/var/run/mtrootd.sock", nil };
static NSString *const kMTRootHelperPaths[] = {
    @"/var/jb/usr/bin/mtroothelper", @"/usr/bin/mtroothelper",
    @"/var/jb/usr/local/bin/mtroothelper", @"/usr/local/bin/mtroothelper", nil
};
static NSString *gChannel = nil;
static BOOL gProbed = NO;

@implementation MTRootFS

+ (NSString *)helperPath {
    for (int i = 0; kMTRootHelperPaths[i]; i++) {
        NSString *p = kMTRootHelperPaths[i];
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:p]) return p;
    }
    return nil;
}

#pragma mark - base64

static NSString *B64Encode(NSData *d) {
    return [d base64EncodedStringWithOptions:0];
}

static NSData *B64Decode(NSString *s) {
    if (!s.length) return [NSData data];
    return [[NSData alloc] initWithBase64EncodedString:s options:0];
}

#pragma mark - socket

static int ConnectDaemon(NSString **usedPath) {
    for (int i = 0; kMTRootDaemonSockets[i]; i++) {
        NSString *p = kMTRootDaemonSockets[i];
        if (![[NSFileManager defaultManager] fileExistsAtPath:p]) continue;
        int fd = socket(AF_UNIX, SOCK_STREAM, 0);
        if (fd < 0) continue;
        struct sockaddr_un a; memset(&a, 0, sizeof(a));
        a.sun_family = AF_UNIX;
        snprintf(a.sun_path, sizeof(a.sun_path), "%s", p.UTF8String);
        if (connect(fd, (struct sockaddr *)&a, sizeof(a)) == 0) {
            if (usedPath) *usedPath = p;
            return fd;
        }
        close(fd);
    }
    return -1;
}

static BOOL WriteAllFd(int fd, const void *buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t w = write(fd, (const char *)buf + off, len - off);
        if (w <= 0) return NO;
        off += (size_t)w;
    }
    return YES;
}

// 读一行（不包含 \n）
static NSString *ReadLineFd(int fd, size_t max) {
    NSMutableString *s = [NSMutableString string];
    char c;
    while (s.length < max) {
        ssize_t r = read(fd, &c, 1);
        if (r <= 0) return nil;
        if (c == '\n') return s;
        [s appendFormat:@"%c", c];
    }
    return nil;
}

static int ReadFdAll(int fd, void **out, size_t *len) {
    size_t cap = 1 << 16, n = 0;
    char *b = malloc(cap);
    if (!b) return -1;
    for (;;) {
        if (n == cap) { cap *= 2; char *nb = realloc(b, cap); if (!nb) { free(b); return -1; } b = nb; }
        ssize_t r = read(fd, b + n, cap - n);
        if (r < 0) { if (errno == EINTR) continue; free(b); return -1; }
        if (r == 0) break;
        n += (size_t)r;
    }
    *out = b; *len = n;
    return 0;
}

// 通过 daemon 执行一次操作；返回 nil 表示"daemon 不可用"，否则返回响应文本（ok 的 payload 已 base64）
static NSString *DaemonCall(NSString *op, NSString *path, NSString *arg, NSData *payload, NSError **err) {
    NSString *sock = nil;
    int fd = ConnectDaemon(&sock);
    if (fd < 0) return nil;
    // 字段：op 	 b64(path|-) 	 b64(arg|-) [	 LEN]
    NSMutableString *req = [NSMutableString stringWithFormat:@"%@\t", op];
    [req appendString:path.length ? B64Encode([path dataUsingEncoding:NSUTF8StringEncoding]) : @"-"];
    [req appendString:@"\t"];
    [req appendString:arg.length ? B64Encode([arg dataUsingEncoding:NSUTF8StringEncoding]) : @"-"];
    if (payload) [req appendFormat:@"\t%lu", (unsigned long)payload.length];
    [req appendString:@"\n"];
    BOOL sent = WriteAllFd(fd, req.UTF8String, strlen(req.UTF8String));
    if (sent && payload.length) sent = WriteAllFd(fd, payload.bytes, payload.length);
    if (!sent) { close(fd); if (err) *err = [NSError errorWithDomain:@"MTRootFS" code:1 userInfo:@{NSLocalizedDescriptionKey: @"写入 root 服务失败"}]; return @""; }
    NSString *line = ReadLineFd(fd, 1 << 20);
    close(fd);
    if (!line) { if (err) *err = [NSError errorWithDomain:@"MTRootFS" code:2 userInfo:@{NSLocalizedDescriptionKey: @"root 服务无响应"}]; return @""; }
    NSArray *parts = [line componentsSeparatedByString:@"\t"];
    NSString *status = parts.firstObject;
    NSString *body = parts.count > 1 ? parts[1] : @"";
    if ([status isEqualToString:@"ok"]) return [NSString stringWithFormat:@"ok\t%@", body];
    NSString *msg = [[NSString alloc] initWithData:B64Decode(body) encoding:NSUTF8StringEncoding] ?: @"操作失败";
    if (err) *err = [NSError errorWithDomain:@"MTRootFS" code:3 userInfo:@{NSLocalizedDescriptionKey: msg}];
    return @"";
}

#pragma mark - helper

// 运行 setuid 助手，返回 stdout；status 为退出码
static NSData *RunHelper(NSString *helper, NSArray<NSString *> *args, NSData *stdinData, int *statusOut, NSString **stderrText) {
    int inPipe[2] = {-1, -1}, outPipe[2] = {-1, -1}, errPipe[2] = {-1, -1};
    if (pipe(inPipe) != 0 || pipe(outPipe) != 0 || pipe(errPipe) != 0) return nil;
    posix_spawn_file_actions_t fa;
    posix_spawn_file_actions_init(&fa);
    posix_spawn_file_actions_adddup2(&fa, inPipe[0], 0);
    posix_spawn_file_actions_adddup2(&fa, outPipe[1], 1);
    posix_spawn_file_actions_adddup2(&fa, errPipe[1], 2);
    posix_spawn_file_actions_addclose(&fa, inPipe[1]);
    posix_spawn_file_actions_addclose(&fa, outPipe[0]);
    posix_spawn_file_actions_addclose(&fa, errPipe[0]);

    NSMutableArray *argv = [NSMutableArray arrayWithObject:helper];
    [argv addObjectsFromArray:args];
    char **av = calloc(argv.count + 1, sizeof(char *));
    for (NSUInteger i = 0; i < argv.count; i++) av[i] = (char *)[(NSString *)argv[i] UTF8String];
    pid_t pid = 0;
    int rc = posix_spawn(&pid, helper.UTF8String, &fa, NULL, av, environ);
    free(av);
    posix_spawn_file_actions_destroy(&fa);
    close(inPipe[0]); close(outPipe[1]); close(errPipe[1]);
    if (rc != 0) {
        close(inPipe[1]); close(outPipe[0]); close(errPipe[0]);
        return nil;
    }
    if (stdinData.length) WriteAllFd(inPipe[1], stdinData.bytes, stdinData.length);
    close(inPipe[1]);

    void *outBuf = NULL; size_t outLen = 0;
    ReadFdAll(outPipe[0], &outBuf, &outLen);
    close(outPipe[0]);
    void *errBuf = NULL; size_t errLen = 0;
    ReadFdAll(errPipe[0], &errBuf, &errLen);
    close(errPipe[0]);

    int st = 0; waitpid(pid, &st, 0);
    if (statusOut) *statusOut = WIFEXITED(st) ? WEXITSTATUS(st) : -1;
    if (stderrText) {
        NSString *s = errLen ? [[NSString alloc] initWithBytes:errBuf length:errLen encoding:NSUTF8StringEncoding] : nil;
        *stderrText = [s stringByTrimmingCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    }
    free(errBuf);
    NSData *out = outLen ? [NSData dataWithBytes:outBuf length:outLen] : [NSData data];
    free(outBuf);
    return out;
}

// 统一入口：先 daemon，失败再 helper
static NSString *RootCall(NSString *op, NSString *path, NSString *arg, NSData *payload, NSData **outData, NSError **err) {
    NSString *r = DaemonCall(op, path, arg, payload, err);
    if (r.length) {
        NSArray *p = [r componentsSeparatedByString:@"\t"];
        if (outData) *outData = B64Decode(p.count > 1 ? p[1] : @"");
        return @"ok";
    }
    NSString *helper = [MTRootFS helperPath];
    if (!helper.length) return nil;
    NSMutableArray *args = [NSMutableArray arrayWithObjects:@"-fs", op, nil];
    if (path) [args addObject:path];
    if (arg) [args addObject:arg];
    int st = -1; NSString *errText = nil;
    NSData *out = RunHelper(helper, args, payload, &st, &errText);
    if (st != 0) {
        if (err) *err = [NSError errorWithDomain:@"MTRootFS" code:(NSInteger)st
                                            userInfo:@{NSLocalizedDescriptionKey: errText.length ? errText : @"root 助手执行失败"}];
        return @"";
    }
    if (outData) *outData = out ?: [NSData data];
    return @"ok";
}

#pragma mark - availability

+ (BOOL)available {
    @synchronized (self) {
        if (gProbed) return gChannel.length > 0;
        gProbed = YES;
        NSString *sock = nil;
        int fd = ConnectDaemon(&sock);
        if (fd >= 0) { close(fd); gChannel = @"daemon"; return YES; }
        NSData *out = nil; NSError *e = nil;
        if ([self helperPath] && [RootCall(@"id", nil, nil, nil, &out, &e) isEqualToString:@"ok"]) {
            NSString *s = out.length ? [[NSString alloc] initWithData:out encoding:NSUTF8StringEncoding] : @"";
            if ([s hasPrefix:@"0:"]) { gChannel = @"helper"; return YES; }
        }
        gChannel = nil;
        return NO;
    }
}

+ (void)resetAvailabilityCache {
    @synchronized (self) { gProbed = NO; gChannel = nil; }
}

+ (NSString *)channel {
    [self available];
    return gChannel;
}

#pragma mark - ops

+ (NSData *)readDataAtPath:(NSString *)path error:(NSError **)err {
    NSData *out = nil;
    if (![RootCall(@"read", path, nil, nil, &out, err) isEqualToString:@"ok"]) return nil;
    return out;
}

+ (BOOL)writeData:(NSData *)data toPath:(NSString *)path error:(NSError **)err {
    return [RootCall(@"write", path, nil, data, NULL, err) isEqualToString:@"ok"];
}

+ (BOOL)deleteItemAtPath:(NSString *)path error:(NSError **)err {
    return [RootCall(@"delete", path, nil, nil, NULL, err) isEqualToString:@"ok"];
}

+ (BOOL)createDirectoryAtPath:(NSString *)path error:(NSError **)err {
    return [RootCall(@"mkdir", path, nil, nil, NULL, err) isEqualToString:@"ok"];
}

+ (BOOL)renameItemAtPath:(NSString *)from toPath:(NSString *)to error:(NSError **)err {
    return [RootCall(@"rename", from, to, nil, NULL, err) isEqualToString:@"ok"];
}

+ (BOOL)copyItemAtPath:(NSString *)from toPath:(NSString *)to error:(NSError **)err {
    return [RootCall(@"copy", from, to, nil, NULL, err) isEqualToString:@"ok"];
}

+ (BOOL)chmodPath:(NSString *)path mode:(int)mode error:(NSError **)err {
    NSString *oct = [NSString stringWithFormat:@"%o", mode];
    return [RootCall(@"chmod", path, oct, nil, NULL, err) isEqualToString:@"ok"];
}

+ (BOOL)chownPath:(NSString *)path uid:(int)uid gid:(int)gid error:(NSError **)err {
    NSString *arg = [NSString stringWithFormat:@"%d:%d", uid, gid];
    return [RootCall(@"chown", path, arg, nil, NULL, err) isEqualToString:@"ok"];
}

+ (NSArray<NSString *> *)namesInDirectory:(NSString *)path error:(NSError **)err {
    NSData *out = nil;
    if (![RootCall(@"list", path, nil, nil, &out, err) isEqualToString:@"ok"]) return nil;
    NSString *s = [[NSString alloc] initWithData:out encoding:NSUTF8StringEncoding];
    if (!s.length) return @[];
    return [s componentsSeparatedByString:@"\n"];
}
@end
