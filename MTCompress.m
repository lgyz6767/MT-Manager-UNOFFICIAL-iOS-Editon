#import "MTCompress.h"
#import "MTFileItem.h"
#import "MTTheme.h"
#import "MTAlertCenter.h"
#import <zlib.h>
#import <bzlib.h>
#import <archive.h>
#import <archive_entry.h>
#import <lzma.h>
#import <objc/runtime.h>
#import <sys/wait.h>
#import <unistd.h>
#import "MTiPadCompat.h"

// ───────────── 任务模型 ─────────────

@interface MTCompressTask : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *destPath;
@property (nonatomic, copy) NSString *format;
@property (nonatomic, assign) NSInteger level;
@property (nonatomic, copy) NSString *password;
@property (nonatomic, assign) NSInteger volumeMB;
@property (nonatomic, assign) BOOL deleteSource;
@property (nonatomic, assign) NSUInteger total;
@property (nonatomic, assign) NSUInteger done;
@property (nonatomic, assign) NSInteger state;     // 0 等待 1 运行 2 完成 3 失败 4 已停止
@property (nonatomic, copy) NSString *message;
@property (nonatomic, strong) NSDate *startedAt;
@property (atomic, assign) BOOL cancelled;
- (double)fraction;
@end

@implementation MTCompressTask
- (double)fraction { return self.total ? MIN(1.0, (double)self.done / (double)self.total) : 0; }
@end

@interface MTCompressCenter (Private)
- (void)startTaskNamed:(NSString *)name format:(NSString *)format dest:(NSString *)dest level:(NSInteger)level
               password:(NSString *)password volumeMB:(NSInteger)volumeMB deleteSource:(BOOL)deleteSource
                  items:(NSArray<MTFileItem *> *)items;
- (void)refreshHUD;
- (NSArray *)allTasks;
- (void)releasePanel:(id)p;
@end

// ───────────── 自研 zip 打包（逐文件进度 + 可中断 + 传统 ZipCrypto 加密）─────────────
//
// 设备上通常没有 zip/7z 命令，所以加密也必须自己写：用 PKZIP 传统加密（ZipCrypto），
// 任何解压软件都认；CRC/大小仍以明文写在头部（与 Info-ZIP 一致），只有数据被加密。

typedef struct { uint32_t k0, k1, k2; } MTZipKeys;

// PKZIP 的键更新用的是「裸」CRC32 表步进（不做前后取反），
// 不能用 zlib 的 crc32()——它是带取反的版本，只有自加密自解密才碰巧对得上。
static uint32_t gMTZipCRCTab[256];
static BOOL gMTZipCRCTabReady = NO;

static void MTZipCRCTabInit(void) {
    if (gMTZipCRCTabReady) return;
    for (uint32_t i = 0; i < 256; i++) {
        uint32_t c = i;
        for (int j = 0; j < 8; j++) c = (c >> 1) ^ (0xEDB88320u & (0u - (c & 1)));
        gMTZipCRCTab[i] = c;
    }
    gMTZipCRCTabReady = YES;
}

static inline uint32_t MTZipCRCStep(uint32_t key, uint8_t b) {
    return gMTZipCRCTab[(key ^ b) & 0xff] ^ (key >> 8);
}

static void MTZipKeyUpdate(MTZipKeys *k, uint8_t c) {
    k->k0 = MTZipCRCStep(k->k0, c);
    k->k1 = (k->k1 + (k->k0 & 0xff)) * 134775813u + 1u;
    uint8_t hi = (uint8_t)((k->k1 >> 24) & 0xff);
    k->k2 = MTZipCRCStep(k->k2, hi);
}

static void MTZipKeysInit(MTZipKeys *k, NSString *password) {
    MTZipCRCTabInit();
    k->k0 = 0x12345678u; k->k1 = 0x23456789u; k->k2 = 0x34567890u;
    NSData *pd = [password dataUsingEncoding:NSUTF8StringEncoding];
    const uint8_t *b = pd.bytes;
    for (NSUInteger i = 0; i < pd.length; i++) MTZipKeyUpdate(k, b[i]);
}

static uint8_t MTZipDecryptByte(MTZipKeys *k) {
    uint32_t temp = (k->k2 & 0xffff) | 2;
    return (uint8_t)(((temp * (temp ^ 1)) >> 8) & 0xff);
}

// 加密：输出 = 12 字节随机头（同样加密）+ 密文
static NSData *MTZipEncrypt(NSData *plain, NSString *password, uLong crc) {
    MTZipKeys k; MTZipKeysInit(&k, password);
    NSMutableData *out = [NSMutableData dataWithCapacity:plain.length + 12];
    uint8_t hdr[12];
    arc4random_buf(hdr, sizeof(hdr));
    hdr[11] = (uint8_t)((crc >> 24) & 0xff);   // 口令校验字节（未设 bit3 时用 CRC 高字节）
    for (int i = 0; i < 12; i++) {
        uint8_t p = hdr[i];
        uint8_t c = (uint8_t)(p ^ MTZipDecryptByte(&k));
        MTZipKeyUpdate(&k, p);
        [out appendBytes:&c length:1];
    }
    const uint8_t *src = plain.bytes;
    uint8_t chunk[8192];
    NSUInteger left = plain.length;
    NSUInteger off = 0;
    while (left > 0) {
        NSUInteger n = MIN(left, sizeof(chunk));
        for (NSUInteger i = 0; i < n; i++) {
            uint8_t p = src[off + i];
            chunk[i] = (uint8_t)(p ^ MTZipDecryptByte(&k));
            MTZipKeyUpdate(&k, p);
        }
        [out appendBytes:chunk length:n];
        off += n; left -= n;
    }
    return out;
}

static BOOL MTZipPackFiles(NSArray<NSDictionary *> *files, NSString *dest, NSInteger level,
                           MTCompressTask *task, NSString *password, NSString **err) {
    [[NSFileManager defaultManager] createFileAtPath:dest contents:nil attributes:nil];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:dest];
    if (!fh) { if (err) *err = @"无法创建目标文件"; return NO; }
    BOOL encrypt = password.length > 0;
    NSMutableData *central = [NSMutableData data];
    uint64_t offset = 0;
    NSUInteger count = 0;
    NSString *failure = nil;
    int lvl = (int)MAX(0, MIN(9, level));

    for (NSDictionary *f in files) {
        if (task.cancelled) { failure = @"已停止"; break; }
        NSString *full = f[@"path"], *name = f[@"name"];
        NSData *data = [NSData dataWithContentsOfFile:full];
        if (!data) { failure = [NSString stringWithFormat:@"读不到 %@", name]; break; }
        NSData *nameData = [name dataUsingEncoding:NSUTF8StringEncoding];
        uLong crc = crc32(0L, data.bytes, (uInt)data.length);

        NSData *comp = data;
        if (lvl > 0 && data.length > 0) {
            z_stream zs; memset(&zs, 0, sizeof(zs));
            if (deflateInit2(&zs, lvl, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY) != Z_OK) {
                failure = @"deflate 初始化失败"; break;
            }
            uLong bound = deflateBound(&zs, (uLong)data.length);
            NSMutableData *out = [NSMutableData dataWithLength:bound];
            zs.next_in = (Bytef *)data.bytes; zs.avail_in = (uInt)data.length;
            zs.next_out = out.mutableBytes; zs.avail_out = (uInt)bound;
            int rc = deflate(&zs, Z_FINISH);
            if (rc != Z_STREAM_END) { deflateEnd(&zs); failure = @"压缩失败"; break; }
            out.length = zs.total_out;
            deflateEnd(&zs);
            comp = out;
        }
        if (encrypt) comp = MTZipEncrypt(comp, password, crc);

        uint32_t csize = (uint32_t)comp.length, usize = (uint32_t)data.length;
        uint16_t nl = (uint16_t)nameData.length;
        uint8_t h[30] = {0x50,0x4b,0x03,0x04, 20,0, 0x00,0x08, (uint8_t)(lvl > 0 ? 8 : 0),0,
                         0,0, 0x21,0, 0,0,0,0, 0,0,0,0, 0,0,0,0, 0,0};
        if (encrypt) h[6] |= 0x01;                   // 通用标志位 bit0 = 加密
        h[14] = (uint8_t)crc; h[15] = (uint8_t)(crc >> 8); h[16] = (uint8_t)(crc >> 16); h[17] = (uint8_t)(crc >> 24);
        h[18] = (uint8_t)csize; h[19] = (uint8_t)(csize >> 8); h[20] = (uint8_t)(csize >> 16); h[21] = (uint8_t)(csize >> 24);
        h[22] = (uint8_t)usize; h[23] = (uint8_t)(usize >> 8); h[24] = (uint8_t)(usize >> 16); h[25] = (uint8_t)(usize >> 24);
        h[26] = (uint8_t)nl; h[27] = (uint8_t)(nl >> 8);
        NSMutableData *block = [NSMutableData data];
        [block appendBytes:h length:30];
        [block appendData:nameData];
        [block appendData:comp];

        @try {
            [fh seekToFileOffset:offset];
            [fh writeData:block];
        } @catch (NSException *e) { failure = @"写入失败"; break; }

        uint8_t c[46] = {0x50,0x4b,0x01,0x02, 20,0, 20,0, 0x00,0x08, (uint8_t)(lvl > 0 ? 8 : 0),0,
                         0,0, 0x21,0, 0,0,0,0, 0,0,0,0, 0,0,0,0, 0,0,0,0, 0,0,0,0, 0,0,0,0};
        if (encrypt) c[8] |= 0x01;
        memcpy(c + 16, h + 14, 4);
        c[20] = h[18]; c[21] = h[19]; c[22] = h[20]; c[23] = h[21];
        c[24] = h[22]; c[25] = h[23]; c[26] = h[24]; c[27] = h[25];
        c[28] = (uint8_t)nl; c[29] = (uint8_t)(nl >> 8);
        c[42] = (uint8_t)offset; c[43] = (uint8_t)(offset >> 8);
        c[44] = (uint8_t)(offset >> 16); c[45] = (uint8_t)(offset >> 24);
        [central appendBytes:c length:46];
        [central appendData:nameData];
        count++;
        offset += block.length;
        task.done++;
        if (task.done % 16 == 0 || task.done == task.total) {
            dispatch_async(dispatch_get_main_queue(), ^{ [[MTCompressCenter shared] refreshHUD]; });
        }
    }

    if (failure) {
        @try { [fh closeFile]; } @catch (NSException *e) {}
        [[NSFileManager defaultManager] removeItemAtPath:dest error:NULL];
        if (err) *err = failure;
        return NO;
    }

    @try {
        [fh seekToFileOffset:offset];
        [fh writeData:central];
        uint64_t cdOff = offset;
        uint8_t e[22] = {0x50,0x4b,0x05,0x06, 0,0, 0,0};
        e[8] = (uint8_t)count; e[9] = (uint8_t)(count >> 8);
        e[10] = (uint8_t)count; e[11] = (uint8_t)(count >> 8);
        e[12] = (uint8_t)central.length; e[13] = (uint8_t)(central.length >> 8);
        e[14] = (uint8_t)(central.length >> 16); e[15] = (uint8_t)(central.length >> 24);
        e[16] = (uint8_t)cdOff; e[17] = (uint8_t)(cdOff >> 8);
        e[18] = (uint8_t)(cdOff >> 16); e[19] = (uint8_t)(cdOff >> 24);
        [fh seekToFileOffset:offset + central.length];
        [fh writeData:[NSData dataWithBytes:e length:22]];
        [fh closeFile];
    } @catch (NSException *ex) {
        if (err) *err = @"收尾写入失败";
        return NO;
    }
    return YES;
}

// ───────────── 外部工具 ─────────────

static NSString *MTFindTool(NSString *name) {
    NSArray *cands = @[[NSString stringWithFormat:@"/var/jb/usr/bin/%@", name],
                       [NSString stringWithFormat:@"/usr/bin/%@", name],
                       [NSString stringWithFormat:@"/var/jb/usr/local/bin/%@", name],
                       [NSString stringWithFormat:@"/usr/local/bin/%@", name],
                       [NSString stringWithFormat:@"/bin/%@", name]];
    for (NSString *p in cands) if ([[NSFileManager defaultManager] isExecutableFileAtPath:p]) return p;
    return name;
}

static BOOL MTRunExternal(NSString *cmd, MTCompressTask *task, NSString *countPrefix, NSString **err) {
    FILE *fp = popen(cmd.UTF8String, "r");
    if (!fp) { if (err) *err = @"无法启动压缩命令"; return NO; }
    char buf[4096];
    NSString *last = @"";
    while (fgets(buf, sizeof(buf), fp)) {
        if (task.cancelled) break;
        NSString *line = [NSString stringWithUTF8String:buf] ?: @"";
        last = line;
        if (countPrefix.length && [line hasPrefix:countPrefix]) {
            task.done++;
            dispatch_async(dispatch_get_main_queue(), ^{
                [[MTCompressCenter shared] refreshHUD];
            });
        }
    }
    int st = pclose(fp);
    if (task.cancelled) { if (err) *err = @"已停止"; return NO; }
    if (st != 0) { if (err) *err = last.length ? last : @"压缩命令失败"; return NO; }
    return YES;
}

static NSString *MTShellQuote(NSString *s) {
    return [NSString stringWithFormat:@"'%@'", [s stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"]];
}

// ───────────── 面板 ─────────────

@interface MTCompressPanel : NSObject
@property (nonatomic, weak) UIViewController *host;
@property (nonatomic, strong) UIView *mask;
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIView *dropList;
@property (nonatomic, copy) NSArray *dropTitles;
@property (nonatomic, copy) NSArray *dropValues;
@property (nonatomic, copy) NSArray *dropExts;
@property (nonatomic, weak) UIButton *dropAnchor;
@property (nonatomic, copy) NSArray<MTFileItem *> *items;
@property (nonatomic, copy) NSString *otherDir;
@end

@implementation MTCompressPanel

- (void)show {
    UIWindow *win = self.host.view.window;
    if (!win) return;
    MTFileItem *first = self.items.firstObject;
    NSString *baseName = self.items.count == 1 ? first.name : first.path.stringByDeletingLastPathComponent.lastPathComponent;
    NSString *parent = first.path.stringByDeletingLastPathComponent;

    UIView *mask = [[UIView alloc] initWithFrame:win.bounds];
    mask.tag = 9921;
    mask.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    self.mask = mask;

    CGFloat W = MIN(win.bounds.size.width * 0.9, 520);
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 0)];
    card.backgroundColor = [UIColor colorWithRed:0.19 green:0.19 blue:0.19 alpha:1.0];
    card.layer.cornerRadius = 6;
    card.tag = 99210;
    self.card = card;

    CGFloat x = 20, y = 18;
    UILabel *h = [[UILabel alloc] initWithFrame:CGRectMake(x, y, W - 40, 26)];
    h.text = @"创建压缩文件";
    h.font = [UIFont systemFontOfSize:20 weight:UIFontWeightMedium];
    h.textColor = [MTTheme text];
    [card addSubview:h];
    y += 42;

    [self label:@"文件名" card:card x:x y:y w:W - 40];
    y += 22;
    UITextField *fn = [[UITextField alloc] initWithFrame:CGRectMake(x, y, W - 40, 34)];
    fn.text = [baseName stringByAppendingString:@".zip"];
    fn.font = [UIFont systemFontOfSize:15];
    fn.textColor = [MTTheme text];
    fn.tintColor = [MTTheme accent];
    fn.tag = 99211;
    [card addSubview:fn];
    UIView *under = [[UIView alloc] initWithFrame:CGRectMake(x, y + 34, W - 40, 1.5)];
    under.backgroundColor = [UIColor colorWithRed:0.24 green:0.51 blue:0.96 alpha:1.0];
    [card addSubview:under];
    y += 46;

    [self label:@"格式" card:card x:x y:y w:(W - 40) / 2 - 8];
    [self label:@"压缩级别" card:card x:x + (W - 40) / 2 + 8 y:y w:(W - 40) / 2 - 8];
    y += 22;

    UIButton *fmtBtn = [self dropButton:CGRectMake(x, y, (W - 40) / 2 - 8, 34) title:@"zip  ▾" tag:99212];
    UIButton *lvBtn = [self dropButton:CGRectMake(x + (W - 40) / 2 + 8, y, (W - 40) / 2 - 8, 34) title:@"标准压缩  ▾" tag:99213];
    [card addSubview:fmtBtn];
    [card addSubview:lvBtn];
    y += 42;

    // 下拉选项在 dropTap: 里按按钮 tag 提供，这里不再使用 UIMenu
    fmtBtn.accessibilityValue = @"zip";
    lvBtn.accessibilityValue = @"6";

    [self label:@"密码（不加密请留空）" card:card x:x y:y w:W - 40];
    y += 22;
    UITextField *pw = [[UITextField alloc] initWithFrame:CGRectMake(x, y, W - 70, 34)];
    pw.font = [UIFont systemFontOfSize:15];
    pw.textColor = [MTTheme text];
    pw.secureTextEntry = YES;
    pw.tag = 99214;
    [card addSubview:pw];
    UILabel *dots = [[UILabel alloc] initWithFrame:CGRectMake(W - 62, y, 40, 34)];
    dots.text = @"•••";
    dots.textColor = [MTTheme textDim];
    dots.textAlignment = NSTextAlignmentRight;
    [card addSubview:dots];
    UIView *pwLine = [[UIView alloc] initWithFrame:CGRectMake(x, y + 34, W - 40, 0.5)];
    pwLine.backgroundColor = [UIColor colorWithWhite:0.42 alpha:1];
    [card addSubview:pwLine];
    y += 48;

    [self label:@"分卷大小" card:card x:x y:y w:W - 40];
    y += 22;
    UIButton *volBtn = [self dropButton:CGRectMake(x, y, 110, 34) title:@"无  ▾" tag:99215];
    [card addSubview:volBtn];
    UITextField *volMB = [[UITextField alloc] initWithFrame:CGRectMake(x + 124, y, 84, 34)];
    volMB.placeholder = @"";
    volMB.font = [UIFont systemFontOfSize:15];
    volMB.textColor = [MTTheme text];
    volMB.keyboardType = UIKeyboardTypeNumberPad;
    volMB.tag = 99216;
    [card addSubview:volMB];
    UILabel *mb = [[UILabel alloc] initWithFrame:CGRectMake(x + 214, y, 44, 34)];
    mb.text = @"MB";
    mb.font = [UIFont systemFontOfSize:14];
    mb.textColor = [MTTheme textDim];
    [card addSubview:mb];
    UIView *volLine = [[UIView alloc] initWithFrame:CGRectMake(x, y + 34, W - 40, 0.5)];
    volLine.backgroundColor = [UIColor colorWithWhite:0.42 alpha:1];
    [card addSubview:volLine];
    volBtn.accessibilityValue = @"";

    y += 46;

    NSArray *swTitles = @[@"压缩后删除源文件", @"压缩到另一窗口路径"];
    for (NSInteger i = 0; i < swTitles.count; i++) {
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(x, y, W - 90, 34)];
        l.text = swTitles[i];
        l.font = [UIFont systemFontOfSize:15];
        l.textColor = [MTTheme text];
        [card addSubview:l];
        UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(W - 20 - 51, y + 2, 51, 31)];
        sw.onTintColor = [MTTheme accent];
        sw.tag = 99217 + i;
        sw.on = NO;
        [card addSubview:sw];
        y += 46;
    }

    UIButton *cancel = [UIButton buttonWithType:UIButtonTypeSystem];
    cancel.frame = CGRectMake(W - 176, y + 8, 74, 40);
    [cancel setTitle:@"取消" forState:UIControlStateNormal];
    [cancel setTitleColor:[UIColor colorWithRed:0.24 green:0.51 blue:0.96 alpha:1] forState:UIControlStateNormal];
    cancel.titleLabel.font = [UIFont systemFontOfSize:16];
    cancel.tag = 99220;
    [cancel addTarget:self action:@selector(dismiss) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:cancel];

    UIButton *ok = [UIButton buttonWithType:UIButtonTypeSystem];
    ok.frame = CGRectMake(W - 96, y + 8, 74, 40);
    [ok setTitle:@"确定" forState:UIControlStateNormal];
    [ok setTitleColor:[UIColor colorWithRed:0.24 green:0.51 blue:0.96 alpha:1] forState:UIControlStateNormal];
    ok.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    ok.tag = 99221;
    [ok addTarget:self action:@selector(confirm:) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:ok];
    y = y + 54;

    card.frame = CGRectMake((win.bounds.size.width - W) / 2.0,
                            MAX(60, (win.bounds.size.height - y) / 2.0 - 20), W, y);
    [mask addSubview:card];
    // 入场：背景淡入 + 卡片轻微放大回弹（与 App 其它面板一致）
    mask.alpha = 0.0;
    card.alpha = 0.0;
    card.transform = CGAffineTransformMakeScale(0.90, 0.90);
    [win addSubview:mask];
    [UIView animateWithDuration:0.16 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        mask.alpha = 1.0;
    } completion:nil];
    [UIView animateWithDuration:0.34 delay:0.03 usingSpringWithDamping:0.82 initialSpringVelocity:0.35
                         options:UIViewAnimationOptionCurveEaseOut animations:^{
        card.alpha = 1.0;
        card.transform = CGAffineTransformIdentity;
    } completion:nil];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(maskTap:)];
    tap.cancelsTouchesInView = NO;   // 关键：不要取消卡片内按钮的触摸，否则 zip ▾ / 压缩级别 ▾ 等点了没反应
    [mask addGestureRecognizer:tap];

    objc_setAssociatedObject(mask, "panel", self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(mask, "parent", parent, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (UILabel *)label:(NSString *)t card:(UIView *)card x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(x, y, w, 18)];
    l.text = t;
    l.font = [UIFont systemFontOfSize:14];
    l.textColor = [MTTheme text];
    [card addSubview:l];
    return l;
}

- (UIButton *)dropButton:(CGRect)r title:(NSString *)t tag:(NSInteger)tag {
    // 不用 UIButton.menu（部分系统/自定义手势嵌套下 primary action 不触发），改成自绘下拉
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = r;
    [b setTitle:t forState:UIControlStateNormal];
    [b setTitleColor:[MTTheme text] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:15];
    b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    b.tag = tag;
    [b addTarget:self action:@selector(dropTap:) forControlEvents:UIControlEventTouchUpInside];
    return b;
}

#pragma mark - 自绘下拉

- (void)dropTap:(UIButton *)b {
    [self closeDropList];
    NSArray *titles = nil, *values = nil, *exts = nil;
    if (b.tag == 99212) {
        titles = @[@"zip", @"7z", @"tar", @"tar.gz", @"tar.xz", @"tar.bz2", @"gzip", @"xz"];
        values = titles;
        exts = @[@".zip", @".7z", @".tar", @".tar.gz", @".tar.xz", @".tar.bz2", @".gz", @".xz"];
    } else if (b.tag == 99213) {
        titles = @[@"仅存储", @"极速压缩", @"快速压缩", @"标准压缩", @"最大压缩", @"极限压缩", @"IPA 模式"];
        values = @[@0, @1, @3, @6, @9, @9, @(-1)];
    } else if (b.tag == 99215) {
        titles = @[@"无", @"10 MB", @"25 MB", @"50 MB", @"100 MB", @"自定义…"];
        values = @[@"", @"10", @"25", @"50", @"100", @"custom"];
    }
    if (!titles.count) return;
    self.dropAnchor = b;
    self.dropTitles = titles;
    self.dropValues = values;
    self.dropExts = exts;
    [self showDropListBelow:b];
}

- (void)showDropListBelow:(UIButton *)b {
    UIView *mask = self.mask;
    CGRect ar = [self.card convertRect:b.frame toView:mask];
    CGFloat listW = MAX(CGRectGetWidth(ar), 170);
    CGFloat rowH = 40;
    CGFloat maxH = MIN(320, mask.bounds.size.height - 100);
    CGFloat fullH = rowH * self.dropTitles.count;
    CGFloat listH = MIN(fullH, maxH);
    CGFloat x = MIN(CGRectGetMinX(ar), CGRectGetMaxX(mask.bounds) - listW - 8);
    x = MAX(8, x);
    CGFloat y = CGRectGetMaxY(ar) + 4;
    if (y + listH > CGRectGetMaxY(mask.bounds) - 20) y = CGRectGetMinY(ar) - listH - 4;

    UIView *list = [[UIView alloc] initWithFrame:CGRectMake(x, y, listW, listH)];
    list.backgroundColor = [UIColor colorWithRed:0.16 green:0.16 blue:0.16 alpha:0.98];
    list.layer.cornerRadius = 8;
    list.layer.borderWidth = 0.5;
    list.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.12].CGColor;
    list.clipsToBounds = YES;

    UIScrollView *sv = nil;
    if (fullH > listH) {
        sv = [[UIScrollView alloc] initWithFrame:list.bounds];
        sv.contentSize = CGSizeMake(listW, fullH);
        sv.showsVerticalScrollIndicator = YES;
        [list addSubview:sv];
    }
    UIView *host = sv ? (UIView *)sv : list;
    for (NSInteger i = 0; i < (NSInteger)self.dropTitles.count; i++) {
        UIButton *row = [UIButton buttonWithType:UIButtonTypeCustom];
        row.frame = CGRectMake(0, i * rowH, listW, rowH);
        row.tag = i;
        row.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        [row setTitle:[@"  " stringByAppendingString:self.dropTitles[i]] forState:UIControlStateNormal];
        [row setTitleColor:[MTTheme text] forState:UIControlStateNormal];
        row.titleLabel.font = [UIFont systemFontOfSize:15];
        [row addTarget:self action:@selector(dropRowTap:) forControlEvents:UIControlEventTouchUpInside];
        UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(12, rowH - 0.5, listW - 24, 0.5)];
        sep.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
        sep.tag = 8000 + i;
        [row addSubview:sep];
        [host addSubview:row];
    }
    [mask addSubview:list];
    self.dropList = list;
    list.alpha = 0;
    [UIView animateWithDuration:0.12 animations:^{ list.alpha = 1; }];
}

- (void)dropRowTap:(UIButton *)row {
    UIButton *anchor = self.dropAnchor;
    NSInteger i = row.tag;
    if (!anchor || i < 0 || i >= (NSInteger)self.dropTitles.count) { [self closeDropList]; return; }
    NSString *title = self.dropTitles[i];
    id value = self.dropValues[i];
    if (anchor.tag == 99212) {
        anchor.accessibilityValue = value;
        [anchor setTitle:[title stringByAppendingString:@"  ▾"] forState:UIControlStateNormal];
        UITextField *fn = (UITextField *)[self.card viewWithTag:99211];
        NSString *base = [fn.text stringByDeletingPathExtension];
        NSString *ext = self.dropExts.count > i ? self.dropExts[i] : [@"." stringByAppendingString:title];
        if (base.length) fn.text = [base stringByAppendingString:ext];
    } else if (anchor.tag == 99213) {
        anchor.accessibilityValue = [NSString stringWithFormat:@"%ld", (long)[value integerValue]];
        [anchor setTitle:[title stringByAppendingString:@"  ▾"] forState:UIControlStateNormal];
    } else if (anchor.tag == 99215) {
        anchor.accessibilityValue = value;
        [anchor setTitle:[title stringByAppendingString:@"  ▾"] forState:UIControlStateNormal];
        UITextField *vol = (UITextField *)[self.card viewWithTag:99216];
        if ([value isEqualToString:@"custom"]) vol.text = @"";
        else vol.text = value;
    }
    [self closeDropList];
}

- (void)closeDropList {
    UIView *l = self.dropList;
    self.dropList = nil;
    if (l) [l removeFromSuperview];
    self.dropAnchor = nil;
}

- (void)maskTap:(UITapGestureRecognizer *)g {
    CGPoint p = [g locationInView:self.mask];
    if (self.dropList) {
        if (CGRectContainsPoint(self.dropList.frame, p)) return;   // 点在下拉列表上：交给行按钮
        [self closeDropList];                                       // 点别处只收起下拉，不关面板
        return;
    }
    if (self.card && CGRectContainsPoint(self.card.frame, p)) return;   // 点在卡片上：交给里面的按钮/输入框
    [self dismiss];
}

- (void)dismiss {
    [self closeDropList];
    [[MTCompressCenter shared] releasePanel:self];
    UIView *m = self.mask;
    UIView *c = self.card;
    [UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        m.alpha = 0.0;
        c.alpha = 0.0;
        c.transform = CGAffineTransformMakeScale(0.94, 0.94);
    } completion:^(BOOL f) {
        c.transform = CGAffineTransformIdentity;
        [m removeFromSuperview];
    }];
}

- (void)confirm:(UIButton *)b {
    UITextField *fn = (UITextField *)[self.card viewWithTag:99211];
    UIButton *fmtBtn = (UIButton *)[self.card viewWithTag:99212];
    UIButton *lvBtn = (UIButton *)[self.card viewWithTag:99213];
    UITextField *pw = (UITextField *)[self.card viewWithTag:99214];
    UIButton *volBtn = (UIButton *)[self.card viewWithTag:99215];
    UITextField *volMB = (UITextField *)[self.card viewWithTag:99216];
    UISwitch *swDel = (UISwitch *)[self.card viewWithTag:99217];
    UISwitch *swOther = (UISwitch *)[self.card viewWithTag:99218];
    [self.card endEditing:YES];

    NSString *name = [fn.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (!name.length) name = @"archive.zip";
    if (![name containsString:@"."]) name = [name stringByAppendingString:@".zip"];
    NSString *fmt = fmtBtn.accessibilityValue ?: @"zip";
    NSInteger lv = lvBtn.accessibilityValue.length ? [lvBtn.accessibilityValue integerValue] : 6;
    NSString *password = pw.text ?: @"";
    NSInteger vol = 0;
    NSString *vv = volBtn.accessibilityValue;
    if ([vv isEqualToString:@"custom"]) vol = [volMB.text integerValue];
    else if (vv.length) vol = [vv integerValue];

    MTFileItem *first = self.items.firstObject;
    NSString *destDir = first.path.stringByDeletingLastPathComponent;
    if (swOther.on) {
        if (!self.otherDir.length) {
            [MTAlertCenter showWithTitle:@"无法压缩到另一窗口"
                                  message:@"另一栏当前目录和这一栏是同一个目录（或还在压缩包内）。\n请把另一栏切到别的文件夹再试。"];
            return;
        }
        destDir = self.otherDir;
    }
    NSString *dest = [destDir stringByAppendingPathComponent:name];
    if ([[NSFileManager defaultManager] fileExistsAtPath:dest]) {
        NSString *base = [name stringByDeletingPathExtension];
        NSString *ext = name.pathExtension;
        dest = [destDir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%ld.%@", base, (long)[[NSDate date] timeIntervalSince1970], ext]];
    }

    // 7z / tar 等加密或分卷走外部；zip 无密码无分卷走自研
    NSString *parent = first.path.stringByDeletingLastPathComponent;
    (void)parent;
    [self dismiss];
    [[MTCompressCenter shared] startTaskNamed:name format:fmt dest:dest level:lv password:password
                                      volumeMB:vol deleteSource:swDel.on items:self.items];
}

@end

// ───────────── 后台任务列表 ─────────────

@interface MTTasksViewController : UIViewController
@end

@implementation MTTasksViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [MTTheme bg];
    CGFloat W = [UIScreen mainScreen].bounds.size.width;
    UIView *nav = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 88)];
    nav.backgroundColor = [MTTheme topBarColor];
    [self.view addSubview:nav];
    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(16, 44, W - 80, 30)];
    t.text = @"后台任务";
    t.font = [UIFont boldSystemFontOfSize:17];
    t.textColor = [MTTheme text];
    [nav addSubview:t];
    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.frame = CGRectMake(W - 70, 44, 60, 30);
    [close setTitle:@"关闭" forState:UIControlStateNormal];
    [close addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [nav addSubview:close];

    UIScrollView *sv = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 88, W, self.view.bounds.size.height - 88)];
    [self.view addSubview:sv];
    CGFloat y = 12;
    NSArray *tasks = [MTCompressCenter shared].allTasks;
    if (!tasks.count) {
        UILabel *empty = [[UILabel alloc] initWithFrame:CGRectMake(16, 80, W - 32, 40)];
        empty.text = @"还没有压缩任务";
        empty.textAlignment = NSTextAlignmentCenter;
        empty.textColor = [MTTheme textDim];
        empty.font = [UIFont systemFontOfSize:14];
        [sv addSubview:empty];
    }
    for (MTCompressTask *task in tasks) {
        UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, y, W, 62)];
        UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(16, 8, W - 32, 20)];
        name.text = task.title;
        name.font = [UIFont systemFontOfSize:15];
        name.textColor = [MTTheme text];
        [row addSubview:name];
        UILabel *st = [[UILabel alloc] initWithFrame:CGRectMake(16, 30, W - 32, 16)];
        NSString *stateText = @"等待中";
        if (task.state == 1) stateText = [NSString stringWithFormat:@"压缩中 %.0f%%（%lu/%lu）", task.fraction * 100, (unsigned long)task.done, (unsigned long)task.total];
        else if (task.state == 2) stateText = @"已完成";
        else if (task.state == 3) stateText = [NSString stringWithFormat:@"失败：%@", task.message ?: @""];
        else if (task.state == 4) stateText = @"已停止";
        st.text = stateText;
        st.font = [UIFont systemFontOfSize:12];
        st.textColor = [MTTheme textDim];
        [row addSubview:st];
        UIView *line = [[UIView alloc] initWithFrame:CGRectMake(16, 61.5, W - 16, 0.5)];
        line.backgroundColor = [MTTheme listDividerColor];
        [row addSubview:line];
        [sv addSubview:row];
        y += 62;
    }
    sv.contentSize = CGSizeMake(W, y + 20);
    MTAutoresizeForResize(self.view, YES);
}

- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
@end

// ───────────── 中心实现 ─────────────

@interface MTCompressCenter ()
@property (nonatomic, strong) NSMutableArray<MTCompressTask *> *tasks;
@property (nonatomic, strong) NSMutableArray<MTCompressPanel *> *panels;
@property (nonatomic, strong) MTCompressTask *current;
@property (nonatomic, strong) dispatch_queue_t queue;
@property (nonatomic, strong) UIView *hud;
@property (nonatomic, strong) UILabel *hudTitle;
@property (nonatomic, strong) UILabel *hudDetail;
@property (nonatomic, strong) UIView *hudBar;
@property (nonatomic, strong) UILabel *hudPct;
- (void)refreshHUD;
- (NSArray *)allTasks;
@end

@implementation MTCompressCenter

+ (instancetype)shared {
    static MTCompressCenter *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [[MTCompressCenter alloc] init]; });
    return s;
}

- (instancetype)init {
    self = [super init];
    _tasks = [NSMutableArray array];
    _panels = [NSMutableArray array];
    _queue = dispatch_queue_create("mt.compress", DISPATCH_QUEUE_SERIAL);
    return self;
}

+ (BOOL)hasRunningTask {
    MTCompressTask *t = [MTCompressCenter shared].current;
    return t && t.state == 1;
}

- (NSArray *)allTasks {
    @synchronized (self) { return [self.tasks copy]; }
}

+ (void)presentPanelFrom:(UIViewController *)vc items:(NSArray<MTFileItem *> *)items otherDir:(NSString *)otherDir {
    if (!items.count) return;
    MTCompressPanel *p = [[MTCompressPanel alloc] init];
    p.host = vc;
    p.items = items;
    p.otherDir = otherDir;
    [[MTCompressCenter shared].panels addObject:p];
    [p show];
}

+ (void)presentPanelFrom:(UIViewController *)vc items:(NSArray<MTFileItem *> *)items {
    [self presentPanelFrom:vc items:items otherDir:nil];
}

+ (void)presentTasksFrom:(UIViewController *)vc {
    MTTasksViewController *t = [[MTTasksViewController alloc] init];
    t.modalPresentationStyle = UIModalPresentationFullScreen;
    [vc presentViewController:t animated:YES completion:nil];
}

#pragma mark - 任务

- (void)startTaskNamed:(NSString *)name format:(NSString *)format dest:(NSString *)dest level:(NSInteger)level
               password:(NSString *)password volumeMB:(NSInteger)volumeMB deleteSource:(BOOL)deleteSource
                  items:(NSArray<MTFileItem *> *)items {
    MTCompressTask *task = [[MTCompressTask alloc] init];
    task.title = name;
    task.destPath = dest;
    task.format = format;
    task.level = level;
    task.password = password;
    task.volumeMB = volumeMB;
    task.deleteSource = deleteSource;
    task.state = 0;
    task.startedAt = [NSDate date];
    @synchronized (self) {
        [self.tasks insertObject:task atIndex:0];
        self.current = task;
    }

    // 统计文件数
    __block NSUInteger total = 0;
    NSString *parent = items.firstObject.path.stringByDeletingLastPathComponent;
    NSFileManager *fm = [NSFileManager defaultManager];
    for (MTFileItem *it in items) {
        BOOL isDir = NO;
        [fm fileExistsAtPath:it.path isDirectory:&isDir];
        if (isDir) {
            NSDirectoryEnumerator *en = [fm enumeratorAtPath:it.path];
            for (NSString *sub in en) {
                BOOL d = NO;
                [fm fileExistsAtPath:[it.path stringByAppendingPathComponent:sub] isDirectory:&d];
                if (!d) total++;
            }
        } else {
            total++;
        }
    }
    task.total = MAX(total, 1);
    if (total == 0) { task.state = 3; task.message = @"没有可压缩的文件"; [self finishTask]; return; }

    [self showHUDForTask:task];
    dispatch_async(self.queue, ^{
        task.state = 1;
        dispatch_async(dispatch_get_main_queue(), ^{ [self refreshHUD]; });
        NSString *err = nil;
        BOOL ok = [self runTask:task parent:parent items:items error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (task.state == 1) {
                task.state = ok ? 2 : (task.cancelled ? 4 : 3);
                task.message = ok ? nil : err;
                if (ok) task.done = task.total;
            }
            [self refreshHUD];
            if (task.state == 2 || task.state == 3) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [self hideHUD];
                });
            }
            if (ok) {
                [[NSNotificationCenter defaultCenter] postNotificationName:@"MTCompressDidFinish"
                                                                    object:task.destPath];
            }
            if (task.deleteSource && ok) {
                for (MTFileItem *it in items) [[NSFileManager defaultManager] removeItemAtPath:it.path error:NULL];
            }
            [self finishTask];
        });
    });
}

- (void)finishTask {
    @synchronized (self) { self.current = nil; }
}


// 分卷：把打包好的整包按 volumeMB 切成 dest.001 / dest.002 …，再删掉整包
static BOOL MTVolumeSplitFile(NSString *src, NSString *dest, NSInteger volumeMB, NSString **err) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSNumber *sizeNum = nil;
    [fm attributesOfItemAtPath:src error:nil];
    NSDictionary *at = [fm attributesOfItemAtPath:src error:nil];
    sizeNum = at[NSFileSize];
    unsigned long long total = [sizeNum unsignedLongLongValue];
    unsigned long long chunk = (unsigned long long)MAX(1, volumeMB) * 1024ULL * 1024ULL;
    if (total == 0) { if (err) *err = @"源文件为空，无法分卷"; return NO; }
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:src];
    if (!fh) { if (err) *err = @"读不到待分卷文件"; return NO; }
    NSUInteger parts = (NSUInteger)((total + chunk - 1) / chunk);
    for (NSUInteger i = 0; i < parts; i++) {
        unsigned long long left = total - (unsigned long long)i * chunk;
        NSUInteger n = (NSUInteger)MIN(chunk, left);
        NSData *d = [fh readDataOfLength:n];
        if (d.length == 0) break;
        NSString *part = [dest stringByAppendingFormat:@".%03lu", (unsigned long)(i + 1)];
        if (![d writeToFile:part atomically:YES]) {
            [fh closeFile];
            if (err) *err = [NSString stringWithFormat:@"写分卷失败：%@", part.lastPathComponent];
            return NO;
        }
    }
    [fh closeFile];
    [fm removeItemAtPath:src error:nil];
    return YES;
}

- (BOOL)runTask:(MTCompressTask *)task parent:(NSString *)parent items:(NSArray<MTFileItem *> *)items error:(NSString **)err {
    // 分卷：内建实现（打包到临时文件 → 切片），不再依赖设备上并不存在的 zip/7z 命令
    if (task.volumeMB > 0) {
        NSString *finalDest = task.destPath;
        NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:
                         [NSString stringWithFormat:@"mtvol-%ld-%@", (long)[[NSDate date] timeIntervalSince1970], finalDest.lastPathComponent]];
        NSInteger vol = task.volumeMB;
        task.destPath = tmp;
        task.volumeMB = 0;
        BOOL ok = [self runTask:task parent:parent items:items error:err];
        task.destPath = finalDest;
        task.volumeMB = vol;
        if (!ok) { [[NSFileManager defaultManager] removeItemAtPath:tmp error:nil]; return NO; }
        BOOL split = MTVolumeSplitFile(tmp, finalDest, vol, err);
        if (!split) [[NSFileManager defaultManager] removeItemAtPath:tmp error:nil];
        task.done = task.total;
        return split;
    }
    NSString *dest = task.destPath;
    if ([task.format isEqualToString:@"zip"] && task.volumeMB == 0) {
        NSMutableArray *files = [NSMutableArray array];
        NSFileManager *fm = [NSFileManager defaultManager];
        for (MTFileItem *it in items) {
            BOOL isDir = NO;
            [fm fileExistsAtPath:it.path isDirectory:&isDir];
            if (!isDir) {
                [files addObject:@{@"path": it.path, @"name": it.name}];
                continue;
            }
            NSDirectoryEnumerator *en = [fm enumeratorAtPath:it.path];
            for (NSString *sub in en) {
                BOOL d = NO;
                NSString *full = [it.path stringByAppendingPathComponent:sub];
                [fm fileExistsAtPath:full isDirectory:&d];
                if (!d) [files addObject:@{@"path": full, @"name": [it.name stringByAppendingPathComponent:sub]}];
            }
        }
        return MTZipPackFiles(files, dest, task.level, task, task.password, err);
    }

    // tar.xz / xz：先用 libarchive 写 tar（或直接取源文件），再用 liblzma 压成 xz
    if ([task.format isEqualToString:@"tar.xz"] || [task.format isEqualToString:@"xz"]) {
        if ([task.format isEqualToString:@"xz"] && items.count != 1) {
            if (err) *err = @"xz 只能压缩单个文件，请改用 tar.xz";
            return NO;
        }
        NSString *tmp = nil;
        if ([task.format isEqualToString:@"tar.xz"]) {
            tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:@"mtpack.tar"];
            NSMutableArray *files = [NSMutableArray array];
            NSFileManager *fm = [NSFileManager defaultManager];
            for (MTFileItem *it in items) {
                BOOL isDir = NO;
                [fm fileExistsAtPath:it.path isDirectory:&isDir];
                if (!isDir) { [files addObject:@{@"path": it.path, @"name": it.name}]; continue; }
                NSDirectoryEnumerator *en = [fm enumeratorAtPath:it.path];
                for (NSString *sub in en) {
                    BOOL d = NO;
                    NSString *full = [it.path stringByAppendingPathComponent:sub];
                    [fm fileExistsAtPath:full isDirectory:&d];
                    if (!d) [files addObject:@{@"path": full, @"name": [it.name stringByAppendingPathComponent:sub]}];
                }
            }
            if (!MTLibarchivePack(files, tmp, @"tar", task.level, task, err)) return NO;
        } else {
            tmp = items.firstObject.path;
        }
        BOOL ok = MTXZCompressFile(tmp, dest, task.level, err);
        if (tmp != items.firstObject.path) [[NSFileManager defaultManager] removeItemAtPath:tmp error:NULL];
        task.done = task.total;
        return ok;
    }

    // 其它格式不再依赖设备上的 zip/7z/tar 命令，直接用内置 libarchive 写包
    NSArray *nativeFormats = @[@"7z", @"tar", @"tar.gz", @"tar.bz2", @"gzip"];
    if ([nativeFormats containsObject:task.format] && !task.password.length && task.volumeMB == 0) {
        if (([task.format isEqualToString:@"gzip"] || [task.format isEqualToString:@"xz"]) && items.count != 1) {
            if (err) *err = @"gzip/xz 只能压缩单个文件，请先打包成 tar.gz/tar.xz";
            return NO;
        }
        NSMutableArray *files = [NSMutableArray array];
        NSFileManager *fm = [NSFileManager defaultManager];
        for (MTFileItem *it in items) {
            BOOL isDir = NO;
            [fm fileExistsAtPath:it.path isDirectory:&isDir];
            if (!isDir) {
                NSString *arcName = it.name;
                if (([task.format isEqualToString:@"gzip"])) arcName = it.name.stringByDeletingPathExtension;
                [files addObject:@{@"path": it.path, @"name": arcName}];
                continue;
            }
            NSDirectoryEnumerator *en = [fm enumeratorAtPath:it.path];
            for (NSString *sub in en) {
                BOOL d = NO;
                NSString *full = [it.path stringByAppendingPathComponent:sub];
                [fm fileExistsAtPath:full isDirectory:&d];
                if (!d) [files addObject:@{@"path": full, @"name": [it.name stringByAppendingPathComponent:sub]}];
            }
        }
        return MTLibarchivePack(files, dest, task.format, task.level, task, err);
    }

    // 外部工具
    NSString *tool = @"zip";
    NSMutableString *cmd = [NSMutableString string];
    [cmd appendString:@"cd "];
    [cmd appendString:MTShellQuote(parent)];
    [cmd appendString:@" && "];

    NSMutableArray *names = [NSMutableArray array];
    for (MTFileItem *it in items) [names addObject:MTShellQuote(it.name)];
    NSString *namesJoined = [names componentsJoinedByString:@" "];

    if ([task.format isEqualToString:@"zip"]) {
        [cmd appendFormat:@"%@ -r -q", MTShellQuote(MTFindTool(@"zip"))];
        if (task.password.length) [cmd appendFormat:@" -P %@", MTShellQuote(task.password)];
        if (task.volumeMB > 0) [cmd appendFormat:@" -s %ldm", (long)task.volumeMB];
        [cmd appendFormat:@" %@ %@", MTShellQuote(dest), namesJoined];
        return MTRunExternal(cmd, task, @"  adding:", err);
    }
    if ([task.format isEqualToString:@"7z"]) {
        tool = MTFindTool(@"7z");
        if (![[NSFileManager defaultManager] isExecutableFileAtPath:tool]) {
            if (err) *err = @"设备上没有 7z 命令，无法创建 7z 加密包。请改用 zip（内置加密），或在 Sileo 装 p7zip 后重试。";
            return NO;
        }
        if (task.password.length) [cmd appendFormat:@"%@ a -y -p%@ %@ %@", MTShellQuote(tool), MTShellQuote(task.password), MTShellQuote(dest), namesJoined];
        else [cmd appendFormat:@"%@ a -y %@ %@", MTShellQuote(tool), MTShellQuote(dest), namesJoined];
        return MTRunExternal(cmd, task, @"+", err);
    }
    if ([task.format isEqualToString:@"tar"]) {
        [cmd appendFormat:@"%@ -cf %@ %@", MTShellQuote(MTFindTool(@"tar")), MTShellQuote(dest), namesJoined];
        return MTRunExternal(cmd, task, nil, err);
    }
    if ([task.format isEqualToString:@"tar.gz"]) {
        [cmd appendFormat:@"%@ -czf %@ %@", MTShellQuote(MTFindTool(@"tar")), MTShellQuote(dest), namesJoined];
        return MTRunExternal(cmd, task, nil, err);
    }
    if ([task.format isEqualToString:@"tar.bz2"]) {
        [cmd appendFormat:@"%@ -cjf %@ %@", MTShellQuote(MTFindTool(@"tar")), MTShellQuote(dest), namesJoined];
        return MTRunExternal(cmd, task, nil, err);
    }
    if ([task.format isEqualToString:@"tar.xz"]) {
        [cmd appendFormat:@"%@ -cJf %@ %@", MTShellQuote(MTFindTool(@"tar")), MTShellQuote(dest), namesJoined];
        return MTRunExternal(cmd, task, nil, err);
    }
    if ([task.format isEqualToString:@"tar.zst"]) {
        [cmd appendFormat:@"%@ --zstd -cf %@ %@", MTShellQuote(MTFindTool(@"tar")), MTShellQuote(dest), namesJoined];
        return MTRunExternal(cmd, task, nil, err);
    }
    if ([task.format isEqualToString:@"tar.lz4"]) {
        [cmd appendFormat:@"%@ --lz4 -cf %@ %@", MTShellQuote(MTFindTool(@"tar")), MTShellQuote(dest), namesJoined];
        return MTRunExternal(cmd, task, nil, err);
    }
    if (err) *err = @"不支持的格式";
    return NO;
}



// liblzma 单线程 xz 压缩（不依赖 libarchive 的 MT 编码器）
static BOOL MTXZCompressFile(NSString *src, NSString *dest, NSInteger level, NSString **err) {
    NSData *data = [NSData dataWithContentsOfFile:src options:NSDataReadingMappedIfSafe error:NULL];
    if (!data) { if (err) *err = @"读不到源文件"; return NO; }
    lzma_stream strm = LZMA_STREAM_INIT;
    if (lzma_easy_encoder(&strm, (uint32_t)MAX(0, MIN(9, level)), LZMA_CHECK_CRC64) != LZMA_OK) {
        if (err) *err = @"xz 编码器初始化失败"; return NO;
    }
    size_t outCap = data.length + data.length / 2 + 65536;
    NSMutableData *out = [NSMutableData dataWithLength:outCap];
    strm.next_in = data.bytes; strm.avail_in = data.length;
    strm.next_out = out.mutableBytes; strm.avail_out = outCap;
    lzma_ret rc = lzma_code(&strm, LZMA_FINISH);
    lzma_end(&strm);
    if (rc != LZMA_STREAM_END) { if (err) *err = @"xz 压缩失败"; return NO; }
    out.length = outCap - strm.avail_out;
    return [out writeToFile:dest atomically:YES];
}

// ───────────── libarchive 原生打包（zip/7z/tar/tar.gz/tar.bz2/tar.xz/gzip/xz）─────────────
static BOOL MTLibarchivePack(NSArray<NSDictionary *> *files, NSString *dest, NSString *format,
                             NSInteger level, MTCompressTask *task, NSString **err) {
    struct archive *a = archive_write_new();
    if (!a) { if (err) *err = @"无法初始化压缩引擎"; return NO; }
    int rc = ARCHIVE_OK;
    if ([format isEqualToString:@"7z"]) rc = archive_write_set_format_7zip(a);
    else if ([format isEqualToString:@"tar"] || [format hasPrefix:@"tar."]) rc = archive_write_set_format_pax_restricted(a);
    else if ([format isEqualToString:@"gzip"] || [format isEqualToString:@"xz"]) rc = archive_write_set_format_raw(a);
    else rc = archive_write_set_format_zip(a);

    if ([format hasSuffix:@".gz"] || [format isEqualToString:@"gzip"]) archive_write_add_filter_gzip(a);
    else if ([format hasSuffix:@".bz2"]) archive_write_add_filter_bzip2(a);
    else if ([format hasSuffix:@".xz"] || [format isEqualToString:@"xz"]) archive_write_add_filter_xz(a);

    int lvl = (int)MAX(0, MIN(9, level));
    char lv[8]; snprintf(lv, sizeof(lv), "%d", lvl);
    archive_write_set_options(a, [[NSString stringWithFormat:@"compression-level=%d", lvl] UTF8String]);
    (void)lv;

    if (rc != ARCHIVE_OK || archive_write_open_filename(a, dest.fileSystemRepresentation) != ARCHIVE_OK) {
        if (err) *err = [NSString stringWithUTF8String:archive_error_string(a) ?: "无法创建压缩包"];
        archive_write_free(a);
        return NO;
    }

    BOOL failed = NO;
    NSString *why = nil;
    for (NSDictionary *f in files) {
        if (task.cancelled) { failed = YES; why = @"已停止"; break; }
        NSString *path = f[@"path"], *name = f[@"name"];
        NSDictionary *st = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
        if (!st) { failed = YES; why = [NSString stringWithFormat:@"读不到 %@", name]; break; }
        struct archive_entry *e = archive_entry_new();
        archive_entry_set_pathname(e, name.UTF8String);
        archive_entry_set_size(e, [st[NSFileSize] longLongValue]);
        archive_entry_set_filetype(e, AE_IFREG);
        archive_entry_set_perm(e, 0644);
        NSDate *md = st[NSFileModificationDate];
        if (md) archive_entry_set_mtime(e, (time_t)md.timeIntervalSince1970, 0);
        if (archive_write_header(a, e) != ARCHIVE_OK) {
            why = [NSString stringWithUTF8String:archive_error_string(a) ?: "写入头失败"];
            archive_entry_free(e);
            failed = YES; break;
        }
        NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:path];
        if (!fh) { archive_entry_free(e); failed = YES; why = [NSString stringWithFormat:@"读不到 %@", name]; break; }
        @try {
            while (YES) {
                @autoreleasepool {
                    NSData *chunk = [fh readDataOfLength:1 << 20];
                    if (!chunk.length) break;
                    if (archive_write_data(a, chunk.bytes, chunk.length) < 0) {
                        why = [NSString stringWithUTF8String:archive_error_string(a) ?: "写入失败"];
                        failed = YES;
                    }
                }
                if (failed) break;
            }
            [fh closeFile];
        } @catch (NSException *ex) { failed = YES; why = ex.reason ?: @"读取异常"; }
        archive_entry_free(e);
        if (failed) break;
        task.done++;
        if (task.done % 8 == 0 || task.done == task.total) {
            dispatch_async(dispatch_get_main_queue(), ^{ [[MTCompressCenter shared] refreshHUD]; });
        }
    }

    archive_write_close(a);
    archive_write_free(a);
    if (failed) {
        [[NSFileManager defaultManager] removeItemAtPath:dest error:NULL];
        if (err) *err = why ?: @"压缩失败";
        return NO;
    }
    return YES;
}

#pragma mark - HUD

- (void)showHUDForTask:(MTCompressTask *)task {
    UIWindow *win = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows) {
            if (w.isKeyWindow) { win = w; break; }
        }
        if (win) break;
    }
    if (!win) return;
    [self hideHUD];
    UIView *hud = [[UIView alloc] initWithFrame:CGRectMake(0, 0, MIN(win.bounds.size.width - 48, 400), 148)];
    hud.backgroundColor = [UIColor colorWithRed:0.16 green:0.16 blue:0.16 alpha:0.97];
    hud.layer.cornerRadius = 10;
    hud.tag = 9923;
    hud.center = CGPointMake(win.bounds.size.width / 2, win.bounds.size.height / 2);

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(18, 16, hud.bounds.size.width - 36, 22)];
    title.font = [UIFont boldSystemFontOfSize:16];
    title.textColor = [MTTheme text];
    [hud addSubview:title];

    UILabel *detail = [[UILabel alloc] initWithFrame:CGRectMake(18, 42, hud.bounds.size.width - 36, 18)];
    detail.font = [UIFont systemFontOfSize:12];
    detail.textColor = [MTTheme textDim];
    [hud addSubview:detail];

    UIView *barBg = [[UIView alloc] initWithFrame:CGRectMake(18, 72, hud.bounds.size.width - 36, 4)];
    barBg.backgroundColor = [UIColor colorWithWhite:1 alpha:0.14];
    barBg.layer.cornerRadius = 2;
    [hud addSubview:barBg];
    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(18, 72, 0, 4)];
    bar.backgroundColor = [UIColor colorWithRed:0.24 green:0.51 blue:0.96 alpha:1];
    bar.layer.cornerRadius = 2;
    [hud addSubview:bar];

    UIButton *stop = [UIButton buttonWithType:UIButtonTypeSystem];
    stop.frame = CGRectMake(hud.bounds.size.width - 160, 104, 70, 34);
    [stop setTitle:@"停止" forState:UIControlStateNormal];
    stop.titleLabel.font = [UIFont systemFontOfSize:14];
    [stop addTarget:self action:@selector(stopTapped:) forControlEvents:UIControlEventTouchUpInside];
    [hud addSubview:stop];

    UIButton *bgBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    bgBtn.frame = CGRectMake(hud.bounds.size.width - 86, 104, 74, 34);
    [bgBtn setTitle:@"后台就行" forState:UIControlStateNormal];
    bgBtn.titleLabel.font = [UIFont systemFontOfSize:14];
    [bgBtn addTarget:self action:@selector(bgTapped:) forControlEvents:UIControlEventTouchUpInside];
    [hud addSubview:bgBtn];

    [win addSubview:hud];
    self.hud = hud;
    self.hudTitle = title;
    self.hudDetail = detail;
    self.hudBar = bar;
    self.hudPct = nil;
    [self refreshHUD];
}

- (void)refreshHUD {
    MTCompressTask *t = self.current;
    if (!self.hud || !t) return;
    self.hudTitle.text = t.title;
    double f = t.fraction;
    self.hudDetail.text = [NSString stringWithFormat:@"%@ · 已完成 %lu/%lu · %.0f%%",
                           t.state == 2 ? @"完成" : (t.state == 4 ? @"已停止" : (t.state == 3 ? @"失败" : @"压缩中")),
                           (unsigned long)t.done, (unsigned long)t.total, f * 100];
    CGFloat w = self.hud.bounds.size.width - 36;
    self.hudBar.frame = CGRectMake(18, 72, w * f, 4);
}

- (void)stopTapped:(UIButton *)b {
    MTCompressTask *t = self.current;
    if (t) { t.cancelled = YES; t.message = @"已停止"; }
    [self hideHUD];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (t && t.state == 1) { t.state = 4; }
    });
}

- (void)bgTapped:(UIButton *)b { [self hideHUD]; }

- (void)hideHUD {
    [self.hud removeFromSuperview];
    self.hud = nil;
}

- (void)releasePanel:(id)p {
    @synchronized (self) { [self.panels removeObject:p]; }
}

@end
