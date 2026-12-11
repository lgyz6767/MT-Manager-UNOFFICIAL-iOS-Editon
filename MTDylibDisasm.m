#import "MTDylibDisasm.h"
#import "MTTheme.h"
#import "MTAlertCenter.h"

#define MT_MH_MAGIC      0xfeedface
#define MT_MH_MAGIC_64   0xfeedfacf
#define MT_FAT_MAGIC     0xcafebabe
#define MT_FAT_MAGIC_64  0xcafebabf

static uint32_t rd32(const uint8_t *p) { return (uint32_t)(p[0] | (p[1] << 8) | (p[2] << 16) | ((uint32_t)p[3] << 24)); }
static uint64_t rd64(const uint8_t *p) { uint64_t v = 0; for (int i = 7; i >= 0; i--) v = (v << 8) | p[i]; return v; }

static NSString *MTReg(uint32_t rn, BOOL is64) {
    if (rn == 31) return is64 ? @"sp" : @"wsp";
    return is64 ? [NSString stringWithFormat:@"x%u", rn] : [NSString stringWithFormat:@"w%u", rn];
}
static NSString *MTRegZ(uint32_t rn, BOOL is64) {
    if (rn == 31) return is64 ? @"xzr" : @"wzr";
    return is64 ? [NSString stringWithFormat:@"x%u", rn] : [NSString stringWithFormat:@"w%u", rn];
}

static int64_t MTSExt(uint64_t v, int bits) {
    uint64_t m = 1ULL << (bits - 1);
    v &= (1ULL << bits) - 1;
    return (int64_t)((v ^ m) - m);
}

static NSString *MTDecodeA64(uint32_t w, uint64_t addr) {
    BOOL is64 = (w >> 31) & 1;
    const char *conds[16] = {"eq","ne","hs","lo","mi","pl","vs","vc","hi","ls","ge","lt","gt","le","al","nv"};

    if (w == 0xD503201F) return @"nop";
    if ((w & 0xFFFFFC1F) == 0xD65F0000) {   // RET
        uint32_t rn = (w >> 5) & 31;
        return rn == 30 ? @"ret" : [NSString stringWithFormat:@"ret x%u", rn];
    }
    if ((w & 0x7C000000) == 0x14000000) {   // B / BL
        int64_t off = MTSExt(w & 0x3FFFFFF, 26) * 4;
        NSString *mn = ((w >> 31) & 1) ? @"bl" : @"b";
        return [NSString stringWithFormat:@"%@ 0x%llx", mn, (unsigned long long)(addr + off)];
    }
    if ((w & 0xFFFFFC1F) == 0xD61F0000) return [NSString stringWithFormat:@"br x%u", (w >> 5) & 31];
    if ((w & 0xFFFFFC1F) == 0xD63F0000) return [NSString stringWithFormat:@"blr x%u", (w >> 5) & 31];
    if ((w & 0xFF000010) == 0x54000000) {   // B.cond
        int64_t off = MTSExt((w >> 5) & 0x7FFFF, 19) * 4;
        return [NSString stringWithFormat:@"b.%s 0x%llx", conds[w & 0xF], (unsigned long long)(addr + off)];
    }
    if ((w & 0x7E000000) == 0x34000000) {   // CBZ / CBNZ
        int64_t off = MTSExt((w >> 5) & 0x7FFFF, 19) * 4;
        NSString *mn = ((w >> 24) & 1) ? @"cbnz" : @"cbz";
        return [NSString stringWithFormat:@"%@ %@, 0x%llx", mn, MTRegZ((w >> 5) & 31, is64), (unsigned long long)(addr + off)];
    }
    if ((w & 0x7E000000) == 0x36000000) {   // TBZ / TBNZ
        int64_t off = MTSExt((w >> 5) & 0x3FFF, 14) * 4;
        uint32_t bit = (uint32_t)(((w >> 31) & 1) << 5 | ((w >> 19) & 0x1F));
        NSString *mn = ((w >> 24) & 1) ? @"tbnz" : @"tbz";
        return [NSString stringWithFormat:@"%@ %@, #%u, 0x%llx", mn, MTReg((w >> 5) & 31, is64), bit, (unsigned long long)(addr + off)];
    }
    if ((w & 0x1F000000) == 0x10000000 || (w & 0x1F000000) == 0x90000000) {  // ADR / ADRP
        int64_t imm = MTSExt((((w >> 5) & 0x7FFFF) << 2) | ((w >> 29) & 3), 21);
        BOOL page = ((w >> 31) & 1) != 0;
        if (page) imm <<= 12;
        uint64_t target = page ? ((addr & ~0xFFFULL) + (uint64_t)imm) : (addr + (uint64_t)imm);
        return [NSString stringWithFormat:@"%@ x%u, 0x%llx", page ? @"adrp" : @"adr", (w >> 0) & 31, (unsigned long long)target];
    }
    if ((w & 0x1F000000) == 0x11000000 || (w & 0x1F000000) == 0x51000000 ||
        (w & 0x1F000000) == 0x31000000 || (w & 0x1F000000) == 0x71000000) {
        uint32_t opc = (w >> 30) & 3;   // 0 ADD, 1 ADDS, 2 SUB, 3 SUBS
        BOOL setflags = opc & 1;
        BOOL sub = opc & 2;
        uint32_t rd = (w >> 0) & 31, rn = (w >> 5) & 31;
        uint32_t imm = (w >> 10) & 0xFFF;
        if (((w >> 22) & 1) && imm) imm <<= 12;
        if (setflags && rd == 31) return [NSString stringWithFormat:@"cmp %@, #%u", MTReg(rn, is64), imm];
        return [NSString stringWithFormat:@"%@ %@, %@, #%u", sub ? (setflags ? @"subs" : @"sub") : (setflags ? @"adds" : @"add"),
                MTRegZ(rd, is64), MTReg(rn, is64), imm];
    }
    if ((w & 0x1F200000) == 0x2A000000 || (w & 0x1F200000) == 0xAA000000) {   // ORR shifted
        uint32_t rd = (w >> 0) & 31, rn = (w >> 5) & 31, rm = (w >> 16) & 31;
        uint32_t imm6 = (w >> 10) & 0x3F, sh = (w >> 22) & 3;
        if (rn == 31 && imm6 == 0 && sh == 0) return [NSString stringWithFormat:@"mov %@, %@", MTRegZ(rd, is64), MTReg(rm, is64)];
        return [NSString stringWithFormat:@"orr %@, %@, %@, lsl #%u", MTRegZ(rd, is64), MTReg(rn, is64), MTReg(rm, is64), imm6];
    }
    if ((w & 0x7F800000) == 0x52800000 || (w & 0x7F800000) == 0x12800000 || (w & 0x7F800000) == 0x72800000 ||
        (w & 0x7F800000) == 0xF2800000) {
        NSString *mn = @"movz";
        if ((w & 0x7F800000) == 0x12800000) mn = @"movn";
        if ((w & 0x7F800000) == 0x72800000) mn = @"movk";
        uint32_t rd = (w >> 0) & 31;
        uint32_t imm = (w >> 5) & 0xFFFF;
        uint32_t hw = (w >> 21) & 3;
        return [NSString stringWithFormat:@"%@ %@, #0x%x%@", mn, MTRegZ(rd, is64), imm, hw ? [NSString stringWithFormat:@", lsl #%u", hw * 16] : @""];
    }
    if ((w & 0x3B000000) == 0x39000000) {   // LDR/STR unsigned imm
        uint32_t size = (w >> 30) & 3, opc = (w >> 22) & 3;
        uint32_t rt = (w >> 0) & 31, rn = (w >> 5) & 31;
        uint32_t imm12 = (w >> 10) & 0xFFF;
        uint64_t off = (uint64_t)imm12 << size;
        NSString *mn = @"str";
        if (opc == 1) mn = @"ldr";
        if (opc == 2) mn = @"ldrs";
        NSString *r = (size == 3) ? [NSString stringWithFormat:@"x%u", rt] : [NSString stringWithFormat:@"w%u", rt];
        if (size == 3 && opc == 2) r = [NSString stringWithFormat:@"x%u", rt];
        return [NSString stringWithFormat:@"%@ %@, [%@, #%llu]", mn, r, MTReg(rn, YES), (unsigned long long)off];
    }
    if ((w & 0x3A000000) == 0x28000000 || (w & 0x3A000000) == 0x29000000) {   // STP / LDP
        BOOL load = ((w & 0x3A000000) == 0x29000000);
        uint32_t rt = (w >> 0) & 31, rt2 = (w >> 10) & 31, rn = (w >> 5) & 31;
        int64_t imm7 = MTSExt((w >> 15) & 0x7F, 7);
        BOOL is64 = (w & 0x40000000) != 0 || ((w >> 31) & 1);
        uint64_t scale = is64 ? 8 : 4;
        int64_t off = imm7 * (int64_t)scale;
        return [NSString stringWithFormat:@"%@ %@, %@, [%@, #%lld]", load ? @"ldp" : @"stp",
                MTRegZ(rt, is64), MTRegZ(rt2, is64), MTReg(rn, YES), off];
    }
    if ((w & 0x3B000000) == 0x18000000) {   // LDR literal
        uint32_t rt = (w >> 0) & 31;
        int64_t off = MTSExt((w >> 5) & 0x7FFFF, 19) * 4;
        return [NSString stringWithFormat:@"ldr %@, 0x%llx", [NSString stringWithFormat:@"x%u", rt], (unsigned long long)(addr + off)];
    }
    if ((w & 0x1F000000) == 0x1B000000) {   // MADD / MSUB
        uint32_t rd = (w >> 0) & 31, rn = (w >> 5) & 31, rm = (w >> 16) & 31, ra = (w >> 10) & 31;
        BOOL sub = (w >> 15) & 1;
        return [NSString stringWithFormat:@"%@ %@, %@, %@, %@", sub ? @"msub" : @"madd",
                MTRegZ(rd, is64), MTReg(rn, is64), MTReg(rm, is64), MTRegZ(ra, is64)];
    }
    if ((w & 0x7F800000) == 0x53000000 || (w & 0x7F800000) == 0xD3400000 ||
        (w & 0x7F800000) == 0x13000000 || (w & 0x7F800000) == 0x93400000) {   // UBFM/SBFM
        uint32_t rd = (w >> 0) & 31, rn = (w >> 5) & 31;
        uint32_t immr = (w >> 16) & 0x3F, imms = (w >> 10) & 0x3F;
        BOOL sf = (w >> 31) & 1;
        BOOL sbfm = ((w & 0x7F800000) == 0x13000000 || ((w & 0x7F800000) == 0x93400000));
        uint32_t width = sf ? 64 : 32;
        if (sbfm && immr == 0 && imms == 7) return [NSString stringWithFormat:@"sxtb %@, %@", MTRegZ(rd, is64), MTReg(rn, is64)];
        if (sbfm && immr == 0 && imms == 15) return [NSString stringWithFormat:@"sxth %@, %@", MTRegZ(rd, is64), MTReg(rn, is64)];
        if (!sbfm && imms + 1 == immr && immr >= width / 2) return [NSString stringWithFormat:@"lsl %@, %@, #%u", MTRegZ(rd, is64), MTReg(rn, is64), (width - immr) % width];
        return [NSString stringWithFormat:@"%@ %@, %@, #%u, #%u", sbfm ? @"sbfm" : @"ubfm",
                MTRegZ(rd, is64), MTReg(rn, is64), immr, imms];
    }
    if ((w & 0xFFE0001F) == 0xD4000001) return [NSString stringWithFormat:@"svc #%u", (w >> 5) & 0xFFFF];
    if ((w & 0x1F200000) == 0x6B000000 || (w & 0x1F200000) == 0xEB000000) {
        return [NSString stringWithFormat:@"cmp %@, %@", MTReg((w >> 5) & 31, is64), MTReg((w >> 16) & 31, is64)];
    }
    return [NSString stringWithFormat:@".word 0x%08x", w];
}

@implementation MTDylibDisasm

+ (BOOL)isMachOPath:(NSString *)path {
    NSFileHandle *h = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!h) return NO;
    NSData *d = [h readDataOfLength:8];
    [h closeFile];
    if (d.length < 4) return NO;
    uint32_t m = rd32(d.bytes);
    if (m == MT_MH_MAGIC_64 || m == MT_MH_MAGIC) return YES;
    uint32_t be = __builtin_bswap32(m);
    return (be == MT_FAT_MAGIC || be == MT_FAT_MAGIC_64);
}

+ (NSString *)reportForPath:(NSString *)path maxInstructions:(NSInteger)maxInsn {
    NSData *file = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:NULL];
    if (!file) return @"读取失败";
    const uint8_t *b = file.bytes;
    NSUInteger len = file.length;
    if (len < 28) return @"文件太小，不是有效的 Mach-O";

    NSMutableString *out = [NSMutableString string];
    [out appendFormat:@"文件：%@\n大小：%.2f MB（%lu 字节）\n", path.lastPathComponent, len / 1048576.0, (unsigned long)len];

    uint32_t magic = rd32(b);
    NSMutableArray<NSDictionary *> *slices = [NSMutableArray array];
    if (__builtin_bswap32(magic) == MT_FAT_MAGIC || __builtin_bswap32(magic) == MT_FAT_MAGIC_64) {
        BOOL is64Fat = __builtin_bswap32(magic) == MT_FAT_MAGIC_64;
        uint32_t n = __builtin_bswap32(rd32(b + 4));
        if (n > 16) n = 16;
        NSUInteger off = 8;
        for (uint32_t i = 0; i < n && off + 20 <= len; i++) {
            uint32_t cputype = __builtin_bswap32(rd32(b + off));
            NSUInteger archOff = is64Fat ? (NSUInteger)__builtin_bswap64(rd64(b + off + 8)) : (NSUInteger)__builtin_bswap32(rd32(b + off + 8));
            NSUInteger archSize = is64Fat ? (NSUInteger)__builtin_bswap64(rd64(b + off + 16)) : (NSUInteger)__builtin_bswap32(rd32(b + off + 12));
            [slices addObject:@{@"cpu": @(cputype), @"off": @(archOff), @"size": @(archSize)}];
            off += is64Fat ? 32 : 20;
        }
        [out appendFormat:@"Fat 二进制：%lu 个架构\n", (unsigned long)slices.count];
    } else {
        [slices addObject:@{@"cpu": @(0), @"off": @(0), @"size": @(len)}];
    }

    for (NSDictionary *slice in slices) {
        NSUInteger base = [slice[@"off"] unsignedIntegerValue];
        NSUInteger size = MIN((NSUInteger)[slice[@"size"] unsignedIntegerValue], len - base);
        if (base + 32 > len) continue;
        uint32_t m = rd32(b + base);
        if (m != MT_MH_MAGIC_64 && m != MT_MH_MAGIC) continue;
        BOOL is64 = (m == MT_MH_MAGIC_64);
        uint32_t cpu = rd32(b + base + 4);
        uint32_t filetype = rd32(b + base + 12);
        uint32_t ncmds = rd32(b + base + 16);

        [out appendFormat:@"\n===== 架构 %@%@（切片 0x%lx，%lu 字节）=====\n",
         (cpu & 0xFF) == 12 ? @"arm64" : (cpu & 0xFF) == 7 ? @"armv7" : [NSString stringWithFormat:@"cpu 0x%x", cpu],
         is64 ? @" 64 位" : @" 32 位", (unsigned long)base, (unsigned long)size];
        NSString *ft = @"未知";
        if (filetype == 6) ft = @"dylib";
        else if (filetype == 2) ft = @"executable";
        else if (filetype == 8) ft = @"bundle";
        else if (filetype == 1) ft = @"object";
        [out appendFormat:@"类型：%@   Load commands：%u\n", ft, ncmds];

        NSUInteger p = base + (is64 ? 32 : 28);
        NSUInteger end = MIN(base + size, len);
        NSMutableArray *deps = [NSMutableArray array];
        NSMutableArray *sects = [NSMutableArray array];
        NSString *uuid = nil;
        uint32_t symoff = 0, nsyms = 0, stroff = 0, strsize = 0;
        BOOL hasSymtab = NO;
        for (uint32_t i = 0; i < ncmds && p + 8 <= end; i++) {
            uint32_t cmd = rd32(b + p);
            uint32_t cmdsize = rd32(b + p + 4);
            if (cmdsize < 8 || p + cmdsize > end) break;
            if (cmd == 0x19) {   // LC_SEGMENT_64
                uint32_t nsects = rd32(b + p + 64);
                NSUInteger sp = p + 72;
                for (uint32_t s = 0; s < nsects && sp + 80 <= p + cmdsize; s++) {
                    char seg[17] = {0}, sec[17] = {0};
                    memcpy(seg, b + sp, 16); memcpy(sec, b + sp + 16, 16);
                    uint64_t addr = rd64(b + sp + 32), sz = rd64(b + sp + 40);
                    uint32_t foff = rd32(b + sp + 48);
                    [sects addObject:@{@"seg": [NSString stringWithUTF8String:seg] ?: @"?", @"sect": [NSString stringWithUTF8String:sec] ?: @"?", @"addr": @(addr), @"size": @(sz), @"off": @(foff)}];
                    sp += 80;
                }
            } else if (cmd == 0x1) {  // LC_SEGMENT (32)
                uint32_t nsects = rd32(b + p + 48);
                NSUInteger sp = p + 56;
                for (uint32_t s = 0; s < nsects && sp + 68 <= p + cmdsize; s++) {
                    char seg[17] = {0}, sec[17] = {0};
                    memcpy(seg, b + sp, 16); memcpy(sec, b + sp + 16, 16);
                    uint32_t addr = rd32(b + sp + 32), sz = rd32(b + sp + 36), foff = rd32(b + sp + 40);
                    [sects addObject:@{@"seg": [NSString stringWithUTF8String:seg] ?: @"?", @"sect": [NSString stringWithUTF8String:sec] ?: @"?", @"addr": @(addr), @"size": @(sz), @"off": @(foff)}];
                    sp += 68;
                }
            } else if (cmd == 0x2) {  // LC_SYMTAB
                symoff = rd32(b + p + 8); nsyms = rd32(b + p + 12);
                stroff = rd32(b + p + 16); strsize = rd32(b + p + 20);
                hasSymtab = YES;
            } else if ((cmd & 0x7FFFFFFF) == 0xC || (cmd & 0x7FFFFFFF) == 0x18 ||
                       (cmd & 0x7FFFFFFF) == 0x1F || (cmd & 0x7FFFFFFF) == 0x20 ||
                       (cmd & 0x7FFFFFFF) == 0x23) {   // LOAD_DYLIB / WEAK / REEXPORT / LAZY / UPWARD
                uint32_t noff = rd32(b + p + 8);
                if (noff < cmdsize) {
                    const char *nm = (const char *)(b + p + noff);
                    NSString *s = [[NSString alloc] initWithBytes:nm length:strnlen(nm, cmdsize - noff) encoding:NSUTF8StringEncoding];
                    if (s.length) [deps addObject:s];
                }
            } else if (cmd == 0x1B) {   // LC_UUID
                const uint8_t *u = b + p + 8;
                uuid = [NSString stringWithFormat:@"%02X%02X%02X%02X-%02X%02X-%02X%02X-%02X%02X-%02X%02X%02X%02X%02X%02X",
                        u[0],u[1],u[2],u[3],u[4],u[5],u[6],u[7],u[8],u[9],u[10],u[11],u[12],u[13],u[14],u[15]];
            }
            p += cmdsize;
        }
        if (uuid) [out appendFormat:@"UUID：%@\n", uuid];

        if (sects.count) {
            [out appendString:@"\n段与节：\n"];
            for (NSDictionary *s in sects) {
                uint64_t sz = [s[@"size"] unsignedLongLongValue];
                if (!sz) continue;
                [out appendFormat:@"  %@/%@  addr 0x%llx  size %llu  fileoff 0x%x\n",
                 s[@"seg"], s[@"sect"],
                 (unsigned long long)[s[@"addr"] unsignedLongLongValue], (unsigned long long)sz,
                 [s[@"off"] unsignedIntValue]];
            }
        }

        if (deps.count) {
            [out appendFormat:@"\n依赖库（%lu）：\n", (unsigned long)deps.count];
            for (NSString *d in deps) [out appendFormat:@"  %@\n", d];
        }

        // 符号表
        NSMutableArray *defined = [NSMutableArray array];
        NSMutableArray *undef = [NSMutableArray array];
        if (hasSymtab && symoff + nsyms * (is64 ? 16 : 12) <= len && stroff + strsize <= len) {
            NSUInteger entsz = is64 ? 16 : 12;
            for (uint32_t i = 0; i < nsyms && i < 300000; i++) {
                const uint8_t *e = b + symoff + i * entsz;
                uint32_t strx = rd32(e);
                uint8_t type = e[4];
                uint8_t sect = e[5];
                if (strx >= strsize) continue;
                const char *nm = (const char *)(b + stroff + strx);
                NSString *name = [[NSString alloc] initWithBytes:nm length:strnlen(nm, strsize - strx) encoding:NSUTF8StringEncoding];
                if (!name.length) continue;
                uint8_t t = type & 0x0E;
                uint64_t val = is64 ? rd64(e + 8) : rd32(e + 8);
                if (t == 0x0 && val == 0) [undef addObject:name];
                else if (sect != 0) [defined addObject:[NSString stringWithFormat:@"0x%llx  %@", (unsigned long long)val, name]];
            }
        }
        if (defined.count) {
            [out appendFormat:@"\n导出 / 已定义符号（%lu）：\n", (unsigned long)defined.count];
            NSUInteger lim = MIN(defined.count, 400);
            for (NSUInteger i = 0; i < lim; i++) [out appendFormat:@"  %@\n", defined[i]];
            if (defined.count > lim) [out appendFormat:@"  …（还有 %lu 个）\n", (unsigned long)(defined.count - lim)];
        }
        if (undef.count) {
            [out appendFormat:@"\n导入符号（%lu）：\n", (unsigned long)undef.count];
            NSUInteger lim = MIN(undef.count, 300);
            for (NSUInteger i = 0; i < lim; i++) [out appendFormat:@"  %@\n", undef[i]];
            if (undef.count > lim) [out appendFormat:@"  …（还有 %lu 个）\n", (unsigned long)(undef.count - lim)];
        }

        // 字符串
        for (NSDictionary *s in sects) {
            if (![s[@"sect"] isEqualToString:@"__cstring"]) continue;
            NSUInteger off = [s[@"off"] unsignedIntValue];
            NSUInteger sz = (NSUInteger)[s[@"size"] unsignedLongLongValue];
            if (off + sz > len) sz = len > off ? len - off : 0;
            NSMutableArray *strs = [NSMutableArray array];
            NSUInteger i = 0;
            while (i < sz) {
                NSUInteger j = i;
                while (j < sz && b[off + j] != 0) j++;
                if (j > i + 3) {
                    NSString *str = [[NSString alloc] initWithBytes:b + off + i length:j - i encoding:NSUTF8StringEncoding];
                    if (str.length) [strs addObject:str];
                }
                i = j + 1;
            }
            if (strs.count) {
                [out appendFormat:@"\n字符串常量（%lu）：\n", (unsigned long)strs.count];
                NSUInteger lim = MIN(strs.count, 200);
                for (NSUInteger k = 0; k < lim; k++) [out appendFormat:@"  \"%@\"\n", strs[k]];
                if (strs.count > lim) [out appendFormat:@"  …（还有 %lu 条）\n", (unsigned long)(strs.count - lim)];
            }
        }

        // __text 反汇编
        for (NSDictionary *s in sects) {
            if (![s[@"sect"] isEqualToString:@"__text"]) continue;
            NSUInteger off = [s[@"off"] unsignedIntValue];
            NSUInteger sz = (NSUInteger)[s[@"size"] unsignedLongLongValue];
            if (off >= len) continue;
            if (off + sz > len) sz = len - off;
            NSUInteger count = MIN(sz / 4, (NSUInteger)MAX(maxInsn, 1));
            uint64_t vaddr = [s[@"addr"] unsignedLongLongValue];
            [out appendFormat:@"\n__text 反汇编（%lu 条%@）：\n", (unsigned long)count, (sz / 4 > count ? @"，已截断" : @"")];
            for (NSUInteger i = 0; i < count; i++) {
                uint32_t w = rd32(b + off + i * 4);
                NSString *mn = MTDecodeA64(w, vaddr + i * 4);
                [out appendFormat:@"0x%llx  %08x  %@\n", (unsigned long long)(vaddr + i * 4), w, mn];
            }
            break;
        }
    }
    return out;
}

@end

#pragma mark - 查看器

@implementation MTDylibDisasmVC {
    NSString *_path;
    UITextView *_tv;
}

- (instancetype)initWithPath:(NSString *)path {
    self = [super init];
    if (self) {
        _path = path;
        self.title = path.lastPathComponent;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [MTTheme bg];
    _tv = [[UITextView alloc] initWithFrame:self.view.bounds];
    _tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tv.editable = NO;
    _tv.backgroundColor = [MTTheme bg];
    _tv.textColor = [MTTheme text];
    _tv.font = [UIFont fontWithName:@"Menlo" size:11] ?: [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    _tv.textContainerInset = UIEdgeInsetsMake(12, 10, 24, 10);
    [self.view addSubview:_tv];
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"复制" style:UIBarButtonItemStylePlain target:self action:@selector(copyAll)];
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        NSString *txt = [MTDylibDisasm reportForPath:_path maxInstructions:4000];
        dispatch_async(dispatch_get_main_queue(), ^{
            _tv.text = txt ?: @"解析失败";
        });
    });
}

- (void)copyAll {
    if (!_tv.text.length) return;
    [UIPasteboard generalPasteboard].string = _tv.text;
    [MTAlertCenter showWithTitle:@"已复制" message:@"反编译报告已复制到剪贴板"];
}

@end
