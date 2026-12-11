#import "MTIPATools.h"
#import <zlib.h>
#import <mach-o/loader.h>
#import <mach-o/fat.h>
#import <sys/wait.h>
#import <unistd.h>

// ───────────────────────── zip 读（中央目录，含 ZIP64 兜底）─────────────────────────

static uint16_t ird16(const uint8_t *p) { return (uint16_t)(p[0] | (p[1] << 8)); }
static uint32_t ird32(const uint8_t *p) { return (uint32_t)(p[0] | (p[1] << 8) | (p[2] << 16) | ((uint32_t)p[3] << 24)); }

static NSUInteger IPAEOCD(NSData *zip) {
    const uint8_t *b = zip.bytes;
    NSUInteger len = zip.length;
    if (len < 22) return NSNotFound;
    NSUInteger from = len > 66000 ? len - 66000 : 0;
    for (NSUInteger i = len - 22; ; i--) {
        if (i + 4 <= len && b[i] == 0x50 && b[i+1] == 0x4b && b[i+2] == 0x05 && b[i+3] == 0x06) return i;
        if (i == from) break;
    }
    return NSNotFound;
}

static NSString *IPADecodeName(const uint8_t *p, uint16_t len) {
    NSString *n = [[NSString alloc] initWithBytes:p length:len encoding:NSUTF8StringEncoding];
    if (n) return n;
    CFStringEncoding gb = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000);
    n = [[NSString alloc] initWithBytes:p length:len encoding:gb];
    if (n) return n;
    return [[NSString alloc] initWithBytes:p length:len encoding:NSISOLatin1StringEncoding];
}

// 返回 [{name, method, csize, usize, localOff}]
static NSArray<NSDictionary *> *IPAReadCentral(NSData *zip) {
    NSMutableArray *out = [NSMutableArray array];
    const uint8_t *b = zip.bytes;
    NSUInteger len = zip.length;
    NSUInteger eocd = IPAEOCD(zip);
    if (eocd == NSNotFound) return out;
    uint64_t entries = ird16(b + eocd + 10);
    uint64_t cdSize = ird32(b + eocd + 12);
    uint64_t cdOff = ird32(b + eocd + 16);
    if (entries == 0xFFFF || cdOff == 0xFFFFFFFF) {
        // ZIP64 locator
        if (eocd >= 20) {
            NSUInteger loc = eocd - 20;
            if (b[loc] == 0x50 && b[loc+1] == 0x4b && b[loc+2] == 0x06 && b[loc+3] == 0x07) {
                uint64_t off64 = 0;
                memcpy(&off64, b + loc + 8, 8);
                if (off64 + 56 <= len && b[off64] == 0x50 && b[off64+1] == 0x4b &&
                    b[off64+2] == 0x06 && b[off64+3] == 0x06) {
                    memcpy(&entries, b + off64 + 32, 8);
                    memcpy(&cdSize, b + off64 + 40, 8);
                    memcpy(&cdOff, b + off64 + 48, 8);
                }
            }
        }
    }
    if (cdOff >= len || cdSize == 0) return out;
    NSUInteger p = (NSUInteger)cdOff;
    for (uint64_t n = 0; n < entries && p + 46 <= len; n++) {
        if (ird32(b + p) != 0x02014b50) break;
        uint16_t method = ird16(b + p + 10);
        uint32_t csize = ird32(b + p + 20), usize = ird32(b + p + 24);
        uint16_t nl = ird16(b + p + 28), el = ird16(b + p + 30), cl = ird16(b + p + 32);
        uint32_t lo = ird32(b + p + 42);
        NSString *name = IPADecodeName(b + p + 46, nl);
        p += 46 + nl + el + cl;
        if (!name.length || [name containsString:@"../"]) continue;
        [out addObject:@{@"name": name, @"method": @(method),
                         @"csize": @(csize), @"usize": @(usize), @"localOff": @(lo)}];
    }
    return out;
}

static NSData *IPAEntryData(NSData *zip, NSDictionary *e) {
    const uint8_t *b = zip.bytes;
    NSUInteger len = zip.length;
    NSUInteger lo = [e[@"localOff"] unsignedIntegerValue];
    uint32_t csize = [e[@"csize"] unsignedIntValue];
    uint32_t usize = [e[@"usize"] unsignedIntValue];
    uint16_t method = [e[@"method"] unsignedShortValue];
    if (lo + 30 > len || ird32(b + lo) != 0x04034b50) return nil;
    uint16_t nl = ird16(b + lo + 26), el = ird16(b + lo + 28);
    NSUInteger off = lo + 30 + nl + el;
    if (off + csize > len) return nil;
    if (method == 0) return [zip subdataWithRange:NSMakeRange(off, csize)];
    if (method != 8) return nil;
    NSMutableData *out = [NSMutableData dataWithLength:MAX(usize, 1)];
    z_stream zs; memset(&zs, 0, sizeof(zs));
    zs.next_in = (Bytef *)(b + off); zs.avail_in = csize;
    zs.next_out = out.mutableBytes; zs.avail_out = (uInt)out.length;
    if (inflateInit2(&zs, -15) != Z_OK) return nil;
    int rc = inflate(&zs, Z_FINISH);
    inflateEnd(&zs);
    if (rc != Z_STREAM_END) return nil;
    out.length = zs.total_out;
    return out;
}

// ───────────────────────── zip 写（deflate）─────────────────────────

static BOOL IPAWriteZip(NSString *dir, NSString *zipPath, NSString **error) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:zipPath];
    if (!fh) {
        [fm createFileAtPath:zipPath contents:nil attributes:nil];
        fh = [NSFileHandle fileHandleForWritingAtPath:zipPath];
    }
    if (!fh) { if (error) *error = @"无法写入目标 IPA"; return NO; }

    NSMutableData *central = [NSMutableData data];
    __block NSUInteger count = 0;
    __block uint64_t offset = 0;
    __block NSString *failure = nil;

    NSDirectoryEnumerator *en = [fm enumeratorAtPath:dir];
    for (NSString *rel in en) {
        NSString *full = [dir stringByAppendingPathComponent:rel];
        BOOL isDir = NO;
        [fm fileExistsAtPath:full isDirectory:&isDir];
        if (isDir) continue;
        NSData *data = [NSData dataWithContentsOfFile:full];
        if (!data) { failure = [NSString stringWithFormat:@"读不到 %@", rel]; break; }

        NSData *nameData = [rel dataUsingEncoding:NSUTF8StringEncoding];
        uLong crc = crc32(0L, data.bytes, (uInt)data.length);

        NSMutableData *comp = [NSMutableData data];
        z_stream zs; memset(&zs, 0, sizeof(zs));
        zs.next_in = (Bytef *)data.bytes; zs.avail_in = (uInt)data.length;
        if (deflateInit2(&zs, 6, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY) != Z_OK) {
            failure = @"deflate 初始化失败"; break;
        }
        uLong bound = deflateBound(&zs, (uLong)data.length);
        [comp setLength:bound];
        zs.next_out = comp.mutableBytes; zs.avail_out = (uInt)bound;
        int rc = deflate(&zs, Z_FINISH);
        uint32_t csize = (uint32_t)zs.total_out;
        deflateEnd(&zs);
        if (rc != Z_STREAM_END) { failure = @"压缩失败"; break; }
        [comp setLength:csize];

        uint32_t usize = (uint32_t)data.length;
        uint16_t nl = (uint16_t)nameData.length;

        NSMutableData *local = [NSMutableData data];
        uint8_t h[30] = {0x50,0x4b,0x03,0x04, 20,0, 0x00,0x08, 8,0, 0,0, 0x21,0, 0,0,0,0};
        uint8_t crcb[4] = { (uint8_t)crc, (uint8_t)(crc >> 8), (uint8_t)(crc >> 16), (uint8_t)(crc >> 24) };
        memcpy(h + 14, crcb, 4);
        h[18] = (uint8_t)csize; h[19] = (uint8_t)(csize >> 8); h[20] = (uint8_t)(csize >> 16); h[21] = (uint8_t)(csize >> 24);
        h[22] = (uint8_t)usize; h[23] = (uint8_t)(usize >> 8); h[24] = (uint8_t)(usize >> 16); h[25] = (uint8_t)(usize >> 24);
        h[26] = (uint8_t)nl; h[27] = (uint8_t)(nl >> 8);
        [local appendBytes:h length:30];
        [local appendData:nameData];
        [local appendData:comp];

        @try {
            [fh seekToFileOffset:offset];
            [fh writeData:local];
        } @catch (NSException *e) { failure = @"写入失败"; break; }

        uint64_t localOff = offset;
        offset += local.length;

        // central directory entry
        uint8_t c[46] = {0x50,0x4b,0x01,0x02, 20,0, 20,0, 0x00,0x08, 8,0, 0,0, 0x21,0, 0,0,0,0};
        memcpy(c + 16, crcb, 4);
        c[20] = h[18]; c[21] = h[19]; c[22] = h[20]; c[23] = h[21];
        c[24] = h[22]; c[25] = h[23]; c[26] = h[24]; c[27] = h[25];
        c[28] = (uint8_t)nl; c[29] = (uint8_t)(nl >> 8);
        c[42] = (uint8_t)localOff; c[43] = (uint8_t)(localOff >> 8);
        c[44] = (uint8_t)(localOff >> 16); c[45] = (uint8_t)(localOff >> 24);
        [central appendBytes:c length:46];
        [central appendData:nameData];
        count++;
    }

    if (failure) {
        @try { [fh closeFile]; } @catch (NSException *e) {}
        [fm removeItemAtPath:zipPath error:NULL];
        if (error) *error = failure;
        return NO;
    }

    @try {
        [fh seekToFileOffset:offset];
        [fh writeData:central];
    } @catch (NSException *e) {
        @try { [fh closeFile]; } @catch (NSException *e2) {}
        if (error) *error = @"写入目录失败";
        return NO;
    }

    uint64_t cdOff = offset;
    uint8_t e[22] = {0x50,0x4b,0x05,0x06, 0,0, 0,0};
    e[8] = (uint8_t)count; e[9] = (uint8_t)(count >> 8);
    e[10] = (uint8_t)count; e[11] = (uint8_t)(count >> 8);
    e[12] = (uint8_t)central.length; e[13] = (uint8_t)(central.length >> 8);
    e[14] = (uint8_t)(central.length >> 16); e[15] = (uint8_t)(central.length >> 24);
    e[16] = (uint8_t)cdOff; e[17] = (uint8_t)(cdOff >> 8);
    e[18] = (uint8_t)(cdOff >> 16); e[19] = (uint8_t)(cdOff >> 24);
    @try {
        [fh seekToFileOffset:offset + central.length];
        [fh writeData:[NSData dataWithBytes:e length:22]];
        [fh closeFile];
    } @catch (NSException *ex) {
        if (error) *error = @"收尾写入失败";
        return NO;
    }
    return YES;
}

// ───────────────────────── Mach-O 注入 LC_LOAD_DYLIB ─────────────────────────

static BOOL IPAInjectDylib(NSString *machoPath, NSString *loadPath, NSString **error) {
    NSMutableData *m = [NSMutableData dataWithContentsOfFile:machoPath];
    if (!m) { if (error) *error = @"读不到可执行文件"; return NO; }
    const uint8_t *b = m.bytes;
    NSUInteger len = m.length;
    if (len < 32) { if (error) *error = @"可执行文件太小"; return NO; }
    uint32_t magic = ird32(b);
    if (magic == 0xcafebabe || magic == 0xbebafeca) {
        if (error) *error = @"这是 fat（多架构）二进制，请先用 lipo 拆成 arm64 再注入";
        return NO;
    }
    if (magic != MH_MAGIC_64) { if (error) *error = @"不是 64 位 Mach-O"; return NO; }

    struct mach_header_64 *mh = (struct mach_header_64 *)m.mutableBytes;
    NSUInteger cmdsEnd = 32 + mh->sizeofcmds;
    if (cmdsEnd > len) { if (error) *error = @"头部越界"; return NO; }

    // 找 header 之后第一块数据（最小非 0 section offset）
    NSUInteger minData = len;
    NSUInteger p = 32;
    for (uint32_t i = 0; i < mh->ncmds; i++) {
        if (p + 8 > cmdsEnd) break;
        uint32_t cmd = ird32(b + p), cmdsize = ird32(b + p + 4);
        if (cmdsize < 8 || p + cmdsize > cmdsEnd) break;
        if (cmd == LC_SEGMENT_64) {
            struct segment_command_64 *seg = (struct segment_command_64 *)(b + p);
            if (seg->fileoff > 0 && seg->fileoff < minData) minData = (NSUInteger)seg->fileoff;
            NSUInteger sp = p + sizeof(struct segment_command_64);
            for (uint32_t s = 0; s < seg->nsects; s++) {
                struct section_64 *sec = (struct section_64 *)(b + sp);
                if (sec->offset > 0 && sec->offset < minData) minData = sec->offset;
                sp += sizeof(struct section_64);
                if (sp > p + cmdsize) break;
            }
        }
        p += cmdsize;
    }

    NSData *nameData = [loadPath dataUsingEncoding:NSUTF8StringEncoding];
    uint32_t need = (uint32_t)(24 + nameData.length);
    need = (need + 7) & ~7u;
    NSUInteger freeSpace = minData > cmdsEnd ? minData - cmdsEnd : 0;
    if (freeSpace < need) {
        if (error) *error = [NSString stringWithFormat:@"头部没有足够的空间（可用 %lu 字节，需要 %u）", (unsigned long)freeSpace, need];
        return NO;
    }

    uint8_t *ins = (uint8_t *)m.mutableBytes + cmdsEnd;
    memset(ins, 0, need);
    // cmd = LC_LOAD_DYLIB (0xC), cmdsize, nameOffset = 24
    ins[0] = 0x0C; ins[1] = 0; ins[2] = 0; ins[3] = 0;
    ins[4] = (uint8_t)need; ins[5] = (uint8_t)(need >> 8); ins[6] = (uint8_t)(need >> 16); ins[7] = (uint8_t)(need >> 24);
    ins[8] = 24; ins[9] = 0; ins[10] = 0; ins[11] = 0;
    memcpy(ins + 24, nameData.bytes, nameData.length);

    mh->ncmds += 1;
    mh->sizeofcmds += need;
    if (![m writeToFile:machoPath atomically:YES]) {
        if (error) *error = @"写回可执行文件失败";
        return NO;
    }
    return YES;
}

// ───────────────────────── ldid 重签 ─────────────────────────

static NSString *IPAFindTool(NSArray *cands) {
    for (NSString *p in cands) {
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:p]) return p;
    }
    return nil;
}

static BOOL IPAResign(NSString *machoPath, NSString **error) {
    NSString *ldid = IPAFindTool(@[@"/var/jb/usr/bin/ldid", @"/usr/bin/ldid",
                                   @"/var/jb/usr/bin/ldid-proc", @"/usr/bin/ldid-proc"]);
    if (!ldid) { if (error) *error = @"没找到 ldid（可装 procursus ldid 或 ldid-proc）"; return NO; }
    NSString *cmd = [NSString stringWithFormat:@"'%@' -S '%@' 2>&1", ldid, machoPath];
    FILE *fp = popen(cmd.UTF8String, "r");
    if (!fp) { if (error) *error = @"无法执行 ldid"; return NO; }
    NSMutableString *log = [NSMutableString string];
    char buf[512];
    while (fgets(buf, sizeof(buf), fp)) [log appendString:[NSString stringWithUTF8String:buf] ?: @""];
    int st = pclose(fp);
    if (st != 0) {
        if (error) *error = [NSString stringWithFormat:@"签名失败：%@", log.length ? log : @"未知原因"];
        return NO;
    }
    return YES;
}

@implementation MTIPATool

+ (NSDictionary *)inspect:(NSString *)ipaPath {
    NSData *zip = [NSData dataWithContentsOfFile:ipaPath options:NSDataReadingMappedIfSafe error:NULL];
    if (!zip) zip = [NSData dataWithContentsOfFile:ipaPath];
    if (!zip.length) return @{};
    NSArray *entries = IPAReadCentral(zip);
    NSString *infoName = nil;
    for (NSDictionary *e in entries) {
        NSString *n = e[@"name"];
        if ([n hasPrefix:@"Payload/"] && [n hasSuffix:@".app/Info.plist"]) { infoName = n; break; }
    }
    if (!infoName) return @{};
    NSString *appPath = [infoName stringByDeletingLastPathComponent];
    NSDictionary *info = nil;
    for (NSDictionary *e in entries) {
        if ([e[@"name"] isEqualToString:infoName]) {
            NSData *d = IPAEntryData(zip, e);
            if (d) info = [NSPropertyListSerialization propertyListWithData:d options:NSPropertyListImmutable format:NULL error:NULL];
            break;
        }
    }
    if (![info isKindOfClass:[NSDictionary class]]) return @{ @"appPath": appPath };
    return @{ @"appPath": appPath,
              @"bundleID": info[@"CFBundleIdentifier"] ?: @"",
              @"name": info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"] ?: @"",
              @"version": info[@"CFBundleShortVersionString"] ?: @"",
              @"executable": info[@"CFBundleExecutable"] ?: @"" };
}

+ (NSString *)patch:(NSString *)ipaPath bundleID:(NSString *)bundleID displayName:(NSString *)displayName
               dylib:(NSString *)dylibPath resign:(BOOL)resign error:(NSString **)error {
    NSData *zip = [NSData dataWithContentsOfFile:ipaPath options:NSDataReadingMappedIfSafe error:NULL];
    if (!zip) zip = [NSData dataWithContentsOfFile:ipaPath];
    if (!zip.length) { if (error) *error = @"读不到 IPA"; return nil; }
    NSArray *entries = IPAReadCentral(zip);
    if (!entries.count) { if (error) *error = @"IPA 目录结构解析失败（可能加密或非标准 zip）"; return nil; }

    NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:
                     [NSString stringWithFormat:@"ipa_%@", [[NSUUID UUID] UUIDString]]];
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm removeItemAtPath:tmp error:NULL];
    [fm createDirectoryAtPath:tmp withIntermediateDirectories:YES attributes:nil error:NULL];

    NSDictionary *meta = [MTIPATool inspect:ipaPath];
    NSString *exeName = meta[@"executable"];

    for (NSDictionary *e in entries) {
        NSString *name = e[@"name"];
        if ([name hasSuffix:@"/"]) continue;
        NSString *dst = [tmp stringByAppendingPathComponent:name];
        NSData *d = IPAEntryData(zip, e);
        if (!d) {
            if (error) *error = [NSString stringWithFormat:@"解压失败：%@（可能加密）", name];
            [fm removeItemAtPath:tmp error:NULL];
            return nil;
        }
        [fm createDirectoryAtPath:[dst stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:NULL];
        [d writeToFile:dst atomically:YES];
        if (exeName.length && [[dst lastPathComponent] isEqualToString:exeName]) {
            [fm setAttributes:@{NSFilePosixPermissions: @0755} ofItemAtPath:dst error:NULL];
        }
    }

    NSString *appRel = meta[@"appPath"];
    if (!appRel.length) { if (error) *error = @"IPA 里没有 Payload/*.app"; [fm removeItemAtPath:tmp error:NULL]; return nil; }
    NSString *appDir = [tmp stringByAppendingPathComponent:appRel];

    // 改 Info.plist
    NSString *plistPath = [appDir stringByAppendingPathComponent:@"Info.plist"];
    if (bundleID.length || displayName.length) {
        NSData *plData = [NSData dataWithContentsOfFile:plistPath];
        id plObj = plData.length ? [NSPropertyListSerialization propertyListWithData:plData
                                    options:NSPropertyListMutableContainers format:NULL error:NULL] : nil;
        NSMutableDictionary *pl = [plObj isKindOfClass:[NSDictionary class]] ? [plObj mutableCopy] : nil;
        if (!pl) { if (error) *error = @"Info.plist 读不出来"; [fm removeItemAtPath:tmp error:NULL]; return nil; }
        if (bundleID.length) pl[@"CFBundleIdentifier"] = bundleID;
        if (displayName.length) {
            pl[@"CFBundleDisplayName"] = displayName;
            pl[@"CFBundleName"] = displayName;
        }
        NSData *out = [NSPropertyListSerialization dataWithPropertyList:pl format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
        if (!out) { if (error) *error = @"Info.plist 写不回去"; [fm removeItemAtPath:tmp error:NULL]; return nil; }
        [out writeToFile:plistPath atomically:YES];
    }

    // 注入
    if (dylibPath.length) {
        if (![[NSFileManager defaultManager] fileExistsAtPath:dylibPath]) {
            if (error) *error = @"指定的 dylib 不存在"; [fm removeItemAtPath:tmp error:NULL]; return nil;
        }
        NSString *bin = [appDir stringByAppendingPathComponent:meta[@"executable"] ?: @"App"];
        NSString *dylibName = dylibPath.lastPathComponent;
        NSString *dstDylib = [appDir stringByAppendingPathComponent:dylibName];
        [fm removeItemAtPath:dstDylib error:NULL];
        NSError *cpErr = nil;
        if (![fm copyItemAtPath:dylibPath toPath:dstDylib error:&cpErr]) {
            if (error) *error = [NSString stringWithFormat:@"拷贝 dylib 失败：%@", cpErr.localizedDescription];
            [fm removeItemAtPath:tmp error:NULL];
            return nil;
        }
        NSString *loadPath = [@"@executable_path/" stringByAppendingString:dylibName];
        NSString *injectErr = nil;
        if (!IPAInjectDylib(bin, loadPath, &injectErr)) {
            if (error) *error = [NSString stringWithFormat:@"注入失败：%@", injectErr ?: @"未知"];
            [fm removeItemAtPath:tmp error:NULL];
            return nil;
        }
    }

    // 重签（主二进制 + 注入的 dylib 也签一下，便于 ellekit 加载）
    if (resign) {
        NSString *bin = [appDir stringByAppendingPathComponent:meta[@"executable"] ?: @"App"];
        NSString *err = nil;
        if (!IPAResign(bin, &err)) {
            if (error) *error = [NSString stringWithFormat:@"重签失败：%@", err ?: @"未知"];
            [fm removeItemAtPath:tmp error:NULL];
            return nil;
        }
        if (dylibPath.length) {
            NSString *dstDylib = [appDir stringByAppendingPathComponent:dylibPath.lastPathComponent];
            NSString *e2 = nil;
            if (!IPAResign(dstDylib, &e2)) { if (error) *error = [NSString stringWithFormat:@"dylib 重签失败：%@", e2 ?: @"未知"]; }
        }
    }

    NSString *outName = [[ipaPath.lastPathComponent stringByDeletingPathExtension] stringByAppendingString:@"-patched.ipa"];
    NSString *outPath = [ipaPath.stringByDeletingLastPathComponent stringByAppendingPathComponent:outName];
    [fm removeItemAtPath:outPath error:NULL];
    NSString *zipErr = nil;
    BOOL ok = IPAWriteZip(tmp, outPath, &zipErr);
    [fm removeItemAtPath:tmp error:NULL];
    if (!ok) { if (error) *error = zipErr ?: @"打包失败"; return nil; }
    return outPath;
}

@end
