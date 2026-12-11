#import "MTApkTools.h"
#import "MTTheme.h"
#import "MTArchive.h"
#import "MTDebPackage.h"
#import "MTTextViewerController.h"
#import "MTWebViewController.h"
#import "MTTerminalController.h"
#import "MTShell.h"
#import "MTAlertCenter.h"
#import "MTMaterialRipple.h"
#import <CoreText/CoreText.h>
#import <Security/Security.h>
#import <WebKit/WebKit.h>
#import <objc/runtime.h>

#pragma mark - 读数工具

static uint16_t MTA16(const uint8_t *b, NSUInteger i) { return (uint16_t)(b[i] | (b[i + 1] << 8)); }
static uint32_t MTA32(const uint8_t *b, NSUInteger i) {
    return (uint32_t)b[i] | ((uint32_t)b[i + 1] << 8) | ((uint32_t)b[i + 2] << 16) | ((uint32_t)b[i + 3] << 24);
}

#pragma mark - 字符串池

static NSString *MTPoolString(const uint8_t *b, NSUInteger p, BOOL utf8) {
    if (p == 0) return @"";
    if (utf8) {
        uint16_t l = b[p]; p += 1;
        if (l & 0x80) { l = (uint16_t)((l & 0x7f) | (b[p] << 7)); p += 1; }
        uint16_t bl = b[p]; p += 1;
        if (bl & 0x80) { bl = (uint16_t)((bl & 0x7f) | (b[p] << 7)); p += 1; }
        NSData *d = [NSData dataWithBytes:b + p length:bl];
        NSString *s = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
        return s.length ? s : @"";
    }
    uint16_t l = MTA16(b, p); p += 2;
    if (l & 0x8000) { l = (uint16_t)((l & 0x7fff) | (MTA16(b, p) << 15)); p += 2; }
    NSData *d = [NSData dataWithBytes:b + p length:(NSUInteger)l * 2];
    NSString *s = [[NSString alloc] initWithData:d encoding:NSUTF16LittleEndianStringEncoding];
    return s.length ? s : @"";
}

static NSArray<NSString *> *MTParseStringPool(const uint8_t *b, NSUInteger off, NSUInteger limit) {
    if (off + 28 > limit) return nil;
    if (MTA32(b, off) != 0x0001) return nil;
    uint32_t count = MTA32(b, off + 8);
    uint32_t flags = MTA32(b, off + 16);
    uint32_t stringsStart = MTA32(b, off + 20);
    BOOL utf8 = (flags & (1u << 8)) != 0;
    if (count > 100000) count = 100000;
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:count];
    for (uint32_t i = 0; i < count; i++) {
        NSUInteger ip = off + 28 + i * 4;
        if (ip + 4 > limit) break;
        uint32_t so = MTA32(b, ip);
        if (so == 0xFFFFFFFF || off + stringsStart + so >= limit) { [out addObject:@""]; continue; }
        [out addObject:MTPoolString(b, off + stringsStart + so, utf8) ?: @""];
    }
    return out;
}

#pragma mark - AXML

static NSString *MTTypedText(uint32_t type, uint32_t data, NSArray *pool) {
    switch (type) {
        case 0x03: return (data < pool.count) ? pool[data] : [NSString stringWithFormat:@"@string/0x%x", data];
        case 0x01: return (data < pool.count) ? pool[data] : [NSString stringWithFormat:@"@ref/0x%x", data];
        case 0x10: return [NSString stringWithFormat:@"%d", (int32_t)data];
        case 0x11: return [NSString stringWithFormat:@"0x%x", data];
        case 0x12: return data ? @"true" : @"false";
        case 0x04: { float f = *(float *)&data; return [NSString stringWithFormat:@"%g", f]; }
        default: return [NSString stringWithFormat:@"0x%x", data];
    }
}

static NSString *MTAXMLToXML(NSData *data, NSError **err) {
    if (data.length < 8) { if (err) *err = [NSError errorWithDomain:@"MTAXML" code:1 userInfo:@{NSLocalizedDescriptionKey: @"文件太小"}]; return nil; }
    const uint8_t *b = (const uint8_t *)data.bytes;
    if (MTA16(b, 0) != 0x0003) { if (err) *err = [NSError errorWithDomain:@"MTAXML" code:2 userInfo:@{NSLocalizedDescriptionKey: @"不是 AXML（头不是 0x0003）"}]; return nil; }
    NSUInteger total = MIN((NSUInteger)MTA32(b, 4), data.length);
    NSArray *pool = nil;
    NSMutableString *out = [NSMutableString stringWithString:@"<?xml version=\"1.0\" encoding=\"utf-8\"?>\n"];
    NSInteger depth = 0;
    NSUInteger p = 8;
    while (p + 8 <= total) {
        uint16_t type = MTA16(b, p);
        uint32_t cs = MTA32(b, p + 4);
        if (cs < 8 || p + cs > total) break;
        if (type == 0x0001) {
            pool = MTParseStringPool(b, p, total);
        } else if (type == 0x0102) {
            uint32_t nameIdx = MTA32(b, p + 20);
            uint16_t aStart = MTA16(b, p + 24);
            uint16_t aSize = MTA16(b, p + 26);
            uint16_t aCount = MTA16(b, p + 28);
            NSString *name = (pool && nameIdx < pool.count) ? pool[nameIdx] : @"?";
            NSMutableString *line = [NSMutableString string];
            for (NSInteger k = 0; k < depth; k++) [line appendString:@"  "];
            [line appendFormat:@"<%@", name];
            for (uint16_t i = 0; i < aCount; i++) {
                NSUInteger ap = p + aStart + i * (aSize ? aSize : 20);
                if (ap + 20 > p + cs) break;
                uint32_t nsIdx = MTA32(b, ap);
                uint32_t anIdx = MTA32(b, ap + 4);
                uint32_t rawIdx = MTA32(b, ap + 8);
                uint8_t vType = b[ap + 15];
                uint32_t vData = MTA32(b, ap + 16);
                NSString *an = (pool && anIdx < pool.count) ? pool[anIdx] : [NSString stringWithFormat:@"attr%d", i];
                NSString *ans = (pool && nsIdx != 0xFFFFFFFF && nsIdx < pool.count) ? pool[nsIdx] : nil;
                NSString *value = (rawIdx != 0xFFFFFFFF && pool && rawIdx < pool.count)
                    ? pool[rawIdx] : MTTypedText(vType, vData, pool ?: @[]);
                value = [value stringByReplacingOccurrencesOfString:@"&" withString:@"&amp;"];
                value = [value stringByReplacingOccurrencesOfString:@"\"" withString:@"&quot;"];
                value = [value stringByReplacingOccurrencesOfString:@"<" withString:@"&lt;"];
                if (ans.length) [line appendFormat:@" %@:%@=\"%@\"", ans, an, value];
                else [line appendFormat:@" %@=\"%@\"", an, value];
            }
            [line appendString:@">\n"];
            [out appendString:line];
            depth++;
        } else if (type == 0x0103) {
            uint32_t nameIdx = MTA32(b, p + 12);
            if (depth > 0) depth--;
            NSString *name = (pool && nameIdx < pool.count) ? pool[nameIdx] : @"?";
            for (NSInteger k = 0; k < depth; k++) [out appendString:@"  "];
            [out appendFormat:@"</%@>\n", name];
        }
        p += cs;
    }
    return out;
}

#pragma mark - arsc

static NSString *MTDumpARSC(NSData *data) {
    if (data.length < 12) return @"文件太小";
    const uint8_t *b = (const uint8_t *)data.bytes;
    NSUInteger len = data.length;
    if (MTA16(b, 0) != 0x0002) return [NSString stringWithFormat:@"不是 resources.arsc（type=0x%04x）", MTA16(b, 0)];
    uint32_t headerSize = MTA16(b, 2);
    uint32_t total = MIN((uint32_t)MTA32(b, 4), (uint32_t)len);
    uint32_t pkgCount = MTA32(b, 8);

    NSArray *globalPool = nil;
    NSMutableArray *pkgOffsets = [NSMutableArray array];
    NSUInteger p = headerSize;
    while (p + 8 <= total) {
        uint16_t ct = MTA16(b, p);
        uint32_t cs = MTA32(b, p + 4);
        if (cs < 8 || p + cs > total) break;
        if (!globalPool && ct == 0x0001) globalPool = MTParseStringPool(b, p, total);
        else if (ct == 0x0200) [pkgOffsets addObject:@(p)];
        p += cs;
    }
    NSMutableString *out = [NSMutableString string];
    [out appendFormat:@"resources.arsc\n包数：%u   全局字符串：%lu\n\n", pkgCount, (unsigned long)globalPool.count];
    for (NSNumber *pn in pkgOffsets) {
        NSUInteger po = pn.unsignedIntegerValue;
        uint32_t pkgSize = MTA32(b, po + 4);
        uint16_t pkgHeader = MTA16(b, po + 2);
        uint32_t pkgId = MTA32(b, po + 8);
        uint32_t typeStrings = MTA32(b, po + 268);
        uint32_t keyStrings = MTA32(b, po + 276);
        NSArray *typePool = MTParseStringPool(b, po + typeStrings, MIN((NSUInteger)total, po + pkgSize));
        NSArray *keyPool = MTParseStringPool(b, po + keyStrings, MIN((NSUInteger)total, po + pkgSize));
        [out appendFormat:@"package 0x%02x   类型：%lu   键：%lu\n", pkgId, (unsigned long)typePool.count, (unsigned long)keyPool.count];
        NSUInteger q = po + pkgHeader;
        NSUInteger pkgEnd = MIN(po + pkgSize, (NSUInteger)total);
        NSInteger lines = 0;
        while (q + 8 <= pkgEnd) {
            uint16_t ct = MTA16(b, q);
            uint32_t cs = MTA32(b, q + 4);
            if (cs < 8 || q + cs > pkgEnd) break;
            if (ct == 0x0201) {
                uint8_t tid = b[q + 8];
                uint32_t entryCount = MTA32(b, q + 12);
                uint32_t entriesStart = MTA32(b, q + 16);
                uint32_t hs = MTA16(b, q + 2);
                NSString *tname = (tid < typePool.count) ? typePool[tid] : [NSString stringWithFormat:@"type%u", tid];
                for (uint32_t i = 0; i < entryCount; i++) {
                    if (q + hs + i * 4 + 4 > q + cs) break;
                    uint32_t eo = MTA32(b, q + hs + i * 4);
                    if (eo == 0xFFFFFFFF) continue;
                    NSUInteger ep = q + entriesStart + eo;
                    if (ep + 8 > total) continue;
                    uint8_t vType = b[ep + 3];
                    uint32_t vData = MTA32(b, ep + 4);
                    NSString *key = (i < keyPool.count) ? keyPool[i] : [NSString stringWithFormat:@"#%u", i];
                    NSString *val = (vType == 0x03 && globalPool && vData < globalPool.count)
                        ? globalPool[vData] : MTTypedText(vType, vData, globalPool ?: @[]);
                    [out appendFormat:@"  @%@/%@: %@\n", tname, key, val];
                    if (++lines > 2000) { [out appendString:@"  …（已截断）\n"]; break; }
                }
            }
            q += cs;
        }
        [out appendString:@"\n"];
    }
    return out;
}

#pragma mark - dex

static NSString *MTDumpDEX(NSData *data) {
    if (data.length < 0x70) return @"文件太小，不是 dex";
    const uint8_t *b = (const uint8_t *)data.bytes;
    if (memcmp(b, "dex\n", 4) != 0) return @"不是 dex（magic 不对）";
    uint32_t strIdsSize = MTA32(b, 0x38), strIdsOff = MTA32(b, 0x3C);
    uint32_t classDefsSize = MTA32(b, 0x60);
    NSMutableString *out = [NSMutableString string];
    [out appendFormat:@"dex 版本 %.3s\n字符串 %u   类定义 %u\n\n", b + 4, strIdsSize, classDefsSize];
    NSInteger classes = 0;
    for (uint32_t i = 0; i < strIdsSize; i++) {
        NSUInteger sp = strIdsOff + i * 4;
        if (sp + 4 > data.length) break;
        uint32_t so = MTA32(b, sp);
        if (so + 4 >= data.length) continue;
        uint32_t sz = MTA32(b, so);
        NSString *s = nil;
        if (sz > 0 && so + 4 + sz <= data.length)
            s = [[NSString alloc] initWithBytes:b + so + 4 length:sz encoding:NSUTF8StringEncoding];
        if (!s.length) {
            uint16_t sz16 = MTA16(b, so);
            if (sz16 > 0 && so + 2 + sz16 <= data.length)
                s = [[NSString alloc] initWithData:[NSData dataWithBytes:b + so + 2 length:sz16] encoding:NSUTF16LittleEndianStringEncoding];
        }
        if (s.length >= 2 && [s hasPrefix:@"L"] && [s hasSuffix:@";"]) {
            [out appendFormat:@"%@\n", [[s substringWithRange:NSMakeRange(1, s.length - 2)] stringByReplacingOccurrencesOfString:@"/" withString:@"."]];
            if (++classes > 20000) { [out appendString:@"…（类过多，已截断）\n"]; break; }
        }
    }
    return out;
}

#pragma mark - 通用文本页

@interface MTAndroidTextViewer : UIViewController
@property (nonatomic, copy) NSString *body;
@property (nonatomic, strong) UITextView *tv;
- (void)close;
- (void)copyAll;
@end

@implementation MTAndroidTextViewer
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [MTTheme bg];
    self.title = self.title.length ? self.title : @"内容";
    _tv = [[UITextView alloc] initWithFrame:self.view.bounds];
    _tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tv.backgroundColor = [MTTheme bg];
    _tv.textColor = [MTTheme text];
    _tv.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    _tv.editable = NO;
    _tv.alwaysBounceVertical = YES;
    _tv.text = self.body ?: @"";
    _tv.textContainerInset = UIEdgeInsetsMake(12, 10, 24, 10);
    [self.view addSubview:_tv];
    UIBarButtonItem *done = [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStyleDone target:self action:@selector(close)];
    UIBarButtonItem *copy = [[UIBarButtonItem alloc] initWithTitle:@"复制" style:UIBarButtonItemStylePlain target:self action:@selector(copyAll)];
    self.navigationItem.rightBarButtonItems = @[done, copy];
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)copyAll { [UIPasteboard generalPasteboard].string = self.body ?: @""; }
@end

#pragma mark - 脚本运行

@interface MTScriptRunner : NSObject
@property (nonatomic, copy) NSString *path;
@property (nonatomic, weak) UIViewController *host;
- (void)runTapped;
@end

@implementation MTScriptRunner
- (void)runTapped {
    NSString *sh = MTSystemShellPath();
    NSString *cmd = [NSString stringWithFormat:@"chmod +x '%@'; '%@' '%@'",
                     sh ?: @"sh", sh ?: @"sh",
                     [self.path stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"]];
    NSString *dir = self.path.stringByDeletingLastPathComponent;
    MTTerminalController *t = [[MTTerminalController alloc] initWithDirectory:dir command:cmd];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:t];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    UIViewController *host = self.host;
    while (host.presentedViewController) host = host.presentedViewController;
    [host presentViewController:nav animated:YES completion:nil];
}
@end

#pragma mark - 字体

@interface MTFontPreviewVC : UIViewController
@property (nonatomic, copy) NSString *path;
@end

@implementation MTFontPreviewVC
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [MTTheme bg];
    self.title = self.path.lastPathComponent;
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:scroll];
    UIBarButtonItem *done = [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStyleDone target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem = done;

    CTFontManagerRegisterFontsForURL((__bridge CFURLRef)[NSURL fileURLWithPath:self.path], kCTFontManagerScopeProcess, NULL);
    NSString *ps = [self postScriptName];
    NSMutableString *info = [NSMutableString stringWithFormat:@"文件：%@\n字体名：%@\n\n", self.path.lastPathComponent, ps ?: @"（系统未识别，可能不是 ttf/otf）"];
    UILabel *head = [[UILabel alloc] initWithFrame:CGRectMake(16, 12, self.view.bounds.size.width - 32, 80)];
    head.numberOfLines = 0;
    head.font = [UIFont systemFontOfSize:12];
    head.textColor = [MTTheme textDim];
    head.text = info;
    [scroll addSubview:head];
    CGFloat y = 100;
    NSString *sample = @"永字八法 Aa Bb 0123 汉字测试";
    for (NSNumber *n in @[@48, @32, @22, @16, @12]) {
        UIFont *f = ps.length ? [UIFont fontWithName:ps size:n.floatValue] : nil;
        if (!f) f = [UIFont systemFontOfSize:n.floatValue];
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(16, y, self.view.bounds.size.width - 32, n.floatValue * 1.6)];
        l.text = sample;
        l.font = f;
        l.textColor = [MTTheme text];
        l.adjustsFontSizeToFitWidth = YES;
        l.minimumScaleFactor = 0.3;
        [scroll addSubview:l];
        y += n.floatValue * 1.7 + 10;
    }
    scroll.contentSize = CGSizeMake(self.view.bounds.size.width, y + 40);
}

- (NSString *)postScriptName {
    NSData *d = [NSData dataWithContentsOfFile:self.path];
    if (!d.length) return nil;
    CGDataProviderRef prov = CGDataProviderCreateWithCFData((__bridge CFDataRef)d);
    if (!prov) return nil;
    CGFontRef cg = CGFontCreateWithDataProvider(prov);
    CGDataProviderRelease(prov);
    if (!cg) return nil;
    NSString *ps = (__bridge_transfer NSString *)CGFontCopyPostScriptName(cg);
    CGFontRelease(cg);
    return ps;
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
@end

#pragma mark - SVG

@interface MTSvgVC : UIViewController
@property (nonatomic, copy) NSString *path;
@end

@implementation MTSvgVC
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [MTTheme bg];
    self.title = self.path.lastPathComponent;
    WKWebView *web = [[WKWebView alloc] initWithFrame:self.view.bounds];
    web.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:web];
    NSData *d = [NSData dataWithContentsOfFile:self.path];
    NSString *b64 = [d base64EncodedStringWithOptions:0] ?: @"";
    NSString *html = [NSString stringWithFormat:
        @"<html><head><meta name='viewport' content='width=device-width,initial-scale=1'>"
         "<style>html,body{margin:0;height:100%%;background:#1b1b1b;display:flex;align-items:center;justify-content:center}"
         "img{max-width:96%%;max-height:96%%}</style></head>"
         "<body><img src='data:image/svg+xml;base64,%@'></body></html>", b64];
    [web loadHTMLString:html baseURL:nil];
    UIBarButtonItem *done = [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStyleDone target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem = done;
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
@end

#pragma mark - 点九

@interface MTDot9VC : UIViewController
@property (nonatomic, copy) NSString *path;
@property (nonatomic, strong) UIImage *image;
@property (nonatomic, strong) UIImageView *iv;
@property (nonatomic, strong) UIView *box;
@property (nonatomic, strong) CAShapeLayer *guides;
@property (nonatomic, assign) NSInteger cx0, cx1, cy0, cy1;
@property (nonatomic, strong) UIView *editPanel;
@end

@implementation MTDot9VC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [MTTheme bg];
    self.title = self.path.lastPathComponent;
    _image = [UIImage imageWithContentsOfFile:self.path];
    if (!_image) { [MTAlertCenter showWithTitle:@"打不开" message:@"不是有效的图片文件"]; return; }

    CGFloat side = MIN(self.view.bounds.size.width - 32, 320);
    _box = [[UIView alloc] initWithFrame:CGRectMake((self.view.bounds.size.width - side) / 2, 40, side, side)];
    _box.backgroundColor = [UIColor colorWithWhite:0.08 alpha:1];
    [self.view addSubview:_box];
    _iv = [[UIImageView alloc] initWithFrame:_box.bounds];
    _iv.contentMode = UIViewContentModeScaleAspectFit;
    _iv.image = self.image;
    [_box addSubview:_iv];

    _guides = [CAShapeLayer layer];
    _guides.frame = _box.bounds;
    _guides.strokeColor = [UIColor systemBlueColor].CGColor;
    _guides.lineWidth = 1;
    _guides.lineDashPattern = @[@3, @2];
    [_box.layer addSublayer:_guides];

    UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(16, CGRectGetMaxY(_box.frame) + 12, self.view.bounds.size.width - 32, 44)];
    hint.numberOfLines = 2;
    hint.font = [UIFont systemFontOfSize:12];
    hint.textColor = [MTTheme textDim];
    hint.text = @"蓝色虚线＝可拉伸区间。点「编辑」用滑块调整后保存，会直接改写 PNG 的 1px 边框标记。";
    [self.view addSubview:hint];

    UIButton *edit = [UIButton buttonWithType:UIButtonTypeSystem];
    edit.frame = CGRectMake(16, CGRectGetMaxY(hint.frame) + 6, 110, 36);
    [edit setTitle:@"编辑" forState:UIControlStateNormal];
    edit.backgroundColor = [MTTheme cell];
    edit.layer.cornerRadius = 8;
    [edit setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    [edit addTarget:self action:@selector(toggleEdit) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:edit];

    UIBarButtonItem *done = [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStyleDone target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem = done;
    [self parseMarkers];
}

- (void)parseMarkers {
    UIImage *img = self.image;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        CGImageRef cg = img.CGImage;
        NSUInteger w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
        if (!w || !h) return;
        uint8_t *raw = calloc(w * h, 4);
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(raw, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
        NSInteger x0 = -1, x1 = -1, y0 = -1, y1 = -1;
        for (NSUInteger x = 1; x + 1 < w; x++) {
            uint8_t *px = raw + x * 4;
            if (px[3] > 40 && px[0] < 40 && px[1] < 40 && px[2] < 40) { if (x0 < 0) x0 = (NSInteger)x; x1 = (NSInteger)x; }
        }
        for (NSUInteger y = 1; y + 1 < h; y++) {
            uint8_t *px = raw + y * w * 4;
            if (px[3] > 40 && px[0] < 40 && px[1] < 40 && px[2] < 40) { if (y0 < 0) y0 = (NSInteger)y; y1 = (NSInteger)y; }
        }
        CGContextRelease(ctx);
        CGColorSpaceRelease(cs);
        free(raw);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.cx0 = x0 < 0 ? 1 : x0;
            self.cx1 = x1 < 0 ? (NSInteger)w - 2 : x1;
            self.cy0 = y0 < 0 ? 1 : y0;
            self.cy1 = y1 < 0 ? (NSInteger)h - 2 : y1;
            [self updateGuides];
        });
    });
}

- (void)updateGuides {
    CGImageRef cg = self.image.CGImage;
    NSUInteger w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    if (!w || !h) return;
    CGFloat iw = _box.bounds.size.width, ih = _box.bounds.size.height;
    CGFloat ratio = MIN(iw / w, ih / h);
    CGFloat dw = w * ratio, dh = h * ratio;
    CGFloat ox = (iw - dw) / 2, oy = (ih - dh) / 2;
    UIBezierPath *path = [UIBezierPath bezierPath];
    CGFloat xs[2] = { ox + self.cx0 * ratio, ox + self.cx1 * ratio };
    CGFloat ys[2] = { oy + self.cy0 * ratio, oy + self.cy1 * ratio };
    for (NSInteger i = 0; i < 2; i++) {
        [path moveToPoint:CGPointMake(xs[i], oy)];
        [path addLineToPoint:CGPointMake(xs[i], oy + dh)];
        [path moveToPoint:CGPointMake(ox, ys[i])];
        [path addLineToPoint:CGPointMake(ox + dw, ys[i])];
    }
    _guides.path = path.CGPath;
}

- (void)toggleEdit {
    if (self.editPanel) {
        [self.editPanel removeFromSuperview];
        self.editPanel = nil;
        return;
    }
    CGImageRef cg = self.image.CGImage;
    NSUInteger w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake(16, self.view.bounds.size.height - 214, self.view.bounds.size.width - 32, 204)];
    panel.backgroundColor = [MTTheme panel];
    panel.layer.cornerRadius = 10;
    panel.clipsToBounds = YES;
    NSArray *labels = @[@"左边界", @"右边界", @"上边界", @"下边界"];
    CGFloat v0[4] = { (CGFloat)self.cx0, (CGFloat)self.cx1, (CGFloat)self.cy0, (CGFloat)self.cy1 };
    CGFloat maxv[4] = { (CGFloat)w - 2, (CGFloat)w - 1, (CGFloat)h - 2, (CGFloat)h - 1 };
    for (NSInteger i = 0; i < 4; i++) {
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(12, 8 + i * 42, 62, 26)];
        l.text = labels[i];
        l.font = [UIFont systemFontOfSize:12];
        l.textColor = [MTTheme textDim];
        [panel addSubview:l];
        UISlider *s = [[UISlider alloc] initWithFrame:CGRectMake(74, 8 + i * 42, CGRectGetWidth(panel.bounds) - 86, 26)];
        s.minimumValue = 1;
        s.maximumValue = MAX(2, maxv[i]);
        s.value = v0[i];
        s.tag = i;
        [s addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
        [panel addSubview:s];
    }
    UIButton *save = [UIButton buttonWithType:UIButtonTypeSystem];
    save.frame = CGRectMake(12, 172, CGRectGetWidth(panel.bounds) - 24, 26);
    [save setTitle:@"保存到原文件" forState:UIControlStateNormal];
    save.backgroundColor = [MTTheme accent];
    [save setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    save.titleLabel.font = [UIFont systemFontOfSize:13];
    save.layer.cornerRadius = 6;
    [save addTarget:self action:@selector(saveMarkers) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:save];
    [self.view addSubview:panel];
    self.editPanel = panel;
}

- (void)sliderChanged:(UISlider *)s {
    NSInteger v = (NSInteger)lroundf(s.value);
    if (s.tag == 0) self.cx0 = MIN(v, self.cx1 - 1);
    else if (s.tag == 1) self.cx1 = MAX(v, self.cx0 + 1);
    else if (s.tag == 2) self.cy0 = MIN(v, self.cy1 - 1);
    else self.cy1 = MAX(v, self.cy0 + 1);
    [self updateGuides];
}

- (void)saveMarkers {
    UIImage *img = self.image;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        CGImageRef cg = img.CGImage;
        NSUInteger w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
        uint8_t *raw = calloc(w * h, 4);
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(raw, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
        for (NSUInteger x = 0; x < w; x++) {
            memset(raw + x * 4, 0, 4);
            memset(raw + ((h - 1) * w + x) * 4, 0, 4);
        }
        for (NSUInteger y = 0; y < h; y++) {
            memset(raw + (y * w) * 4, 0, 4);
            memset(raw + (y * w + w - 1) * 4, 0, 4);
        }
        for (NSInteger x = self.cx0; x <= self.cx1 && x < (NSInteger)w; x++) {
            uint8_t black[4] = {0, 0, 0, 255};
            memcpy(raw + x * 4, black, 4);
            memcpy(raw + ((h - 1) * w + x) * 4, black, 4);
        }
        for (NSInteger y = self.cy0; y <= self.cy1 && y < (NSInteger)h; y++) {
            uint8_t black[4] = {0, 0, 0, 255};
            memcpy(raw + (y * w) * 4, black, 4);
            memcpy(raw + (y * w + w - 1) * 4, black, 4);
        }
        CGImageRef out = CGBitmapContextCreateImage(ctx);
        UIImage *outImg = [UIImage imageWithCGImage:out];
        NSData *png = UIImagePNGRepresentation(outImg);
        CGImageRelease(out);
        CGContextRelease(ctx);
        CGColorSpaceRelease(cs);
        free(raw);
        NSError *err = nil;
        BOOL ok = png && [png writeToFile:self.path options:NSDataWritingAtomic error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok) [MTAlertCenter showWithTitle:@"已保存" message:[NSString stringWithFormat:@"拉伸区 X:%ld~%ld  Y:%ld~%ld",
                                                                       (long)self.cx0, (long)self.cx1, (long)self.cy0, (long)self.cy1]];
            else [MTAlertCenter showWithTitle:@"保存失败" message:err.localizedDescription ?: @"写不了文件（目录只读）"];
        });
    });
}

- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
@end

#pragma mark - 入口

@implementation MTApkTools

static UIViewController *MTPresentNav(UIViewController *vc, UIViewController *host) {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [host presentViewController:nav animated:YES completion:nil];
    return nav;
}

static void MTAlertSimple(NSString *msg, UIViewController *host) {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"内置功能" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleCancel handler:nil]];
    [host presentViewController:ac animated:YES completion:nil];
}

+ (MTAndroidTextViewer *)textVC:(NSString *)title body:(NSString *)body {
    MTAndroidTextViewer *vc = [MTAndroidTextViewer new];
    vc.title = title;
    vc.body = body ?: @"";
    return vc;
}

+ (NSData *)readInner:(NSString *)inner ofZip:(NSString *)zip {
    NSData *d = MTArchiveReadEntryAt(zip, inner);
    if (d.length) return d;
    NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:
                     [NSString stringWithFormat:@"mtzipread-%u", (unsigned)arc4random()]];
    NSError *err = nil;
    if (!MTArchiveExtractAll(zip, tmp, &err)) return nil;
    NSData *out = [NSData dataWithContentsOfFile:[tmp stringByAppendingPathComponent:inner]];
    [[NSFileManager defaultManager] removeItemAtPath:tmp error:NULL];
    return out;
}

+ (void)runKind:(NSString *)kind item:(MTFileItem *)item host:(UIViewController *)host {
    if (!item.path.length) return;
    NSString *path = item.path;
    NSString *ext = path.pathExtension.lowercaseString;

    if ([kind isEqualToString:@"xml"]) {
        NSData *d = [NSData dataWithContentsOfFile:path];
        if (!d.length) { MTAlertSimple(@"读不到这个文件", host); return; }
        NSString *xml = nil;
        if (MTA16((const uint8_t *)d.bytes, 0) == 0x0003) {
            NSError *err = nil;
            xml = MTAXMLToXML(d, &err);
            if (!xml.length) xml = err.localizedDescription;
        } else {
            xml = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
            if (!xml.length) xml = @"不是文本 XML，也不是 AXML";
        }
        MTPresentNav([self textVC:@"Xml 功能" body:xml], host);
        return;
    }

    if ([kind isEqualToString:@"dex"]) {
        NSData *d = [NSData dataWithContentsOfFile:path];
        if (!d.length && [ext isEqualToString:@"apk"]) d = [self readInner:@"classes.dex" ofZip:path];
        if (!d.length) { MTAlertSimple(@"这个文件里没有 dex（APK 可直接用「Dex 功能」读 classes.dex）", host); return; }
        MTPresentNav([self textVC:@"Dex 功能" body:MTDumpDEX(d)], host);
        return;
    }

    if ([kind isEqualToString:@"arsc"]) {
        NSData *d = [NSData dataWithContentsOfFile:path];
        if (!d.length && [ext isEqualToString:@"apk"]) d = [self readInner:@"resources.arsc" ofZip:path];
        if (!d.length) { MTAlertSimple(@"这个文件里没有 resources.arsc", host); return; }
        MTPresentNav([self textVC:@"Arsc 功能" body:MTDumpARSC(d)], host);
        return;
    }

    if ([kind isEqualToString:@"apkinfo"] || [kind isEqualToString:@"apks"]) {
        BOOL isPkg = ([ext isEqualToString:@"apk"] || [ext isEqualToString:@"apks"] ||
                      [ext isEqualToString:@"apkm"] || [ext isEqualToString:@"xapk"] ||
                      [ext isEqualToString:@"ap"] );
        if (!isPkg) { MTAlertSimple(@"Apk 信息只处理 apk / apks / apkm / xapk", host); return; }
        NSMutableString *out = [NSMutableString string];
        NSArray *entries = MTArchiveListEntries(path);
        long long totalSize = 0;
        for (NSDictionary *e in entries) totalSize += [e[@"size"] longLongValue];
        [out appendFormat:@"文件：%@\n条目：%lu\n解压后：%@\n\n", path.lastPathComponent,
         (unsigned long)entries.count,
         [NSByteCountFormatter stringFromByteCount:totalSize countStyle:NSByteCountFormatterCountStyleFile]];

        BOOL splitStyle = ([ext isEqualToString:@"apks"] || [ext isEqualToString:@"apkm"] || [ext isEqualToString:@"xapk"]);
        if (splitStyle || [kind isEqualToString:@"apks"]) {
            [out appendString:@"内部分包：\n"];
            for (NSDictionary *e in entries) {
                NSString *n = e[@"name"];
                if (![n.lowercaseString hasSuffix:@".apk"]) continue;
                [out appendFormat:@"  %@  %@\n", n,
                 [NSByteCountFormatter stringFromByteCount:[e[@"size"] longLongValue] countStyle:NSByteCountFormatterCountStyleFile]];
            }
            if ([kind isEqualToString:@"apks"]) {
                MTPresentNav([self textVC:@"Apks 功能" body:out], host);
                return;
            }
        }

        NSData *manifest = [self readInner:@"AndroidManifest.xml" ofZip:path];
        NSError *xerr = nil;
        NSString *xml = manifest.length ? MTAXMLToXML(manifest, &xerr) : nil;
        if (xml.length) {
            for (NSString *key in @[@"package", @"versionName", @"versionCode", @"compileSdkVersion", @"minSdkVersion", @"targetSdkVersion", @"platformBuildVersionName"]) {
                NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:[NSString stringWithFormat:@"%@=\"([^\"]*)\"", key] options:0 error:NULL];
                NSTextCheckingResult *m = [re firstMatchInString:xml options:0 range:NSMakeRange(0, xml.length)];
                if (m && m.numberOfRanges > 1) [out appendFormat:@"%@: %@\n", key, [xml substringWithRange:[m rangeAtIndex:1]]];
            }
            NSMutableArray *perms = [NSMutableArray array];
            NSRegularExpression *pre = [NSRegularExpression regularExpressionWithPattern:@"uses-permission[^>]*android:name=\"([^\"]*)\"" options:0 error:NULL];
            for (NSTextCheckingResult *m in [pre matchesInString:xml options:0 range:NSMakeRange(0, xml.length)])
                if (m.numberOfRanges > 1) [perms addObject:[xml substringWithRange:[m rangeAtIndex:1]]];
            [out appendFormat:@"\n权限（%lu）：\n", (unsigned long)perms.count];
            for (NSString *p in perms) [out appendFormat:@"  %@\n", p];
            [out appendString:@"\n— AndroidManifest.xml —\n\n"];
            [out appendString:xml];
        } else {
            [out appendFormat:@"读不到 AndroidManifest.xml：%@\n", xerr.localizedDescription ?: @"未知原因"];
        }
        MTPresentNav([self textVC:@"Apk 信息" body:out], host);
        return;
    }

    if ([kind isEqualToString:@"linuxscript"]) {
        NSData *d = [NSData dataWithContentsOfFile:path];
        NSString *text = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"（非 UTF-8 文本）";
        MTScriptRunner *runner = [MTScriptRunner new];
        runner.path = path;
        runner.host = host;
        MTAndroidTextViewer *vc = [self textVC:item.name body:text];
        UINavigationController *nav = (UINavigationController *)MTPresentNav(vc, host);
        UIBarButtonItem *run = [[UIBarButtonItem alloc] initWithTitle:@"运行" style:UIBarButtonItemStylePlain target:runner action:@selector(runTapped)];
        vc.navigationItem.rightBarButtonItems = @[run, [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStyleDone target:vc action:@selector(close)]];
        objc_setAssociatedObject(nav, "mt_script_runner", runner, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }

    if ([kind isEqualToString:@"font"]) {
        if (![NSData dataWithContentsOfFile:path].length) { MTAlertSimple(@"读不到字体文件", host); return; }
        MTFontPreviewVC *vc = [MTFontPreviewVC new];
        vc.path = path;
        MTPresentNav(vc, host);
        return;
    }

    if ([kind isEqualToString:@"signature"]) {
        if ([ext isEqualToString:@"mobileprovision"]) {
            NSData *d = [NSData dataWithContentsOfFile:path];
            if (!d.length) { MTAlertSimple(@"读取失败：文件为空或不存在", host); return; }
            NSMutableString *out = [NSMutableString string];
            NSRange r1 = [d rangeOfData:[@"<?xml" dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(0, d.length)];
            NSRange r2 = [d rangeOfData:[@"</plist>" dataUsingEncoding:NSUTF8StringEncoding] options:NSDataSearchBackwards range:NSMakeRange(0, d.length)];
            if (r1.location != NSNotFound && r2.location != NSNotFound) {
                NSData *sub = [d subdataWithRange:NSMakeRange(r1.location, NSMaxRange(r2) - r1.location)];
                NSDictionary *pl = [NSPropertyListSerialization propertyListWithData:sub options:0 format:NULL error:NULL];
                [out appendFormat:@"名称：%@\n团队：%@\nUUID：%@\n过期：%@\n设备数：%lu\n",
                 pl[@"Name"] ?: @"-", pl[@"TeamName"] ?: @"-", pl[@"UUID"] ?: @"-", pl[@"ExpirationDate"] ?: @"-",
                 (unsigned long)[pl[@"ProvisionedDevices"] count]];
                [out appendFormat:@"\nEntitlements:\n%@\n", pl[@"Entitlements"] ?: @"-"];
            } else {
                [out appendString:@"解析不到描述文件里的 plist（可能不是标准 mobileprovision）"];
            }
            MTPresentNav([self textVC:@"导入签名" body:out], host);
            return;
        }
        if ([ext isEqualToString:@"p12"] || [ext isEqualToString:@"pfx"]) {
            UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"导入签名" message:@"输入 p12 密码（无密码留空）" preferredStyle:UIAlertControllerStyleAlert];
            [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
                tf.secureTextEntry = YES;
                tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
            }];
            [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
            [ac addAction:[UIAlertAction actionWithTitle:@"读取" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                NSString *pw = ac.textFields.firstObject.text ?: @"";
                NSData *d = [NSData dataWithContentsOfFile:path];
                NSDictionary *opt = pw.length ? @{(__bridge id)kSecImportExportPassphrase: pw} : @{};
                CFArrayRef items = NULL;
                OSStatus st = SecPKCS12Import((__bridge CFDataRef)d, (__bridge CFDictionaryRef)opt, &items);
                NSMutableString *body = [NSMutableString string];
                if (st != errSecSuccess || !items) {
                    [body appendFormat:@"导入失败：SecPKCS12Import = %d\n密码可能不对，或不是 p12/pfx。", (int)st];
                } else {
                    [body appendFormat:@"身份数：%ld\n", (long)CFArrayGetCount(items)];
                    for (CFIndex i = 0; i < CFArrayGetCount(items); i++) {
                        NSDictionary *it = (__bridge NSDictionary *)CFArrayGetValueAtIndex(items, i);
                        SecIdentityRef ident = (__bridge SecIdentityRef)it[(__bridge id)kSecImportItemIdentity];
                        SecCertificateRef cert = NULL;
                        if (ident) SecIdentityCopyCertificate(ident, &cert);
                        if (cert) {
                            NSString *sum = (__bridge_transfer NSString *)SecCertificateCopySubjectSummary(cert);
                            [body appendFormat:@"\n证书 %ld：%@\n", (long)i + 1, sum];
                            CFRelease(cert);
                        }
                    }
                }
                if (items) CFRelease(items);
                MTPresentNav([self textVC:@"导入签名" body:body], host);
            }]];
            [host presentViewController:ac animated:YES completion:nil];
            return;
        }
        MTAlertSimple(@"签名导入支持 .mobileprovision / .p12 / .pfx", host);
        return;
    }

    if ([kind isEqualToString:@"plugin"]) {
        NSMutableString *out = [NSMutableString string];
        if ([ext isEqualToString:@"deb"]) {
            NSString *errS = nil;
            MTDebPackage *pkg = [MTDebPackage openPath:path error:&errS];
            if (pkg) {
                for (NSString *k in pkg.keyOrder) [out appendFormat:@"%@: %@\n", k, pkg.fields[k]];
                [out appendString:@"\n成员：\n"];
                for (NSDictionary *e in MTArchiveListEntries(path)) [out appendFormat:@"  %@ (%@)\n", e[@"name"], e[@"size"]];
            } else {
                [out appendFormat:@"打不开 deb：%@", errS ?: @"未知"];
            }
        } else if ([ext isEqualToString:@"dylib"]) {
            NSData *d = [NSData dataWithContentsOfFile:path];
            uint32_t magic = d.length >= 4 ? MTA32((const uint8_t *)d.bytes, 0) : 0;
            [out appendFormat:@"文件：%@\n大小：%@\nMach-O magic：0x%08x（%@）\n\n提示：注入其它 App 用「IPA 工具」里的 dylib 注入。",
             path.lastPathComponent,
             [NSByteCountFormatter stringFromByteCount:(long long)d.length countStyle:NSByteCountFormatterCountStyleFile],
             magic, (magic == 0xfeedfacf || magic == 0xcffaedfe) ? @"64 位 Mach-O" : (magic == 0xfeedface ? @"32 位 Mach-O" : @"不是 Mach-O")];
        } else if ([ext isEqualToString:@"plist"]) {
            NSDictionary *pl = [NSDictionary dictionaryWithContentsOfFile:path];
            [out appendFormat:@"%@", pl ?: @"解析失败（可能是二进制 plist）"];
        } else {
            NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
            [out appendFormat:@"文件：%@\n大小：%@\n修改：%@\n", path.lastPathComponent,
             a[NSFileSize] ? [NSByteCountFormatter stringFromByteCount:[a[NSFileSize] longLongValue] countStyle:NSByteCountFormatterCountStyleFile] : @"-",
             a[NSFileModificationDate] ?: @"-"];
        }
        MTPresentNav([self textVC:@"插件信息" body:out], host);
        return;
    }

    if ([kind isEqualToString:@"web"]) {
        if (!([ext isEqualToString:@"html"] || [ext isEqualToString:@"htm"] || [ext isEqualToString:@"xhtml"])) {
            MTAlertSimple(@"网页功能只处理 .html / .htm / .xhtml", host);
            return;
        }
        MTPresentNav([[MTWebViewController alloc] initWithPath:path], host);
        return;
    }

    if ([kind isEqualToString:@"svg"]) {
        if (![ext isEqualToString:@"svg"]) { MTAlertSimple(@"Svg 功能只处理 .svg", host); return; }
        MTSvgVC *vc = [MTSvgVC new];
        vc.path = path;
        MTPresentNav(vc, host);
        return;
    }

    if ([kind isEqualToString:@"dot9"]) {
        if (![path.lastPathComponent.lowercaseString hasSuffix:@".9.png"]) {
            MTAlertSimple(@"点九编辑只处理 .9.png（Android 九宫格图）", host);
            return;
        }
        MTDot9VC *vc = [MTDot9VC new];
        vc.path = path;
        MTPresentNav(vc, host);
        return;
    }
}

@end
