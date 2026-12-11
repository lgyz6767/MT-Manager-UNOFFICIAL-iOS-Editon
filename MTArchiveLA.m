#import "MTArchiveLA.h"
#import "MTArchive.h"
#include <archive.h>
#include <archive_entry.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <locale.h>
#include <errno.h>
#include <xlocale.h>

// libarchive 转码 UTF-8 名字时走进程 locale。越狱 App 进程 locale 常是 "C"，
// 转换失败会给出 NULL/损坏的名字（Fila 的 ArchiveReader 就专门用 uselocale 包住每个调用）。
static locale_t MTLAUTF8Locale(void) {
    static locale_t loc = (locale_t)0;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const char *names[3] = { "UTF-8", "en_US.UTF-8", "C.UTF-8" };
        for (int i = 0; i < 3; i++) {
            loc = newlocale(LC_CTYPE_MASK, names[i], NULL);
            if (loc) break;
        }
        if (!loc) loc = (locale_t)0;
    });
    return loc;
}

static const size_t kMTLABlock = 64 * 1024;

// 全局口令：加密 zip/7z/rar 解不开时由 UI 弹窗写入，下一次打开压缩包时生效
static NSString *gMTLAPassphrase = nil;
void MTLASetPassphrase(NSString *pw) { gMTLAPassphrase = [pw copy]; }
NSString *MTLAGetPassphrase(void) { return gMTLAPassphrase; }

/// 打开压缩包并返回 fd（libarchive 的 open_fd 不接管 fd，调用方负责 close）
static struct archive *MTLAOpen(NSString *path, int *outFD) {
    if (!path.length) return NULL;
    int fd = open(path.fileSystemRepresentation, O_RDONLY);
    if (fd < 0) return NULL;
    struct archive *a = archive_read_new();
    if (!a) { close(fd); return NULL; }
    archive_read_support_filter_all(a);
    archive_read_support_format_all(a);
    // raw 不在 format_all 里；它排最后，真正的格式总是先命中
    archive_read_support_format_raw(a);
    if (gMTLAPassphrase.length) archive_read_add_passphrase(a, gMTLAPassphrase.UTF8String);
    locale_t loc = MTLAUTF8Locale();
    locale_t prev = (locale_t)0;
    if (loc) prev = uselocale(loc);
    int r = archive_read_open_fd(a, fd, kMTLABlock);
    if (loc) uselocale(prev);
    if (r != ARCHIVE_OK) {
        archive_read_free(a);
        close(fd);
        return NULL;
    }
    if (outFD) *outFD = fd;
    return a;
}

static void MTLAFinish(struct archive *a, int fd) {
    archive_read_free(a);
    if (fd >= 0) close(fd);
}

/// 条目名：优先 libarchive 自己的 UTF-8 转换，失败再用原始字节按
/// UTF-8 → GB18030 → Latin1 逐级解（中文 zip 常见 GBK 名）
static NSString *MTLAName(struct archive_entry *e) {
    const char *u = archive_entry_pathname_utf8(e);
    if (u && *u) {
        NSString *s = [NSString stringWithUTF8String:u];
        if (s.length) return s;
    }
    const char *raw = archive_entry_pathname(e);
    if (!raw || !*raw) return @"";
    NSString *s = [NSString stringWithUTF8String:raw];
    if (s.length) return s;
    NSStringEncoding gb = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000);
    s = [[NSString alloc] initWithBytes:raw length:strlen(raw) encoding:gb];
    if (s.length) return s;
    s = [[NSString alloc] initWithBytes:raw length:strlen(raw) encoding:NSISOLatin1StringEncoding];
    return s ?: @"";
}

static BOOL MTLASafeName(NSString *name) {
    if (!name.length) return NO;
    if ([name isAbsolutePath]) return NO;
    if ([name containsString:@".."]) return NO;
    return YES;
}


// 完整性测试：逐条目读一遍，libarchive 会顺带校验 CRC；返回问题条目列表
NSArray<NSString *> *MTLATestArchive(NSString *path, NSUInteger *entryCount) {
    NSMutableArray<NSString *> *issues = [NSMutableArray array];
    if (entryCount) *entryCount = 0;
    if (!path.length) return issues;
    int fd = -1;
    struct archive *a = MTLAOpen(path, &fd);
    if (!a) { [issues addObject:@"无法打开压缩包（格式不支持或文件损坏）"]; return issues; }
    struct archive_entry *e = NULL;
    locale_t loc = MTLAUTF8Locale();
    locale_t prev = (locale_t)0;
    if (loc) prev = uselocale(loc);
    char *buf = malloc(kMTLABlock);
    while (archive_read_next_header(a, &e) == ARCHIVE_OK) {
        NSString *name = MTLAName(e);
        if (entryCount) (*entryCount)++;
        ssize_t n;
        while ((n = archive_read_data(a, buf, kMTLABlock)) > 0) { }
        if (n < 0) {
            const char *err = archive_error_string(a);
            NSString *msg = [NSString stringWithFormat:@"%@：%@", name.length ? name : @"?", err ? @(err) : @"数据损坏"];
            if (issues.count < 12) [issues addObject:msg];
        }
    }
    free(buf);
    if (loc) uselocale(prev);
    int r = archive_errno(a);
    const char *tail = archive_error_string(a);
    if (tail && *tail && issues.count == 0) [issues addObject:@(tail)];
    MTLAFinish(a, fd);
    (void)r;
    return issues;
}

BOOL MTLAIsArchive(NSString *path) {
    if (!path.length) return NO;
    int fd = -1;
    struct archive *a = MTLAOpen(path, &fd);
    if (!a) return NO;
    struct archive_entry *e = NULL;
    locale_t loc = MTLAUTF8Locale();
    locale_t prev = (locale_t)0;
    if (loc) prev = uselocale(loc);
    int r = archive_read_next_header(a, &e);
    if (loc) uselocale(prev);
    BOOL ok = (r == ARCHIVE_OK);
    // 只有压缩过滤器产生的 raw 才算压缩包；裸文件被 raw 认领时不算（同 Fila）
    if (ok && archive_format(a) == ARCHIVE_FORMAT_RAW && archive_filter_count(a) <= 1) ok = NO;
    MTLAFinish(a, fd);
    return ok;
}

NSArray<NSDictionary *> *MTLAListEntries(NSString *path) {
    NSMutableArray *out = [NSMutableArray array];
    if (!path.length) return out;
    int fd = -1;
    struct archive *a = MTLAOpen(path, &fd);
    if (!a) return out;
    struct archive_entry *e = NULL;
    int r;
    locale_t loc = MTLAUTF8Locale();
    locale_t prev = (locale_t)0;
    if (loc) prev = uselocale(loc);
    while ((r = archive_read_next_header(a, &e)) == ARCHIVE_OK) {
        if (archive_format(a) == ARCHIVE_FORMAT_RAW && archive_filter_count(a) <= 1) break;
        NSString *name = MTLAName(e);
        if (!name.length) { archive_read_data_skip(a); continue; }
        BOOL isDir = (archive_entry_filetype(e) == AE_IFDIR) || [name hasSuffix:@"/"];
        time_t mt = archive_entry_mtime(e);
        [out addObject:@{ @"name": name,
                          @"size": @((double)archive_entry_size(e)),
                          @"isDir": @(isDir),
                          @"mtime": [NSDate dateWithTimeIntervalSince1970:mt] }];
        archive_read_data_skip(a);
    }
    if (loc) uselocale(prev);
    MTLAFinish(a, fd);
    return out;
}

NSData *MTLAReadEntryAt(NSString *path, NSString *innerPath) {
    if (!path.length || !innerPath.length) return nil;
    int fd = -1;
    struct archive *a = MTLAOpen(path, &fd);
    if (!a) return nil;
    struct archive_entry *e = NULL;
    NSData *result = nil;
    NSString *want = innerPath;
    while ([want hasPrefix:@"./"]) want = [want substringFromIndex:2];
    locale_t loc = MTLAUTF8Locale();
    locale_t prev = (locale_t)0;
    if (loc) prev = uselocale(loc);
    int r;
    while ((r = archive_read_next_header(a, &e)) == ARCHIVE_OK) {
        NSString *name = MTLAName(e);
        while (name.length && [name hasPrefix:@"./"]) name = [name substringFromIndex:2];
        if (![name isEqualToString:want]) { archive_read_data_skip(a); continue; }
        if (archive_entry_filetype(e) == AE_IFDIR) break;
        NSMutableData *buf = [NSMutableData data];
        const void *block = NULL;
        size_t size = 0;
        off_t off = 0;
        int dr;
        while ((dr = archive_read_data_block(a, &block, &size, &off)) == ARCHIVE_OK) {
            if (block && size) [buf appendBytes:block length:size];
        }
        if (dr == ARCHIVE_EOF) result = buf;
        break;
    }
    if (loc) uselocale(prev);
    MTLAFinish(a, fd);
    return result;
}

BOOL MTLAExtractAll(NSString *path, NSString *destDir, NSError **err) {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm createDirectoryAtPath:destDir withIntermediateDirectories:YES attributes:nil error:err]) return NO;
    int fd = -1;
    struct archive *a = MTLAOpen(path, &fd);
    if (!a) {
        if (err) *err = [NSError errorWithDomain:@"MTArchiveLA" code:-1
                                         userInfo:@{NSLocalizedDescriptionKey: @"无法打开压缩包（格式不支持或已加密）"}];
        return NO;
    }
    struct archive_entry *e = NULL;
    BOOL ok = YES;
    int r = ARCHIVE_OK;
    NSUInteger done = 0;
    locale_t loc = MTLAUTF8Locale();
    locale_t prev = (locale_t)0;
    if (loc) prev = uselocale(loc);
    while ((r = archive_read_next_header(a, &e)) == ARCHIVE_OK) {
        NSString *name = MTLAName(e);
        while (name.length && [name hasPrefix:@"./"]) name = [name substringFromIndex:2];
        if (!MTLASafeName(name)) { archive_read_data_skip(a); continue; }
        NSString *full = [destDir stringByAppendingPathComponent:name];
        if (archive_entry_filetype(e) == AE_IFDIR || [name hasSuffix:@"/"]) {
            [fm createDirectoryAtPath:full withIntermediateDirectories:YES attributes:nil error:NULL];
            archive_read_data_skip(a);
            continue;
        }
        [fm createDirectoryAtPath:full.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
        NSMutableData *buf = [NSMutableData data];
        const void *block = NULL;
        size_t size = 0;
        off_t off = 0;
        int dr;
        while ((dr = archive_read_data_block(a, &block, &size, &off)) == ARCHIVE_OK) {
            if (block && size) [buf appendBytes:block length:size];
        }
        if (dr != ARCHIVE_EOF) { ok = NO; break; }
        if (![buf writeToFile:full options:NSDataWritingAtomic error:err]) { ok = NO; break; }
        done++;
        if (MTArchiveProgressEntryHook) MTArchiveProgressEntryHook(done, name);
    }
    if (loc) uselocale(prev);
    if (ok && r != ARCHIVE_EOF && r != ARCHIVE_OK) {
        ok = NO;
        if (err) *err = [NSError errorWithDomain:@"MTArchiveLA" code:-2
                                         userInfo:@{NSLocalizedDescriptionKey: @"解压中断（数据损坏或密码保护）"}];
    }
    MTLAFinish(a, fd);
    return ok;
}

NSString *MTLADebugInfo(NSString *path) {
    int fd = -1;
    struct archive *a = MTLAOpen(path, &fd);
    if (!a) return [NSString stringWithFormat:@"打不开 errno=%d", errno];
    struct archive_entry *e = NULL;
    NSMutableArray *names = [NSMutableArray array];
    int r = ARCHIVE_OK;
    while ((r = archive_read_next_header(a, &e)) == ARCHIVE_OK && names.count < 8) {
        NSString *n = MTLAName(e);
        const char *raw = archive_entry_pathname(e);
        [names addObject:[NSString stringWithFormat:@"%@(%luB)", n.length ? n : @"<空>", (unsigned long)(raw ? strlen(raw) : 0)]];
        archive_read_data_skip(a);
    }
    const char *fn = archive_format_name(a);
    const char *es = archive_error_string(a);
    NSString *out = [NSString stringWithFormat:@"format=%@ r=%d\nerr=%@\n前几条=%@",
                     fn ? [NSString stringWithUTF8String:fn] : @"(null)", r,
                     es ? [NSString stringWithUTF8String:es] : @"(null)",
                     [names componentsJoinedByString:@", "]];
    MTLAFinish(a, fd);
    return out;
}
