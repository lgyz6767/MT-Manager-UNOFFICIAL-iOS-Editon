#import "MTDebPackage.h"
#import <zlib.h>
#import <lzma.h>

@interface MTDebPackage ()
@property (nonatomic, copy) NSString *path;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *fields;
@property (nonatomic, strong) NSArray<NSString *> *keyOrder;
@property (nonatomic, strong) NSArray *members;       // @[@{name, data}]
@property (nonatomic, copy) NSString *controlMember;  // control 成员名（含压缩后缀）
@property (nonatomic, copy) NSString *dataMember;     // data 成员名（含压缩后缀）
@property (nonatomic, strong) NSArray *tarEntries;    // @[@{name, mode, data}]
@end

#pragma mark - gzip

static NSData *MTGZipCompress(NSData *src) {
    if (!src.length) return nil;
    z_stream s;
    memset(&s, 0, sizeof(s));
    if (deflateInit2(&s, Z_DEFAULT_COMPRESSION, Z_DEFLATED, 15 + 16, 8, Z_DEFAULT_STRATEGY) != Z_OK) return nil;
    s.next_in = (Bytef *)src.bytes;
    s.avail_in = (uInt)src.length;
    NSMutableData *out = [NSMutableData dataWithLength:src.length / 2 + 1024];
    int ret;
    do {
        if (s.total_out >= out.length) [out increaseLengthBy:src.length / 2 + 1024];
        s.next_out = (Bytef *)out.mutableBytes + s.total_out;
        s.avail_out = (uInt)(out.length - s.total_out);
        ret = deflate(&s, Z_FINISH);
    } while (ret == Z_OK);
    BOOL ok = (ret == Z_STREAM_END);
    NSUInteger n = s.total_out;
    deflateEnd(&s);
    if (!ok) return nil;
    [out setLength:n];
    return out;
}

static NSData *MTGZipDecompress(NSData *src) {
    if (!src.length) return nil;
    z_stream s;
    memset(&s, 0, sizeof(s));
    if (inflateInit2(&s, 15 + 32) != Z_OK) return nil;   // 自动识别 gzip/zlib
    s.next_in = (Bytef *)src.bytes;
    s.avail_in = (uInt)src.length;
    NSMutableData *out = [NSMutableData dataWithLength:MAX(4096, src.length * 3)];
    int ret;
    do {
        if (s.total_out >= out.length) [out increaseLengthBy:65536];
        s.next_out = (Bytef *)out.mutableBytes + s.total_out;
        s.avail_out = (uInt)(out.length - s.total_out);
        ret = inflate(&s, Z_NO_FLUSH);
        if (ret == Z_NEED_DICT || ret == Z_DATA_ERROR || ret == Z_MEM_ERROR) break;
    } while (ret != Z_STREAM_END);
    BOOL ok = (ret == Z_STREAM_END);
    NSUInteger n = s.total_out;
    inflateEnd(&s);
    if (!ok) return nil;
    [out setLength:n];
    return out;
}

#pragma mark - xz

static NSData *MTXZDecompress(NSData *src) {
    if (!src.length) return nil;
    lzma_stream s = LZMA_STREAM_INIT;
    if (lzma_stream_decoder(&s, UINT64_MAX, 0) != LZMA_OK) return nil;
    s.next_in = src.bytes;
    s.avail_in = src.length;
    NSMutableData *out = [NSMutableData dataWithLength:MAX(4096, src.length * 3)];
    lzma_ret ret;
    do {
        if (s.total_out >= out.length) [out increaseLengthBy:65536];
        s.next_out = (uint8_t *)out.mutableBytes + s.total_out;
        s.avail_out = out.length - s.total_out;
        ret = lzma_code(&s, LZMA_FINISH);
    } while (ret == LZMA_OK);
    BOOL ok = (ret == LZMA_STREAM_END);
    NSUInteger n = s.total_out;
    lzma_end(&s);
    if (!ok) return nil;
    [out setLength:n];
    return out;
}

static NSData *MTXZCompress(NSData *src) {
    size_t cap = src.length + 4096;
    NSMutableData *out = [NSMutableData dataWithLength:cap];
    size_t outPos = 0;
    lzma_ret ret = lzma_easy_buffer_encode(6, LZMA_CHECK_CRC64, NULL,
                                           src.bytes, src.length,
                                           out.mutableBytes, &outPos, cap);
    if (ret != LZMA_OK) return nil;
    [out setLength:outPos];
    return out;
}

#pragma mark - tar

static NSData *MTTarBuild(NSArray *entries) {
    NSMutableData *out = [NSMutableData data];
    for (NSDictionary *e in entries) {
        NSString *name = e[@"name"];
        NSData *data = e[@"data"] ?: [NSData data];
        NSInteger mode = e[@"mode"] ? [e[@"mode"] integerValue] : 0644;
        NSMutableData *h = [NSMutableData dataWithLength:512];
        char *hp = (char *)h.mutableBytes;
        const char *n = name.length ? name.UTF8String : "unnamed";
        strncpy(hp, n, 99);
        snprintf(hp + 100, 8, "%07o", (unsigned)mode);
        snprintf(hp + 108, 8, "%07o", 0);
        snprintf(hp + 116, 8, "%07o", 0);
        snprintf(hp + 124, 12, "%011lo", (unsigned long)data.length);
        snprintf(hp + 136, 12, "%011lo", (unsigned long)[[NSDate date] timeIntervalSince1970]);
        hp[156] = '0';
        memcpy(hp + 257, "ustar", 5);
        memcpy(hp + 262, "00", 2);
        // checksum：先置 0 再算
        memset(hp + 148, ' ', 8);
        unsigned sum = 0;
        for (NSInteger i = 0; i < 512; i++) sum += (unsigned char)hp[i];
        snprintf(hp + 148, 8, "%06o", sum);
        hp[154] = 0 ^ ' ';
        [out appendData:h];
        [out appendData:data];
        NSUInteger pad = (512 - (data.length % 512)) % 512;
        if (pad) [out appendData:[NSMutableData dataWithLength:pad]];
    }
    [out appendData:[NSMutableData dataWithLength:1024]];   // 结束标记
    return out;
}

static NSArray *MTTarParse(NSData *data) {
    NSMutableArray *arr = [NSMutableArray array];
    NSUInteger off = 0;
    while (off + 512 <= data.length) {
        const char *hp = (const char *)data.bytes + off;
        NSString *name = [[NSString alloc] initWithBytes:hp length:strnlen(hp, 100) encoding:NSUTF8StringEncoding];
        if (!name.length) name = [[NSString alloc] initWithBytes:hp length:strnlen(hp, 100) encoding:NSISOLatin1StringEncoding];
        if (!name.length) break;
        NSUInteger size = strtoul(hp + 124, NULL, 8);
        NSInteger mode = strtol(hp + 100, NULL, 8);
        NSUInteger bodyOff = off + 512;
        if (bodyOff + size > data.length) break;
        char type = hp[156];
        NSData *body = size ? [data subdataWithRange:NSMakeRange(bodyOff, size)] : [NSData data];
        if (type == '0' || type == 0 || type == '7') {
            [arr addObject:@{@"name": name, @"mode": @(mode), @"data": body}];
        }
        off = bodyOff + ((size + 511) / 512) * 512;
    }
    return arr;
}

#pragma mark - ar

static NSArray *MTArParse(NSData *data, NSString **err) {
    NSMutableArray *arr = [NSMutableArray array];
    if (data.length < 8 || memcmp(data.bytes, "!<arch>\n", 8) != 0) {
        if (err) *err = @"不是 deb（ar 头不对）";
        return nil;
    }
    NSUInteger off = 8;
    while (off + 60 <= data.length) {
        const char *hp = (const char *)data.bytes + off;
        NSString *raw = [[NSString alloc] initWithBytes:hp length:16 encoding:NSUTF8StringEncoding];
        if (!raw) raw = [[NSString alloc] initWithBytes:hp length:16 encoding:NSISOLatin1StringEncoding];
        if (!raw.length) break;
        NSString *name = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        name = [name stringByReplacingOccurrencesOfString:@" " withString:@""];
        if (!name.length) break;
        if ([name hasSuffix:@"/"]) name = [name substringToIndex:name.length - 1];
        NSUInteger size = (NSUInteger)strtoul(hp + 48, NULL, 10);
        NSUInteger bodyOff = off + 60;
        if (bodyOff + size > data.length) break;
        [arr addObject:@{@"name": name, @"data": [data subdataWithRange:NSMakeRange(bodyOff, size)]}];
        off = bodyOff + size + (size % 2);   // 偶数对齐
    }
    return arr;
}

static NSData *MTArBuild(NSArray *members, NSString **err) {
    NSMutableData *out = [NSMutableData data];
    [out appendData:[@"!<arch>\n" dataUsingEncoding:NSUTF8StringEncoding]];
    for (NSDictionary *m in members) {
        NSData *d = m[@"data"] ?: [NSData data];
        NSString *name = m[@"name"];
        NSMutableData *h = [NSMutableData dataWithLength:60];
        char *hp = (char *)h.mutableBytes;
        NSString *arName = name.length ? [name stringByAppendingString:@"/"] : @"unnamed/";
        snprintf(hp, 16, "%-16s", arName.UTF8String);
        snprintf(hp + 16, 12, "%-12s", "0");
        snprintf(hp + 28, 6, "%-6s", "0");
        snprintf(hp + 34, 6, "%-6s", "0");
        snprintf(hp + 40, 8, "%-8s", "100644");
        snprintf(hp + 48, 10, "%-10lu", (unsigned long)d.length);
        memcpy(hp + 58, "`\n", 2);
        [out appendData:h];
        [out appendData:d];
        if (d.length % 2) [out appendData:[NSData dataWithBytes:"\n" length:1]];
    }
    (void)err;
    return out;
}

#pragma mark - control 文本

static NSMutableDictionary *MTParseControl(NSString *text, NSMutableArray *order) {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    NSMutableString *cur = nil;
    NSString *curKey = nil;
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        if ([line hasPrefix:@" "] || [line hasPrefix:@"\t"]) {   // 续行
            if (curKey.length) [cur appendFormat:@"\n%@", [line substringFromIndex:1]];
            continue;
        }
        NSRange colon = [line rangeOfString:@":"];
        if (colon.location == NSNotFound) continue;
        curKey = [line substringToIndex:colon.location];
        NSString *val = [[line substringFromIndex:colon.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        cur = [NSMutableString stringWithString:val];
        d[curKey] = cur;
        if (order) [order addObject:curKey];
    }
    return d;
}

static NSString *MTBuildControl(NSDictionary *fields, NSArray *order) {
    NSMutableString *s = [NSMutableString string];
    NSArray *keys = order.count ? order : fields.allKeys;
    for (NSString *k in keys) {
        NSString *v = fields[k];
        if (!v) continue;
        // 多行字段：第一行跟在键后，其余行以一个空格缩进
        NSArray *lines = [v componentsSeparatedByString:@"\n"];
        [s appendFormat:@"%@: %@\n", k, lines.firstObject ?: @""];
        for (NSUInteger i = 1; i < lines.count; i++) [s appendFormat:@" %@\n", lines[i]];
    }
    return s;
}

static NSData *MTDecompressMember(NSString *memberName, NSData *rawData) {
    if ([memberName hasSuffix:@".gz"]) return MTGZipDecompress(rawData);
    if ([memberName hasSuffix:@".xz"]) return MTXZDecompress(rawData);
    NSString *ext = [memberName pathExtension];
    if (ext.length == 0) return rawData;   // 未压缩 tar
    return nil;
}

static NSData *MTCompressMember(NSString *memberName, NSData *tarBlob) {
    if ([memberName hasSuffix:@".gz"]) return MTGZipCompress(tarBlob);
    if ([memberName hasSuffix:@".xz"]) return MTXZCompress(tarBlob);
    NSString *ext2 = [memberName pathExtension];
    if (ext2.length == 0) return tarBlob;
    return nil;
}

@implementation MTDebPackage

+ (instancetype)openPath:(NSString *)path error:(NSString **)errorOut {
    @try {
        return [self openPathUnsafe:path error:errorOut];
    } @catch (NSException *e) {
        if (errorOut) *errorOut = [NSString stringWithFormat:@"解析异常：%@", e.reason ?: e.name];
        return nil;
    }
}

+ (instancetype)openPathUnsafe:(NSString *)path error:(NSString **)errorOut {
    NSData *raw = [NSData dataWithContentsOfFile:path];
    if (!raw.length) { if (errorOut) *errorOut = @"读不到文件"; return nil; }
    NSString *err = nil;
    NSArray *members = MTArParse(raw, &err);
    if (!members.count) { if (errorOut) *errorOut = err ?: @"ar 解析失败"; return nil; }

    NSDictionary *ctrlMember = nil;
    NSDictionary *dataMember = nil;
    for (NSDictionary *m in members) {
        if ([m[@"name"] hasPrefix:@"control.tar"]) { ctrlMember = m; break; }
    }
    for (NSDictionary *m in members) {
        if ([m[@"name"] hasPrefix:@"data.tar"]) { dataMember = m; break; }
    }
    if (!ctrlMember) { if (errorOut) *errorOut = @"包里没有 control.tar"; return nil; }

    NSString *cname = ctrlMember[@"name"];
    NSData *cd = ctrlMember[@"data"];
    NSData *tar = nil;
    if ([cname hasSuffix:@".gz"]) tar = MTGZipDecompress(cd);
    else if ([cname hasSuffix:@".xz"]) tar = MTXZDecompress(cd);
    else tar = cd;
    if (!tar.length) { if (errorOut) *errorOut = [NSString stringWithFormat:@"解压 %@ 失败", cname]; return nil; }

    NSArray *entries = MTTarParse(tar);
    NSDictionary *controlEntry = nil;
    for (NSDictionary *e in entries) {
        NSString *n = e[@"name"];
        NSString *norm = [n stringByReplacingOccurrencesOfString:@"./" withString:@""];
        norm = [norm stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
        if ([norm isEqualToString:@"control"]) { controlEntry = e; break; }
    }
    if (!controlEntry) { if (errorOut) *errorOut = @"control.tar 里没有 control"; return nil; }

    NSString *text = [[NSString alloc] initWithData:controlEntry[@"data"] encoding:NSUTF8StringEncoding];
    if (!text.length) text = [[NSString alloc] initWithData:controlEntry[@"data"] encoding:NSISOLatin1StringEncoding];

    MTDebPackage *p = [[MTDebPackage alloc] init];
    p.path = path;
    p.members = members;
    p.controlMember = cname;
    p.dataMember = dataMember[@"name"];
    p.tarEntries = entries;
    NSMutableArray *order = [NSMutableArray array];
    p.fields = MTParseControl(text ?: @"", order);
    p.keyOrder = order;
    return p;
}

- (NSString *)packageID { return self.fields[@"Package"] ?: @""; }
- (NSString *)displayName { return self.fields[@"Name"] ?: self.fields[@"Package"] ?: @""; }
- (NSString *)versionString { return self.fields[@"Version"] ?: @""; }
- (NSString *)descText { return self.fields[@"Description"] ?: @""; }

- (NSString *)iconInstallPath {
    return [@"/var/jb" stringByAppendingPathComponent:
            [@"Library/Application Support/MTFileIcons" stringByAppendingPathComponent:
             [self.packageID stringByAppendingString:@".png"]]];
}

- (BOOL)setIconPNG:(NSData *)png error:(NSString **)errorOut {
    if (!png.length) { if (errorOut) *errorOut = @"图片为空"; return NO; }
    NSString *pkg = self.packageID;
    if (!pkg.length) { if (errorOut) *errorOut = @"control 里没有 Package 字段"; return NO; }
    NSString *rel = [@"Library/Application Support/MTFileIcons" stringByAppendingPathComponent:
                     [pkg stringByAppendingString:@".png"]];
    NSString *tarName = [@"./" stringByAppendingString:rel];

    NSData *dataTar = nil;
    NSMutableArray *dataEntries = [NSMutableArray array];
    if (self.dataMember.length) {
        for (NSDictionary *m in self.members) {
            if (![m[@"name"] isEqualToString:self.dataMember]) continue;
            dataTar = MTDecompressMember(self.dataMember, m[@"data"]);
            break;
        }
    }
    if (!dataTar.length) { if (errorOut) *errorOut = [NSString stringWithFormat:@"%@ 解压失败（bz2 暂不支持写图标）", self.dataMember ?: @"data.tar"]; return NO; }
    dataEntries = [MTTarParse(dataTar) mutableCopy];

    BOOL replaced = NO;
    for (NSInteger i = 0; i < (NSInteger)dataEntries.count; i++) {
        NSString *n = [dataEntries[i][@"name"] stringByTrimmingCharactersInSet:
                       [NSCharacterSet characterSetWithCharactersInString:@".//"]];
        if ([n isEqualToString:rel]) {
            dataEntries[i] = @{@"name": dataEntries[i][@"name"], @"mode": @0644, @"data": png};
            replaced = YES;
            break;
        }
    }
    if (!replaced) [dataEntries addObject:@{@"name": tarName, @"mode": @0644, @"data": png}];

    NSData *dataPacked = MTCompressMember(self.dataMember, MTTarBuild(dataEntries));
    if (!dataPacked.length) { if (errorOut) *errorOut = @"data.tar 重新压缩失败"; return NO; }

    // control 里写入 Icon（安装后的绝对路径）
    self.fields[@"Icon"] = [@"file://" stringByAppendingString:self.iconInstallPath];
    if (![self.keyOrder containsObject:@"Icon"]) [((NSMutableArray *)self.keyOrder) addObject:@"Icon"];
    NSData *ctrlData = [MTBuildControl(self.fields, self.keyOrder) dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableArray *ctrlEntries = [NSMutableArray array];
    for (NSDictionary *e in self.tarEntries) {
        NSString *n = [e[@"name"] stringByTrimmingCharactersInSet:
                       [NSCharacterSet characterSetWithCharactersInString:@".//"]];
        if ([n isEqualToString:@"control"]) [ctrlEntries addObject:@{@"name": e[@"name"], @"mode": e[@"mode"], @"data": ctrlData}];
        else [ctrlEntries addObject:e];
    }
    NSData *ctrlPacked = MTCompressMember(self.controlMember, MTTarBuild(ctrlEntries));
    if (!ctrlPacked.length) { if (errorOut) *errorOut = @"control 重新压缩失败"; return NO; }

    NSMutableArray *members = [NSMutableArray array];
    for (NSDictionary *m in self.members) {
        if ([m[@"name"] isEqualToString:self.controlMember]) [members addObject:@{@"name": m[@"name"], @"data": ctrlPacked}];
        else if ([m[@"name"] isEqualToString:self.dataMember]) [members addObject:@{@"name": m[@"name"], @"data": dataPacked}];
        else [members addObject:m];
    }
    NSData *deb = MTArBuild(members, NULL);
    if (!deb.length) { if (errorOut) *errorOut = @"重建 deb 失败"; return NO; }
    NSString *bak = [self.path stringByAppendingString:@".mtbak"];
    [[NSFileManager defaultManager] removeItemAtPath:bak error:nil];
    [[NSFileManager defaultManager] copyItemAtPath:self.path toPath:bak error:nil];
    NSError *werr = nil;
    if (![deb writeToFile:self.path options:NSDataWritingAtomic error:&werr]) {
        if (errorOut) *errorOut = werr.localizedDescription ?: @"写入失败";
        return NO;
    }
    return YES;
}

- (BOOL)saveFields:(NSDictionary<NSString *, NSString *> *)newFields error:(NSString **)errorOut {
    for (NSString *k in newFields) {
        NSString *v = newFields[k];
        if (![v isKindOfClass:[NSString class]]) continue;
        if (!self.fields[k]) [((NSMutableArray *)self.keyOrder) addObject:k];
        self.fields[k] = v;
    }
    NSString *ctrlText = MTBuildControl(self.fields, self.keyOrder);
    NSData *ctrlData = [ctrlText dataUsingEncoding:NSUTF8StringEncoding];

    // 只替换 control 条目，其余条目（脚本、conffiles 等）原样保留
    NSMutableArray *entries = [NSMutableArray array];
    for (NSDictionary *e in self.tarEntries) {
        NSString *norm = [e[@"name"] stringByReplacingOccurrencesOfString:@"./" withString:@""];
        norm = [norm stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
        if ([norm isEqualToString:@"control"]) [entries addObject:@{@"name": e[@"name"], @"mode": e[@"mode"], @"data": ctrlData}];
        else [entries addObject:e];
    }
    NSData *tar = MTTarBuild(entries);
    NSData *packed = nil;
    if ([self.controlMember hasSuffix:@".gz"]) packed = MTGZipCompress(tar);
    else if ([self.controlMember hasSuffix:@".xz"]) packed = MTXZCompress(tar);
    else packed = tar;
    if (!packed.length) { if (errorOut) *errorOut = @"control 重新压缩失败"; return NO; }

    NSMutableArray *members = [NSMutableArray array];
    for (NSDictionary *m in self.members) {
        if ([m[@"name"] isEqualToString:self.controlMember]) [members addObject:@{@"name": m[@"name"], @"data": packed}];
        else [members addObject:m];
    }
    NSData *deb = MTArBuild(members, NULL);
    if (!deb.length) { if (errorOut) *errorOut = @"重建 deb 失败"; return NO; }

    // 备份原包，再原子替换
    NSString *bak = [self.path stringByAppendingString:@".mtbak"];
    [[NSFileManager defaultManager] removeItemAtPath:bak error:nil];
    [[NSFileManager defaultManager] copyItemAtPath:self.path toPath:bak error:nil];
    NSError *werr = nil;
    if (![deb writeToFile:self.path options:NSDataWritingAtomic error:&werr]) {
        if (errorOut) *errorOut = werr.localizedDescription ?: @"写入失败";
        return NO;
    }
    return YES;
}

@end
