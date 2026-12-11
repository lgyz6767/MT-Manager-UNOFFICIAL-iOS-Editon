#import "MTShell.h"
#import <spawn.h>
#import <sys/wait.h>
#import <sys/stat.h>
#import <poll.h>
#import <fcntl.h>
#import <unistd.h>
#import "MTBuildFlags.h"

extern char **environ;

NSString *MTRootHelperPath(void) {
    NSMutableArray *c = [NSMutableArray arrayWithArray:@[@"/var/jb/usr/bin/mtroothelper", @"/usr/bin/mtroothelper",
                   @"/var/jb/usr/local/bin/mtroothelper", @"/usr/local/bin/mtroothelper"]];
    if (MTIsWQBuild()) {
        // 漏洞版：看有没有被漏洞落地的 setuid 提权助手（不内置任何 exploit）
        NSString *bundle = [[NSBundle mainBundle] pathForResource:@"wqroot" ofType:nil];
        if (bundle) [c insertObject:bundle atIndex:0];
        [c addObjectsFromArray:@[@"/tmp/wqroot", @"/var/tmp/wqroot", @"/var/mobile/wqroot"]];
    }
    for (NSString *p in c) {
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:p]) return p;
    }
    return nil;
}

BOOL MTRootHelperAvailable(void) {
    NSString *p = MTRootHelperPath();
    if (!p.length) return NO;
    struct stat st;
    if (stat(p.fileSystemRepresentation, &st) != 0) return NO;
    return (st.st_mode & S_ISUID) != 0;
}

NSString *MTSystemShellPath(void) {
    static NSString *cached = nil;
    if (cached.length) return cached;
    NSArray *c = @[@"/var/jb/usr/bin/bash", @"/var/jb/bin/bash", @"/var/jb/bin/sh", @"/var/jb/usr/bin/sh",
                   @"/var/jb/usr/bin/dash", @"/var/jb/usr/bin/busybox",
                   @"/bin/bash", @"/bin/sh", @"/usr/bin/bash", @"/usr/bin/sh"];
    for (NSString *p in c) {
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:p]) { cached = p; return p; }
    }
    return @"/bin/sh";
}

NSString *MTSystemToolPath(NSString *name) {
    if (!name.length) return nil;
    NSArray *dirs = @[@"/var/jb/usr/bin", @"/var/jb/usr/local/bin", @"/var/jb/bin",
                      @"/usr/bin", @"/usr/local/bin", @"/bin", @"/usr/sbin", @"/var/jb/usr/sbin", @"/sbin"];
    for (NSString *d in dirs) {
        NSString *p = [d stringByAppendingPathComponent:name];
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:p]) return p;
    }
    return nil;
}

static NSDictionary *MTSpawn(NSArray<NSString *> *argv, NSString *cwd, NSTimeInterval timeout) {
    if (!argv.count) return @{@"status": @(-1), @"output": @"空命令"};
    int pfd[2];
    if (pipe(pfd) != 0) return @{@"status": @(-1), @"output": @"pipe 失败"};

    posix_spawn_file_actions_t fa;
    posix_spawn_file_actions_init(&fa);
    posix_spawn_file_actions_adddup2(&fa, pfd[1], STDOUT_FILENO);
    posix_spawn_file_actions_adddup2(&fa, pfd[1], STDERR_FILENO);
    posix_spawn_file_actions_addclose(&fa, pfd[0]);
    posix_spawn_file_actions_addclose(&fa, pfd[1]);
    // iOS 没有 posix_spawn_file_actions_addchdir_np：工作目录由调用方在命令里 cd
    (void)cwd;

    char *cargv[32] = {0};
    int n = 0;
    for (NSString *a in argv) { if (n < 31) cargv[n++] = (char *)a.UTF8String; }
    cargv[n] = NULL;

    pid_t pid = 0;
    int rc = posix_spawn(&pid, argv[0].fileSystemRepresentation, &fa, NULL, cargv, environ);
    posix_spawn_file_actions_destroy(&fa);
    close(pfd[1]);
    if (rc != 0) {
        close(pfd[0]);
        return @{@"status": @(-1), @"output": [NSString stringWithFormat:@"无法启动 %@ (%d)", argv[0], rc]};
    }

    NSMutableData *out = [NSMutableData data];
    uint8_t buf[4096];
    NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + (timeout > 0 ? timeout : 30);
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
        if (out.length > 4 * 1024 * 1024) break;
    }
    close(pfd[0]);

    int status = -1;
    if (timedOut) kill(pid, SIGKILL);
    waitpid(pid, &status, 0);
    int code = WIFEXITED(status) ? WEXITSTATUS(status) : (timedOut ? 124 : -1);
    NSString *text = [[NSString alloc] initWithData:out encoding:NSUTF8StringEncoding];
    if (!text) text = [[NSString alloc] initWithData:out encoding:NSISOLatin1StringEncoding];
    if (timedOut) text = [text stringByAppendingString:@"\n[超时，已终止]"];
    return @{@"status": @(code), @"output": text ?: @""};
}

NSDictionary *MTShellRun(NSArray<NSString *> *argv, NSString *cwd, NSTimeInterval timeout) {
    return MTSpawn(argv, cwd, timeout);
}

NSDictionary *MTShellRunArgvAsRoot(NSArray<NSString *> *argv, NSString *cwd, NSTimeInterval timeout) {
    NSString *helper = MTRootHelperPath();
    if (!helper.length || !argv.count)
        return @{@"status": @(-1), @"output": @"找不到 mtroothelper（deb 版才有，且需 setuid 位）"};
    NSMutableArray *full = [NSMutableArray arrayWithObject:helper];
    [full addObjectsFromArray:argv];
    return MTSpawn(full, cwd, timeout);
}

NSString *MTRootHelperProbe(void) {
    NSString *helper = MTRootHelperPath();
    if (!helper.length) return @"缺助手";
    NSString *idTool = MTSystemToolPath(@"id") ?: @"/usr/bin/id";
    // id -u 打的是 euid，setuid 位一生效就是 0，完全不能反映 dpkg 看到的真实 uid；必须用 -ru
    NSDictionary *r = MTShellRunArgvAsRoot(@[idTool, @"-ru"], @"/var/mobile", 8);
    NSString *out = [r[@"output"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([r[@"status"] intValue] != 0) return out.length ? out : @"执行失败";
    return out.length ? out : @"无输出";
}

// 非 setuid 时的兜底：sudo -n（免密才成功）或 su -c
NSDictionary *MTShellRunPrivileged(NSArray<NSString *> *argv, NSString *cwd, NSTimeInterval timeout) {
    if (!argv.count) return @{@"status": @(-1), @"output": @"空命令"};
    if (MTRootHelperAvailable()) {
        NSDictionary *r = MTShellRunArgvAsRoot(argv, cwd, timeout);
        if ([r[@"status"] intValue] == 0) return r;
    }
    NSString *sudoPath = MTSystemToolPath(@"sudo");
    if (sudoPath.length) {
        NSMutableArray *full = [NSMutableArray arrayWithObjects:sudoPath, @"-n", nil];
        [full addObjectsFromArray:argv];
        NSDictionary *r = MTShellRun(full, cwd, timeout);
        if ([r[@"status"] intValue] == 0) return r;
    }
    return MTShellRun(argv, cwd, timeout);
}

NSDictionary *MTShellRunAsRoot(NSString *command, NSString *cwd, NSTimeInterval timeout) {
    NSString *helper = MTRootHelperPath();
    if (!helper.length) return @{@"status": @(-1), @"output": @"找不到 mtroothelper（请用 deb 版并确认 /var/jb/usr/bin/mtroothelper 存在）"};
    NSString *sh = MTSystemShellPath();
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:sh])
        return @{@"status": @(-1), @"output": [NSString stringWithFormat:@"设备上没有可用的 shell（试过 /var/jb/usr/bin/bash、/var/jb/bin/sh、/bin/sh 等）"]};
    return MTSpawn(@[helper, sh, @"-c", command], cwd, timeout);
}


NSDictionary *MTShellInstallDeb(NSString *debPath, BOOL forceDeps, NSTimeInterval timeout) {
    if (!debPath.length) return @{@"status": @(-1), @"output": @"空路径"};
    NSString *dpkg = MTSystemToolPath(@"dpkg");
    if (!dpkg.length) return @{@"status": @(-1), @"output": @"找不到 dpkg（试过 /var/jb/usr/bin、/usr/bin 等）"};
    NSString *arg = [debPath stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"];
    // 退出码必须显式带出来
    NSString *cmd = [NSString stringWithFormat:@"'%@' -i %@ '%@'; rc=$?; echo EXIT=$rc; exit $rc",
                     dpkg, (forceDeps ? @"--force-depends" : @""), arg];
    if (MTRootHelperAvailable()) {
        NSDictionary *r = MTShellRunAsRoot(cmd, @"/var/mobile", timeout);
        if ([r[@"status"] intValue] == 0) return r;
        // shell 没成再试 argv 直连（有些设备 shell 环境反而更干净/更脏，双保险）
        NSMutableArray *argv = [NSMutableArray arrayWithObject:dpkg];
        if (forceDeps) [argv addObject:@"--force-depends"];
        [argv addObjectsFromArray:@[@"-i", debPath]];
        NSDictionary *r2 = MTShellRunArgvAsRoot(argv, @"/var/mobile", timeout);
        if ([r2[@"status"] intValue] == 0) return r2;
        NSMutableDictionary *merged = [NSMutableDictionary dictionaryWithDictionary:r];
        merged[@"output"] = [NSString stringWithFormat:@"[root shell]\n%@\n\n[root argv]\n%@",
                             r[@"output"] ?: @"", r2[@"output"] ?: @""];
        merged[@"status"] = r2[@"status"] ?: r[@"status"];
        return merged;
    }
    NSString *sudo = MTSystemToolPath(@"sudo");
    if (sudo.length) {
        NSMutableArray *full = [NSMutableArray arrayWithObjects:sudo, @"-n", dpkg, nil];
        if (forceDeps) [full addObject:@"--force-depends"];
        [full addObjectsFromArray:@[@"-i", debPath]];
        NSDictionary *r = MTShellRun(full, @"/var/mobile", timeout);
        if ([r[@"status"] intValue] == 0) return r;
    }
    NSString *sh = MTSystemShellPath();
    if (sh.length) return MTShellRun(@[sh, @"-c", cmd], @"/var/mobile", timeout);
    return @{@"status": @(-1), @"output": @"没有可用的 shell 也没有 root 助手"};
}
