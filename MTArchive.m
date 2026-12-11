#import "MTArchive.h"
#import <UIKit/UIKit.h>
#import "MTArchiveLA.h"
#import "MTFileStore.h"
#import "MTExtV2.h"
#include "7z.h"
#include "7zFile.h"
#include "Alloc.h"
#include "7zCrc.h"

MTArchiveProgressEntryBlock MTArchiveProgressEntryHook = nil;

void MTArchiveSetPassphrase(NSString *pw) { MTLASetPassphrase(pw); }
NSString *MTArchivePassphrase(void) { return MTLAGetPassphrase(); }

NSString *MTArchiveTestArchive(NSString *path) {
    NSUInteger n = 0;
    NSArray *issues = MTLATestArchive(path, &n);
    if (!issues.count) return [NSString stringWithFormat:@"测试通过：%lu 个条目，CRC 全部正确", (unsigned long)n];
    NSMutableString *s = [NSMutableString stringWithFormat:@"发现 %lu 处问题（共 %lu 个条目）\n", (unsigned long)issues.count, (unsigned long)n];
    for (NSString *i in issues) [s appendFormat:@"· %@\n", i];
    if ([s containsString:@"assphrase"] || [s containsString:@"assword"]) [s appendString:@"\n提示：这是加密压缩包，请用「带密码解压」先输入口令。"];
    return s;
}

static const size_t kMT7zLookBuf = (size_t)1 << 18;

static int MT7zBegin(NSString *path, CFileInStream *fs, CLookToRead2 *look, CSzArEx *db) {
    CrcGenerateTable();
    SzArEx_Init(db);
    if (InFile_Open(&fs->file, path.fileSystemRepresentation) != 0) return SZ_ERROR_NO_ARCHIVE;
    FileInStream_CreateVTable(fs);
    fs->wres = 0;
    LookToRead2_CreateVTable(look, False);
    look->buf = (Byte *)ISzAlloc_Alloc(&g_Alloc, kMT7zLookBuf);
    if (!look->buf) return SZ_ERROR_MEM;
    look->bufSize = kMT7zLookBuf;
    look->realStream = &fs->vt;
    LookToRead2_INIT(look);
    return (int)SzArEx_Open(db, &look->vt, &g_Alloc, &g_Alloc);
}

static void MT7zEnd(CSzArEx *db, CFileInStream *fs, CLookToRead2 *look) {
    SzArEx_Free(db, &g_Alloc);
    if (look->buf) ISzAlloc_Free(&g_Alloc, look->buf);
    look->buf = NULL;
    File_Close(&fs->file);
}

static NSString *MT7zNameAt(const CSzArEx *db, UInt32 i, UInt16 **tmp, size_t *tmpSize) {
    size_t len = SzArEx_GetFileNameUtf16(db, i, NULL);
    if (len < 2) return nil;
    if (len > *tmpSize) {
        if (*tmp) ISzAlloc_Free(&g_Alloc, *tmp);
        *tmpSize = len;
        *tmp = (UInt16 *)ISzAlloc_Alloc(&g_Alloc, tmpSize[0] * sizeof(UInt16));
        if (!*tmp) return nil;
    }
    SzArEx_GetFileNameUtf16(db, i, *tmp);
    return [[NSString alloc] initWithCharacters:(const unichar *)*tmp length:len - 1];
}

BOOL MT7zIsArchive(NSString *path) {
    if (!path.length) return NO;
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!fh) return NO;
    NSData *head = [fh readDataOfLength:6];
    [fh closeFile];
    if (head.length < 6) return NO;
    const uint8_t *b = head.bytes;
    return b[0] == 0x37 && b[1] == 0x7A && b[2] == 0xBC && b[3] == 0xAF && b[4] == 0x27 && b[5] == 0x1C;
}

NSArray<NSDictionary *> *MT7zListEntries(NSString *path) {
    NSMutableArray *out = [NSMutableArray array];
    if (!path.length) return out;
    CFileInStream fs; CLookToRead2 look; CSzArEx db;
    if (MT7zBegin(path, &fs, &look, &db) != SZ_OK) { MT7zEnd(&db, &fs, &look); return out; }
    UInt16 *tmp = NULL; size_t tmpSize = 0;
    for (UInt32 i = 0; i < db.NumFiles; i++) {
        NSString *name = MT7zNameAt(&db, i, &tmp, &tmpSize);
        if (!name.length) continue;
        [out addObject:@{ @"name": name,
                          @"size": @((double)SzArEx_GetFileSize(&db, i)),
                          @"isDir": @(SzArEx_IsDir(&db, i) != 0) }];
    }
    if (tmp) ISzAlloc_Free(&g_Alloc, tmp);
    MT7zEnd(&db, &fs, &look);
    return out;
}

NSData *MT7zReadEntryAt(NSString *path, NSString *innerPath) {
    if (!path.length || !innerPath.length) return nil;
    CFileInStream fs; CLookToRead2 look; CSzArEx db;
    if (MT7zBegin(path, &fs, &look, &db) != SZ_OK) { MT7zEnd(&db, &fs, &look); return nil; }
    NSData *result = nil;
    UInt16 *tmp = NULL; size_t tmpSize = 0;
    UInt32 blockIndex = 0xFFFFFFFF;
    Byte *outBuffer = NULL; size_t outBufferSize = 0;
    NSString *want = [innerPath stringByAppendingString:@"/"];
    for (UInt32 i = 0; i < db.NumFiles && !result; i++) {
        if (SzArEx_IsDir(&db, i)) continue;
        NSString *name = MT7zNameAt(&db, i, &tmp, &tmpSize);
        if (!name.length) continue;
        if (![name isEqualToString:innerPath] && ![name hasPrefix:want]) continue;
        size_t offset = 0, outSizeProcessed = 0;
        SRes r = SzArEx_Extract(&db, &look.vt, i, &blockIndex, &outBuffer, &outBufferSize,
                                &offset, &outSizeProcessed, &g_Alloc, &g_Alloc);
        if (r == SZ_OK && outBuffer && outSizeProcessed) {
            result = [NSData dataWithBytes:outBuffer + offset length:outSizeProcessed];
        }
    }
    if (outBuffer) ISzAlloc_Free(&g_Alloc, outBuffer);
    if (tmp) ISzAlloc_Free(&g_Alloc, tmp);
    MT7zEnd(&db, &fs, &look);
    return result;
}

BOOL MT7zExtractAll(NSString *path, NSString *destDir, NSError **err) {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm createDirectoryAtPath:destDir withIntermediateDirectories:YES attributes:nil error:err]) return NO;
    CFileInStream fs; CLookToRead2 look; CSzArEx db;
    if (MT7zBegin(path, &fs, &look, &db) != SZ_OK) {
        MT7zEnd(&db, &fs, &look);
        if (err) *err = [NSError errorWithDomain:@"MT7z" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"不是有效的 7z 包，或压缩算法不受支持"}];
        return NO;
    }
    UInt16 *tmp = NULL; size_t tmpSize = 0;
    UInt32 blockIndex = 0xFFFFFFFF;
    Byte *outBuffer = NULL; size_t outBufferSize = 0;
    BOOL ok = YES;
    for (UInt32 i = 0; i < db.NumFiles; i++) {
        NSString *name = MT7zNameAt(&db, i, &tmp, &tmpSize);
        if (!name.length) continue;
        if ([name containsString:@".."]) continue;   // 防路径穿越
        NSString *full = [destDir stringByAppendingPathComponent:name];
        if (SzArEx_IsDir(&db, i)) {
            [fm createDirectoryAtPath:full withIntermediateDirectories:YES attributes:nil error:NULL];
            continue;
        }
        size_t offset = 0, outSizeProcessed = 0;
        SRes r = SzArEx_Extract(&db, &look.vt, i, &blockIndex, &outBuffer, &outBufferSize,
                                &offset, &outSizeProcessed, &g_Alloc, &g_Alloc);
        if (r != SZ_OK || !outBuffer) { ok = NO; break; }
        [fm createDirectoryAtPath:full.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
        NSData *d = [NSData dataWithBytes:outBuffer + offset length:outSizeProcessed];
        if (![d writeToFile:full options:NSDataWritingAtomic error:err]) { ok = NO; break; }
    }
    if (outBuffer) ISzAlloc_Free(&g_Alloc, outBuffer);
    if (tmp) ISzAlloc_Free(&g_Alloc, tmp);
    MT7zEnd(&db, &fs, &look);
    return ok;
}

#pragma mark - 条目名规范化

// zip 里可能存在 "./x"、"//x"、"/Applications/x" 这类写法；统一去掉前缀，
// 否则虚拟目录按 "/" 切分时首段是空串，条目会被整条丢弃（列表空白）。
static NSArray<NSDictionary *> *MTANormalizeEntries(NSArray<NSDictionary *> *arr) {
    if (!arr.count) return @[];
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:arr.count];
    for (NSDictionary *e in arr) {
        if (![e isKindOfClass:[NSDictionary class]]) continue;
        id raw = e[@"name"];
        if (![raw isKindOfClass:[NSString class]]) continue;
        NSString *name = (NSString *)raw;
        BOOL changed = NO;
        while (YES) {
            if ([name hasPrefix:@"./"]) { name = [name substringFromIndex:2]; changed = YES; continue; }
            if ([name hasPrefix:@"/"]) { name = [name substringFromIndex:1]; changed = YES; continue; }
            break;
        }
        if (!name.length) continue;
        if (changed) {
            NSMutableDictionary *d = [e mutableCopy];
            d[@"name"] = name;
            [out addObject:d];
        } else {
            [out addObject:e];
        }
    }
    return out;
}

#pragma mark - 引擎调度

NSInteger MTArchiveEngine(void) {
    NSNumber *v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_archive_engine"];
    return v ? [v integerValue] : 0;
}

BOOL MTArchiveIsArchive(NSString *path) {
    if ([[path.pathExtension lowercaseString] isEqualToString:@"ipa"]) return NO;
    if (MTZipIsArchiveFile(path)) return YES;
    if (MT7zIsArchive(path)) return YES;
    return MTLAIsArchive(path);
}

static NSMutableDictionary<NSString *, NSArray *> *gMTListCache;

static NSString *MTListCacheKey(NSString *path) {
    NSDictionary *at = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
    return [NSString stringWithFormat:@"%@|%llu|%.0f", path,
            at[NSFileSize] ? [at[NSFileSize] unsignedLongLongValue] : 0ULL,
            at[NSFileModificationDate] ? [at[NSFileModificationDate] timeIntervalSince1970] : 0.0];
}

// 缓存最近一次列举结果：同一路径在短时间会被读两遍（进目录一次、渲染一次），
// 第二次若因 fd/locale 状态失败，列表就会莫名空白。
NSArray<NSDictionary *> *MTArchiveListEntries(NSString *path) {
    NSString *key = path.length ? MTListCacheKey(path) : nil;
    if (key) {
        @synchronized (gMTListCache ?: (gMTListCache = [NSMutableDictionary dictionary])) {
            NSArray *cached = gMTListCache[key];
            if (cached) return cached;
        }
    }
    NSArray *result = nil;
    NSInteger eng = MTArchiveEngine();
    if (eng == 1) {
        result = MTANormalizeEntries(MTZipListEntries(path));
    } else if (eng == 2) {
        NSArray *a7 = MTANormalizeEntries(MT7zListEntries(path));
        result = a7.count ? a7 : MTZipListEntries(path);
    } else {
        NSArray *a = MTANormalizeEntries(MTLAListEntries(path));
        if (!a.count) a = MTANormalizeEntries(MTZipListEntries(path));
        if (!a.count) a = MTANormalizeEntries(MT7zListEntries(path));
        result = a;
    }
    if (key && result.count) {
        @synchronized (gMTListCache) { gMTListCache[key] = result; }
    }
    return result ?: @[];
}

NSData *MTArchiveReadEntryAt(NSString *path, NSString *innerPath) {
    NSInteger eng = MTArchiveEngine();
    if (eng == 1) return MTZipReadEntryAt(path, innerPath);
    if (eng == 2) {
        NSData *d7 = MT7zReadEntryAt(path, innerPath);
        if (d7.length) return d7;
        return MTZipReadEntryAt(path, innerPath);
    }
    NSData *d = MTLAReadEntryAt(path, innerPath);
    if (d.length) return d;
    d = MTZipReadEntryAt(path, innerPath);
    if (d.length) return d;
    return MT7zReadEntryAt(path, innerPath);
}

BOOL MTArchiveExtractAll(NSString *path, NSString *destDir, NSError **err) {
    NSInteger eng = MTArchiveEngine();
    if (eng == 1) return [MTFileStore extractArchiveAtPath:path toDirectory:destDir error:err];
    if (MTLAExtractAll(path, destDir, err)) return YES;
    if (MT7zIsArchive(path)) return MT7zExtractAll(path, destDir, err);
    if (eng == 2) return MT7zExtractAll(path, destDir, err);
    return [MTFileStore extractArchiveAtPath:path toDirectory:destDir error:err];
}

NSString *MTArchiveDebugInfo(NSString *path) {
    return MTLADebugInfo(path);
}


#pragma mark - 加密检测与口令

BOOL MTArchiveIsEncrypted(NSString *path) {
    if (!path.length) return NO;
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!fh) return NO;
    unsigned long long size = [fh seekToEndOfFile];
    if (size < 30) { @try { [fh closeFile]; } @catch (NSException *e) {} return NO; }

    // 1) 末尾 66KB 找 EOCD（PK\5\6）
    NSUInteger tailLen = (NSUInteger)MIN((unsigned long long)66000, size);
    [fh seekToFileOffset:size - tailLen];
    NSData *tail = [fh readDataToEndOfFile];
    const uint8_t *b = tail.bytes;
    NSInteger eocd = -1;
    for (NSInteger i = (NSInteger)tail.length - 22; i >= 0; i--) {
        if (b[i] == 0x50 && b[i+1] == 0x4B && b[i+2] == 0x05 && b[i+3] == 0x06) { eocd = i; break; }
    }
    if (eocd < 0) { @try { [fh closeFile]; } @catch (NSException *e) {} return NO; }

    uint32_t cdSize = 0, cdOff = 0;
    memcpy(&cdSize, b + eocd + 12, 4);
    memcpy(&cdOff, b + eocd + 16, 4);
    if (cdSize == 0 || cdSize > 64u * 1024u * 1024u || (unsigned long long)cdOff + cdSize > size) {
        @try { [fh closeFile]; } @catch (NSException *e) {}
        return NO;
    }

    // 2) 逐条读中央目录头（PK\1\2，46 字节固定 + 文件名/扩展/注释变长）
    [fh seekToFileOffset:cdOff];
    NSData *cd = [fh readDataOfLength:cdSize];
    @try { [fh closeFile]; } @catch (NSException *e) {}
    const uint8_t *p = cd.bytes;
    NSUInteger len = cd.length, i = 0;
    NSInteger checked = 0;
    while (i + 46 <= len && checked < 100000) {
        if (!(p[i] == 0x50 && p[i+1] == 0x4B && p[i+2] == 0x01 && p[i+3] == 0x02)) break;
        uint16_t flags = 0;
        memcpy(&flags, p + i + 8, 2);
        if (flags & 0x0001) return YES;              // 传统加密
        if (flags & 0x0040) return YES;              // 强加密
        uint16_t nl = 0, el = 0, cl = 0;
        memcpy(&nl, p + i + 28, 2);
        memcpy(&el, p + i + 30, 2);
        memcpy(&cl, p + i + 32, 2);
        NSUInteger next = i + 46 + nl + el + cl;
        if (next <= i) break;
        i = next;
        checked++;
    }
    return NO;
}

static NSDictionary *MTSmallestEntry(NSString *zip) {
    NSArray *list = MTArchiveListEntries(zip);
    NSDictionary *best = nil;
    unsigned long long bestSize = ULLONG_MAX;
    for (NSDictionary *e in list) {
        if ([e[@"isDir"] boolValue]) continue;
        unsigned long long s = [e[@"size"] unsignedLongLongValue];
        if (s < bestSize) { bestSize = s; best = e; }
    }
    return best;
}

static void MTPromptArchivePasswordInner(NSString *zip, UIViewController *host, NSString *tip, void (^then)(BOOL ok)) {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"压缩包已加密"
        message:[NSString stringWithFormat:@"%@\n\n输入密码后可以预览和解压；点「取消」仍然可以浏览包内文件名。", tip ?: @""]
        preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"压缩包密码";
        tf.secureTextEntry = YES;
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        MTArchiveSetPassphrase(nil);
        if (then) then(NO);
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *pw = ac.textFields.firstObject.text ?: @"";
        MTArchiveSetPassphrase(pw);
        NSDictionary *probe = MTSmallestEntry(zip);
        NSData *d = probe ? MTArchiveReadEntryAt(zip, probe[@"name"]) : nil;
        if (probe && !d) {
            MTPromptArchivePasswordInner(zip, host, @"密码不对，再试一次。", then);
            return;
        }
        if (then) then(YES);
    }]];
    UIViewController *top = host;
    while (top.presentedViewController) top = top.presentedViewController;
    [top presentViewController:ac animated:YES completion:nil];
}

void MTPromptArchivePassword(NSString *zip, id hostVC, void (^then)(BOOL ok)) {
    if (!zip.length || !MTArchiveIsEncrypted(zip)) { if (then) then(YES); return; }
    if (MTArchivePassphrase().length) { if (then) then(YES); return; }
    UIViewController *host = [hostVC isKindOfClass:[UIViewController class]] ? (UIViewController *)hostVC : nil;
    if (!host) { if (then) then(NO); return; }
    MTPromptArchivePasswordInner(zip, host, nil, then);
}
