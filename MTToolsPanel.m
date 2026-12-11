#import "MTToolsPanel.h"
#import "MTTheme.h"
#import "MTMaterialRipple.h"
#import "MTAlertCenter.h"
#import "MTProgressHUD.h"
#import "MTShell.h"
#import <sys/stat.h>
#import <unistd.h>
#import <CommonCrypto/CommonCrypto.h>
#import "MTFileStore.h"

@interface _MTToolsView : UIView
@property (nonatomic, strong) MTFileItem *anchor;
@property (nonatomic, strong) NSArray<MTFileItem *> *items;
@property (nonatomic, strong) UIView *mask;
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) NSArray<NSDictionary *> *blocks;
@property (nonatomic, copy) void (^done)(void);
@property (nonatomic, copy) void (^legacy)(void);
@end

@implementation _MTToolsView

- (void)buildInWindow:(UIWindow *)win {
    self.frame = win.bounds;

    _mask = [[UIView alloc] initWithFrame:self.bounds];
    _mask.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    [self addSubview:_mask];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismiss)];
    [_mask addGestureRecognizer:tap];

    NSArray *rows = @[
        @[@"文件分割", @"split", @0],
        @[@"文件合并", @"merge", self.items.count >= 2 ? @0 : @1],
        @[@"文件加密", @"encrypt", @0],
        @[@"文件解密", @"decrypt", @0],
        @[@"交换文件名", @"swap", self.items.count >= 2 ? @0 : @1],
        @[@"创建软链接", @"symlink", @0],
        @[@"创建快捷方式", @"shortcut", @0],
        @[@"导出文件列表", @"exportlist", @0],
        @[@"文件校验（MD5/SHA1/SHA256）", @"hash", @0],
        @[@"更多工具", @"more", @0],
    ];
    _blocks = rows;
    CGFloat W = MIN(win.bounds.size.width - 48, 310);
    CGFloat titleH = 52, rowH = 44;
    CGFloat cardH = titleH + rowH * rows.count + 12;
    _card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, cardH)];
    _card.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    _card.backgroundColor = [MTTheme isGlass] ? [UIColor colorWithWhite:0.14 alpha:0.96] : [MTTheme panel];
    _card.layer.cornerRadius = 4;
    _card.clipsToBounds = YES;
    [self addSubview:_card];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, 12, W - 40, 26)];
    title.text = @"工具";
    title.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
    title.textColor = [MTTheme text];
    [_card addSubview:title];

    for (NSInteger i = 0; i < (NSInteger)rows.count; i++) {
        NSArray *r = rows[i];
        BOOL disabled = [r[2] integerValue] == 1;
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = CGRectMake(0, titleH + i * rowH, W, rowH);
        b.tag = i;
        [b addTarget:self action:@selector(rowTapped:) forControlEvents:UIControlEventTouchUpInside];

        UIImageView *circle = [[UIImageView alloc] initWithFrame:CGRectMake(20, (rowH - 22) / 2.0, 22, 22)];
        circle.image = [[UIImage systemImageNamed:disabled ? @"circle" : @"circle"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        circle.tintColor = disabled ? [MTTheme textDim] : [MTTheme text];
        circle.alpha = disabled ? 0.45 : 1.0;
        [b addSubview:circle];

        UILabel *lab = [[UILabel alloc] initWithFrame:CGRectMake(60, 0, W - 76, rowH)];
        lab.text = r[0];
        lab.font = [UIFont systemFontOfSize:16];
        lab.textColor = disabled ? [MTTheme textDim] : [MTTheme text];
        lab.alpha = disabled ? 0.6 : 1.0;
        [b addSubview:lab];

        if (!disabled) [MTMaterialRipple enableOnButton:b style:0];
        [_card addSubview:b];
    }

    _card.transform = CGAffineTransformMakeScale(0.92, 0.92);
    _card.alpha = 0;
    [UIView animateWithDuration:0.2 animations:^{
        self->_card.transform = CGAffineTransformIdentity;
        self->_card.alpha = 1;
    }];
}

- (void)dismiss {
    [UIView animateWithDuration:0.16 animations:^{
        self.alpha = 0;
        self.card.transform = CGAffineTransformMakeScale(0.94, 0.94);
    } completion:^(BOOL f) { [self removeFromSuperview]; }];
}

- (void)rowTapped:(UIButton *)b {
    NSArray *r = self.blocks[b.tag];
    NSString *key = r[1];
    if ([r[2] integerValue] == 1) return;
    [self dismiss];
    _MTToolsView *me = self;
    if ([key isEqualToString:@"split"]) [self doSplit];
    else if ([key isEqualToString:@"merge"]) [self doMerge];
    else if ([key isEqualToString:@"encrypt"]) [self doCrypt:YES];
    else if ([key isEqualToString:@"decrypt"]) [self doCrypt:NO];
    else if ([key isEqualToString:@"swap"]) [self doSwap];
    else if ([key isEqualToString:@"symlink"]) [self doSymlink];
    else if ([key isEqualToString:@"shortcut"]) [self doShortcut];
    else if ([key isEqualToString:@"exportlist"]) [self doExportList];
    else if ([key isEqualToString:@"hash"]) [self doHash];
    else if ([key isEqualToString:@"more"]) {
        // 原「工具」动作表：root 命令 / 哈希 / 压缩 / Filza 脚本
        if (self.legacy) self.legacy();
    }
    (void)me;
    if (self.done && ![key isEqualToString:@"more"]) self.done();
}

#pragma mark 文件分割

- (void)doHash {
    NSMutableArray *files = [NSMutableArray array];
    for (MTFileItem *it in self.items) if (!it.isDirectory) [files addObject:it];
    if (!files.count) { [MTAlertCenter showWithTitle:@"文件校验" message:@"请选择至少一个文件"]; return; }
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        NSMutableString *report = [NSMutableString string];
        for (MTFileItem *it in files) {
            NSData *d = [NSData dataWithContentsOfFile:it.path options:NSDataReadingMappedIfSafe error:NULL];
            if (!d) { [report appendFormat:@"%@：读取失败\n\n", it.name]; continue; }
            NSString *md5 = [MTFileStore hexDigestOfData:d algorithm:@"md5"];
            NSString *sha1 = [MTFileStore hexDigestOfData:d algorithm:@"sha1"];
            NSString *sha256 = [MTFileStore hexDigestOfData:d algorithm:@"sha256"];
            [report appendFormat:@"%@\nMD5     %@\nSHA1    %@\nSHA256  %@\n\n", it.name, md5, sha1, sha256];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"文件校验" message:report preferredStyle:UIAlertControllerStyleAlert];
            [ac addAction:[UIAlertAction actionWithTitle:@"复制" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                [UIPasteboard generalPasteboard].string = report;
            }]];
            [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
            [[UIApplication sharedApplication].keyWindow.rootViewController presentViewController:ac animated:YES completion:nil];
        });
    });
}

- (void)doSplit {
    MTFileItem *it = self.anchor;
    if (it.isDirectory) { [MTAlertCenter showWithTitle:@"文件分割" message:@"文件夹不能分割，请先压缩成文件。"]; return; }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"文件分割" message:@"每段大小（MB，例如 10）" preferredStyle:UIAlertControllerStyleAlert];
    ac.textFields.firstObject.text = @"10";
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.keyboardType = UIKeyboardTypeDecimalPad;
        tf.text = @"10";
    }];
    __weak typeof(self) ws = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"分割" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        double mb = [ac.textFields.firstObject.text doubleValue];
        if (mb <= 0 || mb > 2048) { [MTAlertCenter showWithTitle:@"数值无效" message:@"请输入 1 ~ 2048 之间的 MB 数"]; return; }
        [ws runSplit:(long long)(mb * 1024 * 1024)];
    }]];
    [[self topVC] presentViewController:ac animated:YES completion:nil];
}

- (void)runSplit:(long long)partSize {
    MTFileItem *it = self.anchor;
    NSString *src = it.path;
    NSString *name = it.path.lastPathComponent;
    NSString *dir = [src stringByDeletingLastPathComponent];
    [[MTProgressHUD shared] showWithTitle:@"正在分割"];
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        FILE *in = fopen(src.UTF8String, "rb");
        long long total = 0;
        NSString *errMsg = nil;
        if (!in) {
            errMsg = @"读不到源文件";
        } else {
            struct stat st; fstat(fileno(in), &st); total = (long long)st.st_size;
            NSInteger idx = 1;
            NSMutableData *buf = [NSMutableData dataWithLength:(NSUInteger)MIN(partSize, 1 << 20)];
            long long written = 0;
            while (written < total) {
                NSString *part = [dir stringByAppendingPathComponent:
                                  [NSString stringWithFormat:@"%@.part%03ld", name, (long)idx]];
                FILE *out = fopen(part.UTF8String, "wb");
                if (!out) { errMsg = [NSString stringWithFormat:@"写不了 %@", part.lastPathComponent]; break; }
                long long need = MIN(partSize, total - written);
                long long got = 0;
                while (got < need) {
                    size_t chunk = (size_t)MIN((long long)buf.length, need - got);
                    size_t n = fread(buf.mutableBytes, 1, chunk, in);
                    if (n == 0) break;
                    fwrite(buf.mutableBytes, 1, n, out);
                    got += (long long)n;
                    written += (long long)n;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [[MTProgressHUD shared] updateFraction:(CGFloat)((double)written / (double)MAX(total, 1))
                                                       detail:part.lastPathComponent];
                    });
                }
                fclose(out);
                idx++;
            }
            fclose(in);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [[MTProgressHUD shared] hide];
            if (errMsg) [MTAlertCenter showWithTitle:@"分割失败" message:errMsg];
            else [MTAlertCenter showWithTitle:@"分割完成" message:[NSString stringWithFormat:@"源文件 %@\n共 %ld 段，放在同一目录。", name, (long)((total + partSize - 1) / partSize)]];
            if (ws.done) ws.done();
        });
    });
}

#pragma mark 文件合并

- (void)doMerge {
    NSArray<MTFileItem *> *sel = [self orderedItems];
    if (sel.count < 2) return;
    for (MTFileItem *it in sel) {
        if (it.isDirectory) { [MTAlertCenter showWithTitle:@"不能合并文件夹" message:@"文件合并只接受文件，文件夹请先压缩。"]; return; }
    }
    MTFileItem *first = sel.firstObject;
    NSString *dir = [first.path stringByDeletingLastPathComponent];
    NSString *out = [dir stringByAppendingPathComponent:@"合并文件.bin"];
    [[MTProgressHUD shared] showWithTitle:@"正在合并"];
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        FILE *o = fopen(out.UTF8String, "wb");
        NSString *errMsg = nil;
        long long total = 0;
        for (MTFileItem *it in sel) total += it.size;
        long long written = 0;
        if (!o) errMsg = @"写不了输出文件";
        for (MTFileItem *it in sel) {
            if (errMsg) break;
            FILE *in = fopen(it.path.UTF8String, "rb");
            if (!in) { errMsg = [NSString stringWithFormat:@"读不到 %@", it.name]; break; }
            NSMutableData *buf = [NSMutableData dataWithLength:1 << 20];
            while (1) {
                size_t n = fread(buf.mutableBytes, 1, buf.length, in);
                if (n == 0) break;
                fwrite(buf.mutableBytes, 1, n, o);
                written += (long long)n;
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[MTProgressHUD shared] updateFraction:(CGFloat)((double)written / (double)MAX(total, 1)) detail:it.name];
                });
            }
            fclose(in);
        }
        if (o) fclose(o);
        dispatch_async(dispatch_get_main_queue(), ^{
            [[MTProgressHUD shared] hide];
            if (errMsg) {
                [[NSFileManager defaultManager] removeItemAtPath:out error:NULL];
                [MTAlertCenter showWithTitle:@"合并失败" message:errMsg];
            } else {
                [MTAlertCenter showWithTitle:@"合并完成" message:[NSString stringWithFormat:@"已合并 %lu 个文件 →\n%@",
                                                                   (unsigned long)sel.count, out.lastPathComponent]];
            }
            if (ws.done) ws.done();
        });
    });
}

- (NSArray<MTFileItem *> *)orderedItems {
    return [self.items sortedArrayUsingComparator:^NSComparisonResult(MTFileItem *a, MTFileItem *b) {
        return [a.name localizedStandardCompare:b.name];
    }];
}

#pragma mark 加密 / 解密

static NSData *MTDeriveKey(NSString *password) {
    NSMutableData *d = [NSMutableData dataWithLength:CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(password.UTF8String, (CC_LONG)strlen(password.UTF8String), d.mutableBytes);
    return d;
}

- (void)doCrypt:(BOOL)encrypt {
    MTFileItem *it = self.anchor;
    if (it.isDirectory) { [MTAlertCenter showWithTitle:encrypt ? @"文件加密" : @"文件解密" message:@"文件夹不能直接加密，请先压缩成文件。"]; return; }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:encrypt ? @"文件加密" : @"文件解密"
                                                                message:@"输入密码（AES-256，密码错了解不开）"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.secureTextEntry = YES;
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
    }];
    __weak typeof(self) ws = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *pw = ac.textFields.firstObject.text;
        if (!pw.length) { [MTAlertCenter showWithTitle:@"密码为空" message:@"请输入密码"]; return; }
        [ws runCrypt:encrypt password:pw];
    }]];
    [[self topVC] presentViewController:ac animated:YES completion:nil];
}

- (void)runCrypt:(BOOL)encrypt password:(NSString *)pw {
    MTFileItem *it = self.anchor;
    NSString *src = it.path;
    NSString *dir = [src stringByDeletingLastPathComponent];
    NSString *name = it.path.lastPathComponent;
    BOOL encryptedInput = [name.pathExtension.lowercaseString isEqualToString:@"mtc"];
    NSString *outName = encrypt ? [name stringByAppendingString:@".mtc"]
                                : [name stringByDeletingPathExtension];
    if (!encrypt && ![name.pathExtension.lowercaseString isEqualToString:@"mtc"]) {
        [MTAlertCenter showWithTitle:@"不是加密文件" message:@"文件解密只处理 .mtc 文件。"];
        return;
    }
    NSString *dst = [dir stringByAppendingPathComponent:outName];
    [[MTProgressHUD shared] showWithTitle:encrypt ? @"正在加密" : @"正在解密"];
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSData *data = [NSData dataWithContentsOfFile:src options:NSDataReadingMappedIfSafe error:NULL];
        NSData *key = MTDeriveKey(pw);
        NSMutableData *result = [NSMutableData data];
        __block NSString *errMsg = nil;
        if (!data.length) {
            errMsg = @"读不到源文件";
        } else if (encrypt) {
            uint8_t iv[16];
            arc4random_buf(iv, sizeof(iv));
            NSMutableData *hdr = [NSMutableData dataWithBytes:"MTCRYPT1" length:8];
            [hdr appendBytes:iv length:16];
            size_t outLen = data.length + kCCBlockSizeAES128;
            NSMutableData *ct = [NSMutableData dataWithLength:outLen];
            size_t done = 0;
            CCCryptorStatus st = CCCrypt(kCCEncrypt, kCCAlgorithmAES, kCCOptionPKCS7Padding,
                                         key.bytes, kCCKeySizeAES256, iv,
                                         data.bytes, data.length, ct.mutableBytes, outLen, &done);
            if (st != kCCSuccess) errMsg = [NSString stringWithFormat:@"AES 加密失败（%d）", (int)st];
            else { ct.length = done; [result appendData:hdr]; [result appendData:ct]; }
        } else {
            if (data.length < 24) {
                errMsg = @"文件太短，不是有效的 .mtc";
            } else {
                NSRange hr = NSMakeRange(0, 8), ivr = NSMakeRange(8, 16);
                NSString *magic = [[NSString alloc] initWithData:[data subdataWithRange:hr] encoding:NSUTF8StringEncoding];
                if (![magic isEqualToString:@"MTCRYPT1"]) {
                    errMsg = @"不是 MT 加密格式（缺少 MTCRYPT1 头）";
                } else {
                    uint8_t iv[16];
                    [data getBytes:iv range:ivr];
                    NSData *ct = [data subdataWithRange:NSMakeRange(24, data.length - 24)];
                    size_t outLen = ct.length + kCCBlockSizeAES128;
                    NSMutableData *pt = [NSMutableData dataWithLength:outLen];
                    size_t done = 0;
                    CCCryptorStatus st = CCCrypt(kCCDecrypt, kCCAlgorithmAES, kCCOptionPKCS7Padding,
                                                 key.bytes, kCCKeySizeAES256, iv,
                                                 ct.bytes, ct.length, pt.mutableBytes, outLen, &done);
                    if (st != kCCSuccess) errMsg = @"密码不对，或文件已损坏";
                    else { pt.length = done; [result appendData:pt]; }
                }
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [[MTProgressHUD shared] hide];
            if (!errMsg) {
                NSError *werr = nil;
                if (![result writeToFile:dst options:NSDataWritingAtomic error:&werr]) {
                    errMsg = werr.localizedDescription ?: @"写不了输出文件";
                }
            }
            if (errMsg) [MTAlertCenter showWithTitle:encrypt ? @"加密失败" : @"解密失败" message:errMsg];
            else [MTAlertCenter showWithTitle:encrypt ? @"加密完成" : @"解密完成"
                                      message:[NSString stringWithFormat:@"%@\n%@", (encrypt ? @"已生成：" : @"已还原："), outName]];
            if (ws.done) ws.done();
        });
    });
    (void)encryptedInput;
}

#pragma mark 交换文件名

- (void)doSwap {
    NSArray<MTFileItem *> *sel = [self orderedItems];
    if (sel.count < 2) return;
    for (MTFileItem *it in sel) {
        if (it.isDirectory) { [MTAlertCenter showWithTitle:@"交换文件名需要文件" message:@"文件夹请用「重命名」。"]; return; }
    }
    NSString *dir = [sel.firstObject.path stringByDeletingLastPathComponent];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *names = [NSMutableArray array];
    for (MTFileItem *it in sel) [names addObject:it.name];
    // 先改临时名，避免互换时撞名
    NSMutableArray *temps = [NSMutableArray array];
    BOOL ok = YES;
    NSString *err = nil;
    for (NSInteger i = 0; i < (NSInteger)sel.count; i++) {
        MTFileItem *it = sel[i];
        NSString *tmp = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@".mt_swap_%ld_%d", (long)i, arc4random_uniform(9999)]];
        if (![fm moveItemAtPath:it.path toPath:tmp error:NULL]) { ok = NO; err = it.name; break; }
        [temps addObject:tmp];
    }
    if (ok) {
        for (NSInteger i = 0; i < (NSInteger)temps.count; i++) {
            NSString *newName = names[(i + temps.count - 1) % temps.count];   // 名字整体轮换一位
            NSString *dst = [dir stringByAppendingPathComponent:newName];
            if ([fm fileExistsAtPath:dst]) {
                ok = NO; err = newName; break;
            }
            if (![fm moveItemAtPath:temps[i] toPath:dst error:NULL]) { ok = NO; err = newName; break; }
        }
    }
    if (!ok) {
        // 尽力回滚
        for (NSInteger i = 0; i < (NSInteger)temps.count; i++) {
            MTFileItem *it = sel[i];
            [fm moveItemAtPath:temps[i] toPath:it.path error:NULL];
        }
        [MTAlertCenter showWithTitle:@"交换失败" message:[NSString stringWithFormat:@"卡在 %@（可能已存在同名文件）", err ?: @"未知"]];
        return;
    }
    if (self.done) self.done();
}

#pragma mark 软链接 / 快捷方式

- (void)doSymlink {
    MTFileItem *it = self.anchor;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"创建软链接" message:@"链接指向的路径（绝对路径）" preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = it.path;
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    __weak typeof(self) ws = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"创建" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *target = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (!target.length) return;
        NSString *dir = it.path.stringByDeletingLastPathComponent;
        NSString *base = target.lastPathComponent.length ? target.lastPathComponent : @"link";
        NSString *link = [dir stringByAppendingPathComponent:base];
        NSInteger n = 1;
        while ([[NSFileManager defaultManager] fileExistsAtPath:link]) {
            link = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@ (%ld)", base, (long)n++]];
            if (n > 20) break;
        }
        BOOL ok = (symlink(target.UTF8String, link.UTF8String) == 0);
        if (!ok) {
            NSString *tool = MTSystemToolPath(@"ln");
            NSDictionary *r = tool.length ? MTShellRunPrivileged(@[tool, @"-s", target, link], @"/var/mobile", 20) : nil;
            ok = ([r[@"status"] intValue] == 0);
        }
        if (!ok) { [MTAlertCenter showWithTitle:@"创建失败" message:@"symlink 被拒绝（目标目录可能只读或需要 root）"]; return; }
        [MTAlertCenter showWithTitle:@"软链接已创建"
                             message:[NSString stringWithFormat:@"%@\n→ %@", link.lastPathComponent, target]];
        if (ws.done) ws.done();
    }]];
    [[self topVC] presentViewController:ac animated:YES completion:nil];
}

- (void)doShortcut {
    MTFileItem *it = self.anchor;
    NSString *dir = it.path.stringByDeletingLastPathComponent;
    NSString *link = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@ 快捷方式", it.name]];
    NSInteger n = 1;
    while ([[NSFileManager defaultManager] fileExistsAtPath:link]) {
        link = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@ 快捷方式 (%ld)", it.name, (long)n++]];
        if (n > 20) break;
    }
    BOOL ok = (symlink(it.path.UTF8String, link.UTF8String) == 0);
    if (!ok) {
        NSString *tool = MTSystemToolPath(@"ln");
        NSDictionary *r = tool.length ? MTShellRunPrivileged(@[tool, @"-s", it.path, link], @"/var/mobile", 20) : nil;
        ok = ([r[@"status"] intValue] == 0);
    }
    if (!ok) { [MTAlertCenter showWithTitle:@"创建失败" message:@"symlink 被拒绝（目录可能只读）"]; return; }
    if (self.done) self.done();
}

#pragma mark 导出文件列表

- (void)doExportList {
    MTFileItem *it = self.anchor;
    NSString *dir = it.isDirectory ? it.path : [it.path stringByDeletingLastPathComponent];
    NSString *out = [dir stringByAppendingPathComponent:@"文件列表.txt"];
    [[MTProgressHUD shared] showWithTitle:@"正在导出列表"];
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        NSArray *names = [fm contentsOfDirectoryAtPath:dir error:NULL] ?: @[];
        NSDateFormatter *df = [[NSDateFormatter alloc] init];
        df.dateFormat = @"yyyy-MM-dd HH:mm:ss";
        NSMutableString *text = [NSMutableString stringWithFormat:@"目录：%@\n条目：%lu\n\n", dir, (unsigned long)names.count];
        NSArray *sorted = [names sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
        for (NSString *n in sorted) {
            NSString *p = [dir stringByAppendingPathComponent:n];
            NSDictionary *a = [fm attributesOfItemAtPath:p error:NULL];
            BOOL isDir = [a[NSFileType] isEqual:NSFileTypeDirectory];
            long long size = [a[NSFileSize] longLongValue];
            NSDate *d = a[NSFileModificationDate];
            [text appendFormat:@"%@\t%@\t%@\t%lld\n", isDir ? @"[目录]" : @"[文件]", n,
             d ? [df stringFromDate:d] : @"-", size];
        }
        NSError *err = nil;
        BOOL ok = [text writeToFile:out atomically:YES encoding:NSUTF8StringEncoding error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            [[MTProgressHUD shared] hide];
            if (!ok) [MTAlertCenter showWithTitle:@"导出失败" message:err.localizedDescription ?: @"写不了文件（目录可能只读）"];
            else [MTAlertCenter showWithTitle:@"已导出" message:out];
            if (ws.done) ws.done();
        });
    });
}

- (UIViewController *)topVC {
    UIViewController *vc = [UIApplication sharedApplication].keyWindow.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

@end

@implementation MTToolsPanel

static _MTToolsView *_current = nil;

+ (void)showForItem:(MTFileItem *)item items:(NSArray<MTFileItem *> *)items window:(UIWindow *)win done:(void (^)(void))done legacy:(void (^)(void))legacy {
    if (!item || !win) return;
    [_current removeFromSuperview];
    _MTToolsView *v = [[_MTToolsView alloc] init];
    v.anchor = item;
    v.items = items.count ? items : @[item];
    v.done = done;
    v.legacy = legacy;
    v.frame = win.bounds;
    _current = v;
    [win addSubview:v];
    [v buildInWindow:win];
}

@end
