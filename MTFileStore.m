#import "MTFileTypes.h"
#import "MTFileStore.h"
#import "MTRootFS.h"
#import <CommonCrypto/CommonDigest.h>
#import "MTWQAccess.h"
#import "MTExtV2.h"
#import "MTJBPath.h"
#import <Foundation/Foundation.h>
#import <spawn.h>
#import <sys/wait.h>
#import <unistd.h>
#include <sys/stat.h>

@implementation MTFileStore

#pragma mark - 压缩包（unzip/zip/unrar/dpkg-deb 外部工具，rootless 优先 /var/jb/usr/bin）

static NSString *LGToolPath(NSString *name) {
    NSArray *cands = @[
        [NSString stringWithFormat:@"%@/usr/bin/%@", MTJBRoot(), name],
        [NSString stringWithFormat:@"/usr/bin/%@", name],
        [NSString stringWithFormat:@"%@/usr/bin/%@", MTJBRoot(), name],
    ];
    for (NSString *c in cands) if ([[NSFileManager defaultManager] isExecutableFileAtPath:c]) return c;
    return name;   // 交给 NSTask 用 PATH 找
}

extern char **environ;

// iOS 无 NSTask：fork + chdir + execv 执行外部工具（unzip/zip/unrar/dpkg-deb，filza 同思路）
static NSString *LGRunToolInDir(NSString *path, NSArray<NSString *> *args, NSString *cwd) {
    int outP[2], errP[2];
    if (pipe(outP) != 0 || pipe(errP) != 0) return @"";
    NSMutableArray *all = [NSMutableArray arrayWithObject:path];
    [all addObjectsFromArray:args];
    char **cargv = calloc(all.count + 1, sizeof(char *));
    if (!cargv) return @"";
    for (NSUInteger i = 0; i < all.count; i++) cargv[i] = (char *)[all[i] UTF8String];
    cargv[all.count] = NULL;

    pid_t pid = fork();
    if (pid == 0) {
        // 子进程：只调用 async-signal-safe 函数
        if (cwd.length) chdir(cwd.UTF8String);
        dup2(outP[1], STDOUT_FILENO);
        dup2(errP[1], STDERR_FILENO);
        execv(path.UTF8String, cargv);
        _exit(127);
    }
    free(cargv);
    close(outP[1]); close(errP[1]);
    if (pid < 0) {
        close(outP[0]); close(errP[0]);
        return [NSString stringWithFormat:@"缺少工具: %@", path.lastPathComponent];
    }
    int status = 0;
    waitpid(pid, &status, 0);
    NSMutableData *outData = [NSMutableData data];
    char buf[4096];
    ssize_t n;
    while ((n = read(outP[0], buf, sizeof(buf))) > 0) [outData appendBytes:buf length:n];
    close(outP[0]);
    NSMutableData *errData = [NSMutableData data];
    while ((n = read(errP[0], buf, sizeof(buf))) > 0) [errData appendBytes:buf length:n];
    close(errP[0]);
    NSString *s = [[NSString alloc] initWithData:outData encoding:NSUTF8StringEncoding];
    if (!s.length) s = [[NSString alloc] initWithData:errData encoding:NSUTF8StringEncoding];
    return s ?: @"";
}

static NSString *LGRunTool(NSString *path, NSArray<NSString *> *args) {
    return LGRunToolInDir(path, args, nil);
}

+ (BOOL)isArchivePath:(NSString *)path {
    NSString *ext = path.pathExtension.lowercaseString;
    return [@[@"zip", @"rar", @"deb", @"7z", @"tar", @"gz", @"bz2", @"xz"] containsObject:ext];
}

+ (NSArray<NSString *> *)archiveListingAtPath:(NSString *)path error:(NSError **)err {
    NSString *ext = path.pathExtension.lowercaseString;
    NSString *out;
    if ([ext isEqualToString:@"deb"]) {
        out = LGRunTool(LGToolPath(@"dpkg-deb"), @[@"-c", path]);
    } else if ([ext isEqualToString:@"rar"]) {
        out = LGRunTool(LGToolPath(@"unrar"), @[@"l", path]);
    } else if ([ext isEqualToString:@"7z"]) {
        out = LGRunTool(LGToolPath(@"7z"), @[@"l", path]);
    } else if ([ext isEqualToString:@"tar"] || [ext isEqualToString:@"gz"] || [ext isEqualToString:@"bz2"] || [ext isEqualToString:@"xz"]) {
        out = LGRunTool(LGToolPath(@"tar"), @[@"-tf", path]);
    } else {
        out = LGRunTool(LGToolPath(@"unzip"), @[@"-l", path]);
    }
    if (!out.length) { if (err) *err = [NSError errorWithDomain:@"MTStore" code:1 userInfo:@{NSLocalizedDescriptionKey: @"无法读取压缩包"}]; return nil; }
    NSMutableArray *lines = [NSMutableArray array];
    for (NSString *l in [out componentsSeparatedByString:@"\n"]) {
        NSString *t = [l stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (t.length && ![t hasPrefix:@"Archive:"] && ![t hasPrefix:@"Length"] && ![t hasPrefix:@"------"])
            [lines addObject:l];
    }
    return lines;
}

+ (BOOL)extractArchiveAtPath:(NSString *)path toDirectory:(NSString *)dir error:(NSError **)err {
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *ext = path.pathExtension.lowercaseString;
    NSString *out;
    if ([ext isEqualToString:@"deb"]) {
        out = LGRunTool(LGToolPath(@"dpkg-deb"), @[@"-x", path, dir]);
    } else if ([ext isEqualToString:@"rar"]) {
        out = LGRunTool(LGToolPath(@"unrar"), @[@"x", @"-o+", path, dir]);
    } else if ([ext isEqualToString:@"7z"]) {
        out = LGRunTool(LGToolPath(@"7z"), @[@"x", @"-y", [@"-o" stringByAppendingString:dir], path]);
    } else if ([ext isEqualToString:@"tar"] || [ext isEqualToString:@"gz"] || [ext isEqualToString:@"bz2"] || [ext isEqualToString:@"xz"]) {
        out = LGRunTool(LGToolPath(@"tar"), @[@"-xf", path, @"-C", dir]);
    } else if ([ext isEqualToString:@"zip"]) {
        NSError *zipErr = nil;
        if ([MTExtV2Store extractZip:path toDirectory:dir error:&zipErr]) return YES;   // 内置解压，不依赖外部 unzip
        out = LGRunTool(LGToolPath(@"unzip"), @[@"-o", path, @"-d", dir]);
    } else {
        out = LGRunTool(LGToolPath(@"unzip"), @[@"-o", path, @"-d", dir]);
    }
    if ([out containsString:@"command not found"] || [out hasPrefix:@"缺少工具"]) {
        if (err) *err = [NSError errorWithDomain:@"MTStore" code:2 userInfo:@{NSLocalizedDescriptionKey: out}];
        return NO;
    }
    return YES;
}

+ (BOOL)createZipAtPath:(NSString *)zipPath fromItem:(NSString *)item error:(NSError **)err {
    NSString *dir = item.stringByDeletingLastPathComponent;
    NSString *base = item.lastPathComponent;
    NSString *out = LGRunToolInDir(LGToolPath(@"zip"), @[@"-r", @"-q", zipPath, base], dir);
    if ([out containsString:@"command not found"] || [out hasPrefix:@"缺少工具"]) {
        if (err) *err = [NSError errorWithDomain:@"MTStore" code:3 userInfo:@{NSLocalizedDescriptionKey: out}];
        return NO;
    }
    return [[NSFileManager defaultManager] fileExistsAtPath:zipPath];
}

+ (NSArray<MTFileItem *> *)contentsOfDirectory:(NSString *)dir error:(NSError **)err {
    NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:err];
    if (!names && [MTRootFS available]) {
        // root 专属目录（0700）mobile 读不了 → 走 root 服务列目录
        names = [MTRootFS namesInDirectory:dir error:err];
    }
    if (!names) {
        // 被沙盒拒绝时按 worse_query 申请一次访问授权再试（WQ 变体）
        if (MTWQGrant(dir)) {
            if (err) *err = nil;
            names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:err];
        }
        if (!names) {
            // iOS 26/27 的 worse_query 拿不到容器父目录（Data/Application、Shared/AppGroup 等）的访问权，
            // WQ Files 的做法是从 LaunchServices 拿具体容器路径；这里同理，合成一层子目录供导航
            NSArray<NSString *> *virt = MTWQContainerChildren(dir);
            if (virt.count) {
                if (err) *err = nil;
                NSMutableArray<MTFileItem *> *out = [NSMutableArray arrayWithCapacity:virt.count];
                for (NSString *p in virt) {
                    MTFileItem *it = [MTFileItem new];
                    it.path = p;
                    it.name = p.lastPathComponent;
                    it.isDirectory = YES;
                    it.type = MTFileTypeFolder;
                    NSDictionary *at = [[NSFileManager defaultManager] attributesOfItemAtPath:p error:NULL];
                    it.modDate = at.fileModificationDate;
                    [out addObject:it];
                }
                return out;
            }
            return nil;
        }
    }
    NSMutableArray *items = [NSMutableArray arrayWithCapacity:names.count];
    for (NSString *name in names) {
        NSString *path = [dir stringByAppendingPathComponent:name];
        // iCloud 未下载的文件在这里是隐藏占位：.foo.txt.icloud → foo.txt
        if ([name hasPrefix:@"."] && [name hasSuffix:@".icloud"]) {
            NSString *real = [name substringWithRange:NSMakeRange(1, name.length - 1 - @".icloud".length)];
            if (real.length) {
                MTFileItem *it = [MTFileItem itemWithPath:path];
                it.name = real;
                it.cloudOnly = YES;
                it.size = 0;
                it.isDirectory = NO;
                it.type = [MTFileStore typeForPath:real isDirectory:NO];
                [items addObject:it];
            }
            continue;
        }
        if ([name hasPrefix:@"."]) continue; // 其它隐藏文件仍然过滤
        MTFileItem *item = [MTFileItem itemWithPath:path];
        if (item) [items addObject:item];
    }
    // 文件夹在前，名称排序
    [items sortUsingComparator:^NSComparisonResult(MTFileItem *a, MTFileItem *b) {
        if (a.isDirectory != b.isDirectory) return a.isDirectory ? NSOrderedAscending : NSOrderedDescending;
        return [a.name localizedStandardCompare:b.name];
    }];
    return items;
}

// iCloud 未下载条目：请求系统下载（实验性），返回是否真的落盘
+ (NSString *)hexDigestOfData:(NSData *)data algorithm:(NSString *)alg {
    if (!data) return nil;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    NSUInteger len = 0;
    if ([alg isEqualToString:@"md5"]) { CC_MD5(data.bytes, (CC_LONG)data.length, digest); len = CC_MD5_DIGEST_LENGTH; }
    else if ([alg isEqualToString:@"sha1"]) { CC_SHA1(data.bytes, (CC_LONG)data.length, digest); len = CC_SHA1_DIGEST_LENGTH; }
    else { CC_SHA256(data.bytes, (CC_LONG)data.length, digest); len = CC_SHA256_DIGEST_LENGTH; }
    NSMutableString *out = [NSMutableString string];
    for (NSUInteger i = 0; i < len; i++) [out appendFormat:@"%02x", digest[i]];
    return out;
}

+ (BOOL)downloadCloudItem:(MTFileItem *)item timeout:(NSTimeInterval)timeout error:(NSError **)err {
    NSString *dir = item.path.stringByDeletingLastPathComponent;
    // 占位是 .name.icloud，真实文件是同目录下的 name（或 name 的 iCloud 版本）
    NSString *target = [dir stringByAppendingPathComponent:item.name];
    NSURL *url = [NSURL fileURLWithPath:target];
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:target]) return YES;
    NSError *e = nil;
    if (![fm startDownloadingUbiquitousItemAtURL:url error:&e]) {
        // 占位路径本身试一次（有些系统只认占位 URL）
        e = nil;
        if (![fm startDownloadingUbiquitousItemAtURL:[NSURL fileURLWithPath:item.path] error:&e]) {
            if (err) *err = e ?: [NSError errorWithDomain:@"MTCloud" code:1
                userInfo:@{NSLocalizedDescriptionKey: @"系统拒绝了这个下载请求"}];
            return NO;
        }
    }
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout > 0 ? timeout : 20];
    while ([deadline timeIntervalSinceNow] > 0) {
        if ([fm fileExistsAtPath:target]) return YES;
        // 占位消失也算开始落盘
        if (![fm fileExistsAtPath:item.path]) { usleep(300 * 1000); if ([fm fileExistsAtPath:target]) return YES; }
        usleep(300 * 1000);
    }
    if (err) *err = [NSError errorWithDomain:@"MTCloud" code:2
        userInfo:@{NSLocalizedDescriptionKey: @"等待下载超时"}];
    return NO;
}

+ (BOOL)isDirectoryAtPath:(NSString *)path {
    BOOL isDir = NO;
    [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isDir];
    return isDir;
}

+ (BOOL)isReadableAtPath:(NSString *)path {
    return [[NSFileManager defaultManager] isReadableFileAtPath:path];
}

+ (BOOL)isWritableAtPath:(NSString *)path {
    if ([[NSFileManager defaultManager] isWritableFileAtPath:path]) return YES;
    // 以 mobile 身份不可写，但有 root 服务（deb 版）时实际可写
    return [MTRootFS available];
}

+ (BOOL)createDirectoryAtPath:(NSString *)path error:(NSError **)err {
    NSError *localErr = nil;
    if ([[NSFileManager defaultManager] createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:&localErr]) return YES;
    // 权限不够（父目录属 root）→ 交给 root 服务
    if ([MTRootFS available] && [MTRootFS createDirectoryAtPath:path error:err]) { if (err) *err = nil; return YES; }
    if (err) *err = localErr;
    return NO;
}

// 自己的东西但权限位只读（444/555，常见于 zip 解出）→ 补上用户写位
static void MTTryOwnerWrite(NSString *path) {
    struct stat st;
    if (lstat(path.UTF8String, &st) != 0) return;
    if (st.st_uid != geteuid()) return;                 // 不是当前用户，chmod 也无效
    if (S_ISDIR(st.st_mode)) {
        for (NSString *c in [NSFileManager.defaultManager contentsOfDirectoryAtPath:path error:NULL] ?: @[])
            MTTryOwnerWrite([path stringByAppendingPathComponent:c]);
    }
    if ((st.st_mode & S_IWUSR) == 0) chmod(path.UTF8String, (st.st_mode & 07777) | S_IWUSR);
}

+ (BOOL)deleteItemAtPath:(NSString *)path error:(NSError **)err {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *firstErr = nil;
    if ([fm removeItemAtPath:path error:&firstErr]) return YES;
    // 第一次因只读权限失败 → 补写位后重试一次（仅限属主是自己的文件）
    if (firstErr && (firstErr.code == NSFileWriteNoPermissionError || firstErr.code == NSFileReadNoPermissionError)) {
        NSString *parent = path.stringByDeletingLastPathComponent;
        MTTryOwnerWrite(parent);        // 父目录只读会让删除失败
        MTTryOwnerWrite(path);
        NSError *retryErr = nil;
        if ([fm removeItemAtPath:path error:&retryErr]) return YES;
        if ([MTRootFS available] && [MTRootFS deleteItemAtPath:path error:NULL]) return YES;
        if (err) {
            NSString *why = access(parent.UTF8String, W_OK) != 0
                ? ([MTRootFS available] ? @"删除失败（root 服务执行失败，检查 mtrootd 是否在运行）"
                                        : @"没有写入权限：该位置属于系统用户，且 root 服务不可用（TrollStore / 沙盒版只以 mobile 运行）")
                : (retryErr.localizedDescription ?: @"删除失败");
            *err = [NSError errorWithDomain:@"MTStore" code:3
                                   userInfo:@{NSLocalizedDescriptionKey: why}];
        }
        return NO;
    }
    if (err) *err = firstErr;
    return NO;
}

+ (BOOL)isReadOnlyPath:(NSString *)path {
    if (!path.length) return NO;
    if ([MTRootFS available]) return NO;   // 有 root 服务，root 文件和目录都能改
    BOOL isDir = NO;
    BOOL exists = [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isDir];
    if (exists && isDir) {
        return access(path.fileSystemRepresentation, W_OK) != 0;
    }
    // 文件：自己可写（改内容），或父目录可写（能删/改名），都算可操作，不加锁
    if (access(path.fileSystemRepresentation, W_OK) == 0) return NO;
    NSString *parent = path.stringByDeletingLastPathComponent;
    if (parent.length && access(parent.fileSystemRepresentation, W_OK) == 0) return NO;
    return YES;
}

+ (BOOL)renameItemAtPath:(NSString *)path toName:(NSString *)newName error:(NSError **)err {
    if ([newName length] == 0) return NO;
    NSString *dst = [[path stringByDeletingLastPathComponent] stringByAppendingPathComponent:newName];
    if ([dst isEqualToString:path]) return YES;
    NSError *localErr = nil;
    if ([[NSFileManager defaultManager] moveItemAtPath:path toPath:dst error:&localErr]) return YES;
    if ([MTRootFS available] && [MTRootFS renameItemAtPath:path toPath:dst error:err]) { if (err) *err = nil; return YES; }
    if (err) *err = localErr;
    return NO;
}

+ (BOOL)copyItemAtPath:(NSString *)src toPath:(NSString *)dst error:(NSError **)err {
    NSError *localErr = nil;
    if ([[NSFileManager defaultManager] copyItemAtPath:src toPath:dst error:&localErr]) return YES;
    // 源不可读或目标是 root 目录 → root 服务
    if ([MTRootFS available] && [MTRootFS copyItemAtPath:src toPath:dst error:err]) { if (err) *err = nil; return YES; }
    if (err) *err = localErr;
    return NO;
}

+ (BOOL)moveItemAtPath:(NSString *)src toPath:(NSString *)dst error:(NSError **)err {
    NSError *localErr = nil;
    if ([[NSFileManager defaultManager] moveItemAtPath:src toPath:dst error:&localErr]) return YES;
    if ([MTRootFS available]) {
        if ([MTRootFS renameItemAtPath:src toPath:dst error:err]) { if (err) *err = nil; return YES; }
        if ([MTRootFS copyItemAtPath:src toPath:dst error:err] && [MTRootFS deleteItemAtPath:src error:NULL]) {
            if (err) *err = nil;
            return YES;
        }
    }
    if (err) *err = localErr;
    return NO;
}

+ (NSString *)uniqueDestinationPathForSource:(NSString *)src inDirectory:(NSString *)dstDir {
    NSString *base = [src lastPathComponent];
    NSString *candidate = [dstDir stringByAppendingPathComponent:base];
    if (![[NSFileManager defaultManager] fileExistsAtPath:candidate]) return candidate;
    NSString *ext = [base pathExtension];
    NSString *stem = [base stringByDeletingPathExtension];
    for (int i = 1; i < 10000; i++) {
        NSString *name = ext.length ? [NSString stringWithFormat:@"%@(%d).%@", stem, i, ext]
                                    : [NSString stringWithFormat:@"%@(%d)", stem, i];
        candidate = [dstDir stringByAppendingPathComponent:name];
        if (![[NSFileManager defaultManager] fileExistsAtPath:candidate]) return candidate;
    }
    return [dstDir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@", base, [NSUUID UUID].UUIDString]];
}

+ (NSString *)stringWithFileSize:(long long)size {
    static const char *units[] = {"B", "KB", "MB", "GB", "TB"};
    double v = (double)size;
    int i = 0;
    while (v >= 1024 && i < 4) { v /= 1024; i++; }
    if (i == 0) return [NSString stringWithFormat:@"%.0f B", v];
    return [NSString stringWithFormat:@"%.1f %s", v, units[i]];
}

+ (MTFileType)typeForPath:(NSString *)path isDirectory:(BOOL)isDir {
    if (isDir) return MTFileTypeFolder;
    NSString *ext = [path pathExtension].lowercaseString;
    if ([@[@"txt",@"log",@"md",@"json",@"xml",@"html",@"css",@"js",@"m",@"mm",@"h",@"c",@"cpp",@"sh",@"conf",@"cfg",@"yml",@"yaml",@"ini",@"strings",@"rc",@"entitlements"] containsObject:ext])
        return MTFileTypeText;
    if ([ext isEqualToString:@"plist"]) return MTFileTypePlist;   // 独立判断：否则被文本抢先，UTF-16 plist 会乱码
    if ([@[@"png",@"jpg",@"jpeg",@"gif",@"webp",@"bmp",@"heic",@"tiff"] containsObject:ext]) return MTFileTypeImage;
    if ([@[@"mp3",@"m4a",@"wav",@"aac",@"caf",@"flac"] containsObject:ext]) return MTFileTypeAudio;
    if ([@[@"mp4",@"mov",@"m4v",@"avi",@"mkv"] containsObject:ext]) return MTFileTypeVideo;
    if ([@[@"zip",@"rar",@"7z",@"tar",@"gz",@"bz2",@"xz",@"deb",@"ipa",@"tipa"] containsObject:ext]) return MTFileTypeArchive;
    if ([@[@"dylib",@"bin",@"exe",@"o"] containsObject:ext]) return MTFileTypeExecutable;
    return MTFileTypeOther;
}

+ (NSComparisonResult)compareName:(MTFileItem *)a b:(MTFileItem *)b {
    if (a.isDirectory != b.isDirectory) return a.isDirectory ? NSOrderedAscending : NSOrderedDescending;
    return [a.name localizedStandardCompare:b.name];
}

@end
