#import "MTZipEdit.h"
#import "MTArchive.h"
#include <stdlib.h>
#import <zlib.h>
#include <time.h>

static void MTZipPut16(uint8_t *p, uint16_t v) { p[0] = v & 0xff; p[1] = (v >> 8) & 0xff; }
static void MTZipPut32(uint8_t *p, uint32_t v) { p[0]=v&0xff; p[1]=(v>>8)&0xff; p[2]=(v>>16)&0xff; p[3]=(v>>24)&0xff; }

static NSData *MTZipDeflate(NSData *in, BOOL *ok) {
    z_stream zs; memset(&zs, 0, sizeof(zs));
    if (deflateInit2(&zs, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY) != Z_OK) {
        if (ok) *ok = NO; return nil;
    }
    NSUInteger cap = in.length + in.length / 100 + 64;
    NSMutableData *out = [NSMutableData dataWithLength:cap];
    zs.next_in = (Bytef *)in.bytes;
    zs.avail_in = (uInt)in.length;
    zs.next_out = out.mutableBytes;
    zs.avail_out = (uInt)out.length;
    int r = deflate(&zs, Z_FINISH);
    if (r != Z_STREAM_END) { deflateEnd(&zs); if (ok) *ok = NO; return nil; }
    out.length = zs.total_out;
    deflateEnd(&zs);
    if (ok) *ok = YES;
    return out;
}

static void MTZipTimeFields(uint16_t *dt, uint16_t *dd) {
    time_t now = time(NULL);
    struct tm tmv; localtime_r(&now, &tmv);
    *dt = (uint16_t)((tmv.tm_hour << 11) | (tmv.tm_min << 5) | (tmv.tm_sec / 2));
    *dd = (uint16_t)(((tmv.tm_year - 80) << 9) | ((tmv.tm_mon + 1) << 5) | tmv.tm_mday);
}

@interface MTZipEnt : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) uint32_t crc;
@property (nonatomic, assign) uint32_t csize;
@property (nonatomic, assign) uint32_t usize;
@property (nonatomic, assign) uint32_t offset;
@property (nonatomic, assign) uint16_t method;
@property (nonatomic, assign) uint16_t dt;
@property (nonatomic, assign) uint16_t dd;
@end

@implementation MTZipEnt
@end

BOOL MTZipRepackDirectory(NSString *dir, NSString *destZip, NSError **err) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray<NSString *> *files = [NSMutableArray array];
    NSMutableArray<NSString *> *dirs = [NSMutableArray array];
    NSDirectoryEnumerator *en = [fm enumeratorAtPath:dir];
    for (NSString *rel in en) {
        NSString *full = [dir stringByAppendingPathComponent:rel];
        BOOL isDir = NO;
        [fm fileExistsAtPath:full isDirectory:&isDir];
        if (isDir) [dirs addObject:rel]; else [files addObject:rel];
    }
    FILE *fp = fopen(destZip.fileSystemRepresentation, "wb");
    if (!fp) { if (err) *err = [NSError errorWithDomain:@"MTZipEdit" code:1 userInfo:@{NSLocalizedDescriptionKey: @"无法写入目标压缩包"}]; return NO; }

    NSMutableArray<MTZipEnt *> *ents = [NSMutableArray array];
    NSMutableData *central = [NSMutableData data];
    uint32_t offset = 0;

    // 目录条目（外部属性标记为目录，便于其他解压器识别）
    for (NSString *rel in dirs) {
        NSString *name = [rel stringByAppendingString:@"/"];
        NSData *nameData = [name dataUsingEncoding:NSUTF8StringEncoding];
        uint16_t dt, dd; MTZipTimeFields(&dt, &dd);
        uint8_t h[30]; memset(h, 0, sizeof(h));
        MTZipPut32(h, 0x04034b50); MTZipPut16(h+4, 20); MTZipPut16(h+6, 0x0800);
        MTZipPut16(h+8, 0); MTZipPut16(h+10, dt); MTZipPut16(h+12, dd);
        MTZipPut32(h+14, 0); MTZipPut32(h+18, 0); MTZipPut32(h+22, 0);
        MTZipPut16(h+26, (uint16_t)nameData.length); MTZipPut16(h+28, 0);
        fwrite(h, 1, 30, fp); fwrite(nameData.bytes, 1, nameData.length, fp);
        MTZipEnt *e = [MTZipEnt new]; e.name = name; e.crc = 0; e.csize = 0; e.usize = 0;
        e.offset = offset; e.method = 0; e.dt = dt; e.dd = dd;
        [ents addObject:e];
        offset += 30 + (uint32_t)nameData.length;
    }

    for (NSString *rel in files) {
        NSString *full = [dir stringByAppendingPathComponent:rel];
        NSData *raw = [NSData dataWithContentsOfFile:full];
        if (!raw) raw = [NSData data];
        BOOL ok = NO;
        NSData *comp = MTZipDeflate(raw, &ok);
        if (!ok) { fclose(fp); if (err) *err = [NSError errorWithDomain:@"MTZipEdit" code:2 userInfo:@{NSLocalizedDescriptionKey: @"压缩数据失败"}]; return NO; }
        NSString *name = rel;
        NSData *nameData = [name dataUsingEncoding:NSUTF8StringEncoding];
        uint16_t dt, dd; MTZipTimeFields(&dt, &dd);
        uint32_t crc = (uint32_t)crc32(0L, raw.bytes, (uInt)raw.length);
        uint8_t h[30]; memset(h, 0, sizeof(h));
        MTZipPut32(h, 0x04034b50); MTZipPut16(h+4, 20); MTZipPut16(h+6, 0x0800);
        MTZipPut16(h+8, 8); MTZipPut16(h+10, dt); MTZipPut16(h+12, dd);
        MTZipPut32(h+14, crc); MTZipPut32(h+18, (uint32_t)comp.length); MTZipPut32(h+22, (uint32_t)raw.length);
        MTZipPut16(h+26, (uint16_t)nameData.length); MTZipPut16(h+28, 0);
        fwrite(h, 1, 30, fp);
        fwrite(nameData.bytes, 1, nameData.length, fp);
        if (comp.length) fwrite(comp.bytes, 1, comp.length, fp);
        MTZipEnt *e = [MTZipEnt new]; e.name = name; e.crc = crc; e.csize = (uint32_t)comp.length;
        e.usize = (uint32_t)raw.length; e.offset = offset; e.method = 8; e.dt = dt; e.dd = dd;
        [ents addObject:e];
        offset += 30 + (uint32_t)nameData.length + (uint32_t)comp.length;
    }

    uint32_t cdStart = offset;
    for (MTZipEnt *e in ents) {
        NSData *nameData = [e.name dataUsingEncoding:NSUTF8StringEncoding];
        uint8_t c[46]; memset(c, 0, sizeof(c));
        MTZipPut32(c, 0x02014b50); MTZipPut16(c+4, 20); MTZipPut16(c+6, 20);
        MTZipPut16(c+8, 0x0800); MTZipPut16(c+10, e.method);
        MTZipPut16(c+12, e.dt); MTZipPut16(c+14, e.dd);
        MTZipPut32(c+16, e.crc); MTZipPut32(c+20, e.csize); MTZipPut32(c+24, e.usize);
        MTZipPut16(c+28, (uint16_t)nameData.length); MTZipPut16(c+30, 0); MTZipPut16(c+32, 0);
        MTZipPut16(c+34, 0); MTZipPut16(c+36, 0);
        uint32_t attr = [e.name hasSuffix:@"/"] ? (0x10 | (0x41ED << 16)) : (0x20 | (0x81A4 << 16));
        MTZipPut32(c+38, attr);
        MTZipPut32(c+42, e.offset);
        [central appendBytes:c length:46];
        [central appendData:nameData];
    }
    fwrite(central.bytes, 1, central.length, fp);
    uint8_t eocd[22]; memset(eocd, 0, sizeof(eocd));
    MTZipPut32(eocd, 0x06054b50); MTZipPut16(eocd+4, 0); MTZipPut16(eocd+6, 0);
    MTZipPut16(eocd+8, (uint16_t)ents.count); MTZipPut16(eocd+10, (uint16_t)ents.count);
    MTZipPut32(eocd+12, (uint32_t)central.length); MTZipPut32(eocd+16, cdStart);
    MTZipPut16(eocd+20, 0);
    fwrite(eocd, 1, 22, fp);
    fflush(fp); fclose(fp);
    return YES;
}

static NSString *MTZipTempDir(void) {
    NSString *d = [NSTemporaryDirectory() stringByAppendingPathComponent:
                   [NSString stringWithFormat:@"mtzipedit-%d", (int)getpid()]];
    static dispatch_once_t once; static NSString *base;
    dispatch_once(&once, ^{ base = [NSTemporaryDirectory() stringByAppendingPathComponent:@"MTZipEdit"]; });
    (void)d;
    return base;
}

static BOOL MTZipRebuildWith(NSString *zipPath, void (^mutate)(NSString *tmpDir), NSError **err) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *base = MTZipTempDir();
    [fm createDirectoryAtPath:base withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *tmp = [base stringByAppendingPathComponent:[NSString stringWithFormat:@"%u", (unsigned)arc4random()]];
    [fm removeItemAtPath:tmp error:NULL];
    if (!MTArchiveExtractAll(zipPath, tmp, err)) return NO;
    if (mutate) mutate(tmp);
    NSString *dest = [base stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.zip", [[NSUUID UUID] UUIDString]]];
    if (!MTZipRepackDirectory(tmp, dest, err)) { [fm removeItemAtPath:tmp error:NULL]; return NO; }
    NSString *bak = [zipPath stringByAppendingString:@".mtbak"];
    [fm removeItemAtPath:bak error:NULL];
    BOOL ok = [fm moveItemAtPath:zipPath toPath:bak error:NULL];
    if (ok) {
        NSError *mvErr = nil;
        if (![fm moveItemAtPath:dest toPath:zipPath error:&mvErr]) {
            [fm moveItemAtPath:bak toPath:zipPath error:NULL];
            if (err) *err = mvErr;
            ok = NO;
        } else {
            [fm removeItemAtPath:bak error:NULL];
        }
    } else if (err) {
        *err = [NSError errorWithDomain:@"MTZipEdit" code:3 userInfo:@{NSLocalizedDescriptionKey: @"无法替换原压缩包（可能没有写入权限）"}];
    }
    [fm removeItemAtPath:tmp error:NULL];
    return ok;
}

BOOL MTZipEditWriteEntry(NSString *zipPath, NSString *innerPath, NSData *data, NSError **err) {
    if (!zipPath.length || !innerPath.length || !data) return NO;
    NSString *inner = [innerPath stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
    return MTZipRebuildWith(zipPath, ^(NSString *tmp) {
        NSString *dst = [tmp stringByAppendingPathComponent:inner];
        [[NSFileManager defaultManager] createDirectoryAtPath:dst.stringByDeletingLastPathComponent
                                 withIntermediateDirectories:YES attributes:nil error:NULL];
        [data writeToFile:dst atomically:YES];
    }, err);
}

static BOOL MTZipAppendImport(NSString *zipPath, NSArray<NSString *> *srcs, NSString *inner, BOOL moving, NSError **err);

BOOL MTZipEditImportItems(NSString *zipPath, NSArray<NSString *> *sourcePaths, NSString *innerDir, BOOL moving, NSError **err) {
    if (!zipPath.length || !sourcePaths.count) return NO;
    NSString *inner = [innerDir stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
    // 首选：直接往 zip 尾部追加条目（不解压整包，符号链接/大包/只读临时目录都不会挡路）
    NSError *appendErr = nil;
    if (MTZipAppendImport(zipPath, sourcePaths, inner, moving, &appendErr)) return YES;
    if (err) *err = appendErr;
    // 追加不成就退回「整包解压 → 放进去 → 重打包」
    __block BOOL copied = NO;
    BOOL ok = MTZipRebuildWith(zipPath, ^(NSString *tmp) {
        NSFileManager *fm = [NSFileManager defaultManager];
        for (NSString *src in sourcePaths) {
            NSString *rel = inner.length ? [inner stringByAppendingPathComponent:src.lastPathComponent] : src.lastPathComponent;
            NSString *dst = [tmp stringByAppendingPathComponent:rel];
            [fm createDirectoryAtPath:dst.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
            BOOL isDir = NO;
            [fm fileExistsAtPath:src isDirectory:&isDir];
            if ([fm copyItemAtPath:src toPath:dst error:NULL]) {
                copied = YES;
                if (moving) [fm removeItemAtPath:src error:NULL];
            }
        }
    }, NULL);
    if (!copied) {
        if (err) *err = [NSError errorWithDomain:@"MTZipEdit" code:4 userInfo:@{NSLocalizedDescriptionKey: appendErr.localizedDescription ?: @"压缩包写入失败（加密包 / 只读目录 / 非标准 zip）"}];
        return NO;
    }
    return ok;
}

#pragma mark - 追加式写入（不解压整包，直接往 zip 尾部加条目）

static uint16_t MTZipRd16(const uint8_t *b, NSUInteger i) { return (uint16_t)(b[i] | (b[i+1] << 8)); }
static uint32_t MTZipRd32(const uint8_t *b, NSUInteger i) {
    return (uint32_t)b[i] | ((uint32_t)b[i+1] << 8) | ((uint32_t)b[i+2] << 16) | ((uint32_t)b[i+3] << 24);
}

// 往 zip 尾部追加本地条目，不改动已有条目；成功返回 YES。
// 之前「复制/移动进压缩包」走的是「整包解压 → 重打包」，遇到加密包、符号链接、
// 大包或只读临时目录就整条失败，看起来像这个功能根本不能用。
static BOOL MTZipAppendImport(NSString *zipPath, NSArray<NSString *> *srcs, NSString *inner, BOOL moving, NSError **err) {
    NSData *z = [NSData dataWithContentsOfFile:zipPath options:NSDataReadingMappedIfSafe error:NULL];
    if (z.length < 22) { if (err) *err = [NSError errorWithDomain:@"MTZipEdit" code:10 userInfo:@{NSLocalizedDescriptionKey: @"压缩包太小/读不出来"}]; return NO; }
    const uint8_t *b = (const uint8_t *)z.bytes;
    NSInteger eocd = -1;
    NSUInteger lowest = z.length > (22 + 65535) ? z.length - 22 - 65535 : 0;
    for (NSInteger i = (NSInteger)z.length - 22; i >= (NSInteger)lowest; i--) {
        if (b[i] == 0x50 && b[i+1] == 0x4b && b[i+2] == 0x05 && b[i+3] == 0x06) { eocd = i; break; }
    }
    if (eocd < 0) { if (err) *err = [NSError errorWithDomain:@"MTZipEdit" code:11 userInfo:@{NSLocalizedDescriptionKey: @"找不到 zip 目录尾（可能不是标准 zip）"}]; return NO; }
    uint16_t count = MTZipRd16(b, eocd + 10);
    uint32_t cdSize = MTZipRd32(b, eocd + 12);
    uint32_t cdOff  = MTZipRd32(b, eocd + 16);
    if (count == 0xFFFF || cdSize == 0xFFFFFFFF || cdOff == 0xFFFFFFFF) {
        if (err) *err = [NSError errorWithDomain:@"MTZipEdit" code:12 userInfo:@{NSLocalizedDescriptionKey: @"zip64 包暂不支持追加写入"}];
        return NO;
    }
    if (cdOff + cdSize > z.length) { if (err) *err = [NSError errorWithDomain:@"MTZipEdit" code:13 userInfo:@{NSLocalizedDescriptionKey: @"zip 目录偏移越界，包已损坏"}]; return NO; }

    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *base = MTZipTempDir();
    [fm createDirectoryAtPath:base withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *tmp = [base stringByAppendingPathComponent:[NSString stringWithFormat:@"append-%u.zip", (unsigned)arc4random()]];
    FILE *fp = fopen(tmp.fileSystemRepresentation, "wb");
    if (!fp) { if (err) *err = [NSError errorWithDomain:@"MTZipEdit" code:14 userInfo:@{NSLocalizedDescriptionKey: @"临时文件写不了（磁盘满或沙盒限制）"}]; return NO; }

    // 1. 原有数据到中央目录之前
    fwrite(b, 1, cdOff, fp);
    uint32_t newOff = cdOff;
    NSMutableData *newCD = [NSMutableData data];
    uint16_t added = 0;
    NSString *innerTrim = [inner stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
    NSMutableArray *removedSources = [NSMutableArray array];

    for (NSString *src in srcs) {
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:src isDirectory:&isDir]) continue;
        NSString *baseName = src.lastPathComponent;
        NSMutableArray *relFiles = [NSMutableArray array];
        if (isDir) {
            NSDirectoryEnumerator *en = [fm enumeratorAtPath:src];
            for (NSString *rel in en) {
                BOOL d = NO;
                NSString *full = [src stringByAppendingPathComponent:rel];
                [fm fileExistsAtPath:full isDirectory:&d];
                if (!d) [relFiles addObject:rel];
            }
        }
        // 目录条目
        if (isDir) {
            NSString *dirName = innerTrim.length ? [innerTrim stringByAppendingFormat:@"/%@/", baseName] : [baseName stringByAppendingString:@"/"];
            NSData *nd = [dirName dataUsingEncoding:NSUTF8StringEncoding];
            uint8_t h[30]; memset(h, 0, sizeof(h));
            uint16_t dt, dd; MTZipTimeFields(&dt, &dd);
            MTZipPut32(h, 0x04034b50); MTZipPut16(h+4, 20); MTZipPut16(h+6, 0x0800);
            MTZipPut16(h+8, 0); MTZipPut16(h+10, dt); MTZipPut16(h+12, dd);
            MTZipPut32(h+14, 0); MTZipPut32(h+18, 0); MTZipPut32(h+22, 0);
            MTZipPut16(h+26, (uint16_t)nd.length); MTZipPut16(h+28, 0);
            fwrite(h, 1, 30, fp); fwrite(nd.bytes, 1, nd.length, fp);

            uint8_t c[46]; memset(c, 0, sizeof(c));
            MTZipPut32(c, 0x02014b50); MTZipPut16(c+4, 20); MTZipPut16(c+6, 20);
            MTZipPut16(c+8, 0x0800); MTZipPut16(c+10, 0);
            MTZipPut16(c+12, dt); MTZipPut16(c+14, dd);
            MTZipPut32(c+16, 0); MTZipPut32(c+20, 0); MTZipPut32(c+24, 0);
            MTZipPut16(c+28, (uint16_t)nd.length); MTZipPut16(c+30, 0); MTZipPut16(c+32, 0);
            MTZipPut16(c+34, 0); MTZipPut16(c+36, 0);
            MTZipPut32(c+38, 0x10 | (0x41ED << 16));
            MTZipPut32(c+42, newOff);
            [newCD appendBytes:c length:46]; [newCD appendData:nd];
            newOff += 30 + (uint32_t)nd.length;
            added++;
        }
        NSArray *fileList = isDir ? relFiles : @[@""];
        for (NSString *rel in fileList) {
            NSString *fullPath = isDir ? [src stringByAppendingPathComponent:rel] : src;
            NSString *entryName = isDir
                ? (innerTrim.length ? [NSString stringWithFormat:@"%@/%@/%@", innerTrim, baseName, rel]
                                    : [NSString stringWithFormat:@"%@/%@", baseName, rel])
                : (innerTrim.length ? [NSString stringWithFormat:@"%@/%@", innerTrim, baseName] : baseName);
            NSData *raw = [NSData dataWithContentsOfFile:fullPath];
            if (!raw) continue;
            BOOL okc = NO;
            NSData *comp = MTZipDeflate(raw, &okc);
            if (!okc) { fclose(fp); [fm removeItemAtPath:tmp error:NULL];
                if (err) *err = [NSError errorWithDomain:@"MTZipEdit" code:15 userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"压缩 %@ 失败", entryName.lastPathComponent]}];
                return NO; }
            NSData *nd = [entryName dataUsingEncoding:NSUTF8StringEncoding];
            uint32_t crc = (uint32_t)crc32(0L, raw.bytes, (uInt)raw.length);
            uint16_t dt, dd; MTZipTimeFields(&dt, &dd);
            uint8_t h[30]; memset(h, 0, sizeof(h));
            MTZipPut32(h, 0x04034b50); MTZipPut16(h+4, 20); MTZipPut16(h+6, 0x0800);
            MTZipPut16(h+8, 8); MTZipPut16(h+10, dt); MTZipPut16(h+12, dd);
            MTZipPut32(h+14, crc); MTZipPut32(h+18, (uint32_t)comp.length); MTZipPut32(h+22, (uint32_t)raw.length);
            MTZipPut16(h+26, (uint16_t)nd.length); MTZipPut16(h+28, 0);
            fwrite(h, 1, 30, fp);
            fwrite(nd.bytes, 1, nd.length, fp);
            if (comp.length) fwrite(comp.bytes, 1, comp.length, fp);

            uint8_t c[46]; memset(c, 0, sizeof(c));
            MTZipPut32(c, 0x02014b50); MTZipPut16(c+4, 20); MTZipPut16(c+6, 20);
            MTZipPut16(c+8, 0x0800); MTZipPut16(c+10, 8);
            MTZipPut16(c+12, dt); MTZipPut16(c+14, dd);
            MTZipPut32(c+16, crc); MTZipPut32(c+20, (uint32_t)comp.length); MTZipPut32(c+24, (uint32_t)raw.length);
            MTZipPut16(c+28, (uint16_t)nd.length); MTZipPut16(c+30, 0); MTZipPut16(c+32, 0);
            MTZipPut16(c+34, 0); MTZipPut16(c+36, 0);
            MTZipPut32(c+38, 0x20 | (0x81A4 << 16));
            MTZipPut32(c+42, newOff);
            [newCD appendBytes:c length:46]; [newCD appendData:nd];
            newOff += 30 + (uint32_t)nd.length + (uint32_t)comp.length;
            added++;
        }
        [removedSources addObject:src];
    }

    if (!added) { fclose(fp); [fm removeItemAtPath:tmp error:NULL];
        if (err) *err = [NSError errorWithDomain:@"MTZipEdit" code:16 userInfo:@{NSLocalizedDescriptionKey: @"没有文件被写入压缩包"}];
        return NO; }

    // 2. 原中央目录 + 新中央目录 + 新 EOCD
    fwrite(b + cdOff, 1, cdSize, fp);
    fwrite(newCD.bytes, 1, newCD.length, fp);
    uint32_t cd2Off = newOff;   // 新中央目录起点
    uint8_t eo[22]; memset(eo, 0, sizeof(eo));
    MTZipPut32(eo, 0x06054b50);
    MTZipPut16(eo+4, 0); MTZipPut16(eo+6, 0);
    MTZipPut16(eo+8, (uint16_t)(count + added)); MTZipPut16(eo+10, (uint16_t)(count + added));
    MTZipPut32(eo+12, (uint32_t)(cdSize + newCD.length));
    MTZipPut32(eo+16, cd2Off);
    MTZipPut16(eo+20, 0);
    fwrite(eo, 1, 22, fp);
    fflush(fp); fclose(fp);

    NSString *bak = [zipPath stringByAppendingString:@".mtbak"];
    [fm removeItemAtPath:bak error:NULL];
    if (![fm moveItemAtPath:zipPath toPath:bak error:NULL]) {
        [fm removeItemAtPath:tmp error:NULL];
        if (err) *err = [NSError errorWithDomain:@"MTZipEdit" code:17 userInfo:@{NSLocalizedDescriptionKey: @"无法替换原压缩包（目录只读或没有写入权限）"}];
        return NO;
    }
    if (![fm moveItemAtPath:tmp toPath:zipPath error:NULL]) {
        [fm moveItemAtPath:bak toPath:zipPath error:NULL];
        [fm removeItemAtPath:tmp error:NULL];
        if (err) *err = [NSError errorWithDomain:@"MTZipEdit" code:18 userInfo:@{NSLocalizedDescriptionKey: @"写入压缩包失败"}];
        return NO;
    }
    [fm removeItemAtPath:bak error:NULL];
    if (moving) for (NSString *src in removedSources) [fm removeItemAtPath:src error:NULL];
    return YES;
}
