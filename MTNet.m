#import "MTNet.h"
#import <spawn.h>
#import <sys/wait.h>
#import <poll.h>
#import <fcntl.h>
#import <unistd.h>
#include <netdb.h>
#include <sys/socket.h>
#include <sys/select.h>
#include <arpa/inet.h>
#include <errno.h>

extern char **environ;

static NSData *MTSpawnCapture(NSString *tool, NSArray<NSString *> *args,
                              NSTimeInterval timeout, int *outStatus, NSString **errOut) {
    int pfd[2];
    if (pipe(pfd) != 0) { if (errOut) *errOut = @"pipe 失败"; return nil; }

    posix_spawn_file_actions_t fa;
    posix_spawn_file_actions_init(&fa);
    posix_spawn_file_actions_adddup2(&fa, pfd[1], STDOUT_FILENO);
    posix_spawn_file_actions_adddup2(&fa, pfd[1], STDERR_FILENO);
    posix_spawn_file_actions_addclose(&fa, pfd[0]);
    posix_spawn_file_actions_addclose(&fa, pfd[1]);

    NSMutableArray *all = [NSMutableArray arrayWithObject:tool];
    [all addObjectsFromArray:args];
    char *argv[24] = {0};
    int n = 0;
    for (NSString *a in all) { if (n < 23) argv[n++] = (char *)a.UTF8String; }
    argv[n] = NULL;

    pid_t pid = 0;
    int rc = posix_spawn(&pid, tool.fileSystemRepresentation, &fa, NULL, argv, environ);
    posix_spawn_file_actions_destroy(&fa);
    close(pfd[1]);
    if (rc != 0) {
        close(pfd[0]);
        if (errOut) *errOut = [NSString stringWithFormat:@"无法启动 %@", tool.lastPathComponent];
        return nil;
    }

    NSMutableData *out = [NSMutableData data];
    uint8_t buf[4096];
    NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + timeout;
    BOOL timedOut = NO;
    while (1) {
        NSTimeInterval left = deadline - [NSDate timeIntervalSinceReferenceDate];
        if (left <= 0) { timedOut = YES; break; }
        struct pollfd p = { pfd[0], POLLIN, 0 };
        int pr = poll(&p, 1, (int)(left * 1000) + 1);
        if (pr <= 0) { if (pr == 0) timedOut = YES; break; }
        ssize_t r = read(pfd[0], buf, sizeof(buf));
        if (r <= 0) break;
        [out appendBytes:buf length:(NSUInteger)r];
        if (out.length > 8 * 1024 * 1024) break;
    }
    close(pfd[0]);

    int status = -1;
    if (timedOut) {
        kill(pid, SIGKILL);
        waitpid(pid, &status, 0);
        if (errOut) *errOut = [NSString stringWithFormat:@"%@ 超时", tool.lastPathComponent];
    } else {
        waitpid(pid, &status, 0);
    }
    if (outStatus) *outStatus = status;
    if (errOut && !timedOut && WIFEXITED(status) && WEXITSTATUS(status) != 0) {
        // helper / curl 失败时会把错误写在 stderr（这里已并入 out），别把它当正文交给上层
        NSString *msg = [out.description?:@"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (msg.length > 160) msg = [msg substringToIndex:160];
        *errOut = msg.length ? msg : [NSString stringWithFormat:@"%@ 退出码 %d", tool.lastPathComponent, WEXITSTATUS(status)];
    }
    return out;
}

static NSData *MTInProcessFetch(NSURL *url, NSTimeInterval timeout, NSString **errOut) {
    __block NSData *data = nil;
    __block NSError *err = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    NSURLRequest *req = [NSURLRequest requestWithURL:url
                                        cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                    timeoutInterval:timeout];
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:req
        completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
            data = d; err = e;
            dispatch_semaphore_signal(sem);
        }];
    [task resume];
    if (dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC))) != 0) {
        [task cancel];
        if (errOut) *errOut = @"本进程请求超时";
        return nil;
    }
    if (err || data.length == 0) {
        if (errOut) *errOut = err.localizedDescription ?: @"空响应";
        return nil;
    }
    return data;
}

// 底层自检：绕过 CFNetwork，直接解析 DNS + 建 TCP。用来区分“系统网络被拦”
// 还是“只有本进程的 NSURLSession 拿不到路径”。
NSString *MTNetDiagnose(NSString *host) {
    if (!host.length) return @"";
    struct addrinfo hints = {0};
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    struct addrinfo *res = NULL;
    int g = getaddrinfo(host.UTF8String, "443", &hints, &res);
    if (g != 0) return [NSString stringWithFormat:@"底层自检：DNS 解析 %@ 失败（%s）", host, gai_strerror(g)];
    int ok = 0, lastErr = 0;
    for (struct addrinfo *p = res; p && !ok; p = p->ai_next) {
        int fd = socket(p->ai_family, p->ai_socktype, 0);
        if (fd < 0) { lastErr = errno; continue; }
        int flags = fcntl(fd, F_GETFL, 0);
        fcntl(fd, F_SETFL, flags | O_NONBLOCK);
        int rc = connect(fd, p->ai_addr, p->ai_addrlen);
        if (rc == 0) { ok = 1; }
        else if (errno == EINPROGRESS) {
            fd_set wf; FD_ZERO(&wf); FD_SET(fd, &wf);
            struct timeval tv = {3, 0};
            if (select(fd + 1, NULL, &wf, NULL, &tv) > 0) {
                int soerr = 0; socklen_t sl = sizeof(soerr);
                getsockopt(fd, SOL_SOCKET, SO_ERROR, &soerr, &sl);
                if (soerr == 0) ok = 1; else lastErr = soerr;
            } else lastErr = ETIMEDOUT;
        } else lastErr = errno;
        close(fd);
    }
    freeaddrinfo(res);
    if (ok) return [NSString stringWithFormat:@"底层自检：直连 %@:443 成功（说明是 App 进程的网络路径被限制）", host];
    return [NSString stringWithFormat:@"底层自检：直连 %@:443 失败（errno %d）", host, lastErr];
}

NSData *MTNetFetchData(NSURL *url, NSTimeInterval timeout, NSString **errDesc) {
    NSString *fee = nil;
    NSString *u = url.absoluteString;
    if (!u.length) { if (errDesc) *errDesc = @"URL 为空"; return nil; }

    // 1) 本进程（TrollStore 版一般到这里就成功）
    NSData *d = MTInProcessFetch(url, timeout, &fee);
    if (d.length) return d;

    // 2) 跨进程：内置 helper 优先，再退回系统 curl / wget
    NSString *bundle = [NSBundle mainBundle].bundlePath;
    NSArray *cands = @[
        [bundle stringByAppendingPathComponent:@"mtnethelper"],
        @"/var/jb/usr/bin/curl", @"/usr/bin/curl",
        @"/var/jb/usr/local/bin/curl", @"/usr/local/bin/curl",
        @"/var/jb/usr/bin/wget", @"/usr/bin/wget",
    ];
    NSMutableArray *fails = [NSMutableArray array];
    if (fee.length) [fails addObject:fee];

    for (NSString *tool in cands) {
        if (![[NSFileManager defaultManager] isExecutableFileAtPath:tool]) continue;
        NSArray *args;
        NSTimeInterval t = timeout < 18 ? 18 : timeout;
        NSString *name = tool.lastPathComponent;
        if ([name isEqualToString:@"mtnethelper"]) {
            args = @[ u ];
        } else if ([name hasPrefix:@"curl"]) {
            args = @[ @"-sSL", @"--max-time", @"20", @"-A", @"MTFile/1.0", u ];
        } else {
            args = @[ @"-q", @"-O", @"-", @"--timeout=20", @"--no-check-certificate", u ];
        }
        NSString *e2 = nil;
        int st = 0;
        NSData *r = MTSpawnCapture(tool, args, t, &st, &e2);
        if (e2.length) [fails addObject:[NSString stringWithFormat:@"%@：%@", name, e2]];
        else if (st != 0) [fails addObject:[NSString stringWithFormat:@"%@ 退出状态 %d", name, st]];
        if (st != 0) continue;           // 退出码非 0 一定是失败，换下一个工具
        if (r.length) {
            // curl/wget 失败时可能只吐错误文本，交给上层 JSON 解析去判断
            return r;
        }
    }
    if (errDesc) *errDesc = [fails componentsJoinedByString:@"；"];
    return nil;
}
