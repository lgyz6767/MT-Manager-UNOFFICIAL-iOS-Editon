#import "MTDebEditorController.h"
#import "MTDebPackage.h"
#import "MTBuildFlags.h"
#import "MTShell.h"
#import "MTTheme.h"
#import "MTAlertCenter.h"
#import "MTiPadCompat.h"

@interface MTDebEditorController () <UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, copy) NSString *debPath;
@property (nonatomic, strong) MTDebPackage *pkg;
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UITextField *fPackage, *fName, *fVersion, *fIcon;
@property (nonatomic, strong) UITextView *fDesc;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIImageView *iconPreview;
@property (nonatomic, strong) NSData *iconPNG;
@end

@implementation MTDebEditorController

- (instancetype)initWithDebPath:(NSString *)path {
    if ((self = [super init])) {
        _debPath = [path copy];
        self.title = @"包信息";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [MTTheme bg];
    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(closeTapped)];
    NSString *err = nil;
    _pkg = [MTDebPackage openPath:self.debPath error:&err];
    if (!_pkg) {
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectInset(self.view.bounds, 20, 0)];
        l.numberOfLines = 0;
        l.textAlignment = NSTextAlignmentCenter;
        l.text = [NSString stringWithFormat:@"读不出这个 deb：\n%@", err ?: @"未知错误"];
        l.textColor = [MTTheme textDim];
        [self.view addSubview:l];
        return;
    }
    [self buildForm];
    MTAutoresizeForResize(self.view, YES);
}

- (UILabel *)caption:(NSString *)text y:(CGFloat *)y {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(16, *y, self.view.bounds.size.width - 32, 18)];
    l.text = text;
    l.font = [UIFont systemFontOfSize:12];
    l.textColor = [MTTheme textDim];
    [_scroll addSubview:l];
    *y += 20;
    return l;
}

- (UITextField *)field:(NSString *)value y:(CGFloat *)y {
    UITextField *tf = [[UITextField alloc] initWithFrame:CGRectMake(16, *y, self.view.bounds.size.width - 32, 34)];
    tf.text = value ?: @"";
    tf.font = [UIFont systemFontOfSize:15];
    tf.textColor = [MTTheme text];
    tf.backgroundColor = [MTTheme cell];
    tf.layer.cornerRadius = 6;
    tf.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 10, 34)];
    tf.leftViewMode = UITextFieldViewModeAlways;
    tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    tf.autocorrectionType = UITextAutocorrectionTypeNo;
    tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
    [_scroll addSubview:tf];
    *y += 42;
    return tf;
}

- (void)buildForm {
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    _scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, w, h - 100)];
    _scroll.alwaysBounceVertical = YES;
    [self.view addSubview:_scroll];
    CGFloat y = 16;

    [self caption:@"包名（Package）" y:&y]; _fPackage = [self field:_pkg.packageID y:&y];
    [self caption:@"插件名字（Name）" y:&y]; _fName = [self field:_pkg.displayName y:&y];
    [self caption:@"版本（Version）" y:&y]; _fVersion = [self field:_pkg.versionString y:&y];
    [self caption:@"图标（Icon：可填 URL，或点下面选图直接打进包里）" y:&y]; _fIcon = [self field:_pkg.fields[@"Icon"] y:&y];

    // 图标预览 + 选图（PNG 会写进 data.tar，control 指向安装后的 file:// 路径）
    _iconPreview = [[UIImageView alloc] initWithFrame:CGRectMake(16, y, 64, 64)];
    _iconPreview.contentMode = UIViewContentModeScaleAspectFit;
    _iconPreview.backgroundColor = [MTTheme cell];
    _iconPreview.layer.cornerRadius = 12;
    _iconPreview.clipsToBounds = YES;
    [_scroll addSubview:_iconPreview];
    UIButton *pick = [UIButton buttonWithType:UIButtonTypeSystem];
    pick.frame = CGRectMake(92, y + 16, 150, 32);
    [pick setTitle:@"选择图标图片" forState:UIControlStateNormal];
    [pick setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    pick.titleLabel.font = [UIFont systemFontOfSize:15];
    [pick addTarget:self action:@selector(pickIcon) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:pick];
    y += 76;

    [self caption:@"描述（Description）" y:&y];
    _fDesc = [[UITextView alloc] initWithFrame:CGRectMake(16, y, w - 32, 120)];
    _fDesc.text = _pkg.descText;
    _fDesc.font = [UIFont systemFontOfSize:15];
    _fDesc.textColor = [MTTheme text];
    _fDesc.backgroundColor = [MTTheme cell];
    _fDesc.layer.cornerRadius = 6;
    _fDesc.textContainerInset = UIEdgeInsetsMake(8, 6, 8, 6);
    [_scroll addSubview:_fDesc];
    y += 130;

    _statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, y, w - 32, 44)];
    _statusLabel.numberOfLines = 2;
    _statusLabel.font = [UIFont systemFontOfSize:12];
    _statusLabel.textColor = [MTTheme textDim];
    _statusLabel.text = [NSString stringWithFormat:@"%@  ·  %@\n改动会回写 control 并重建 deb（原包留 .mtbak）", _pkg.packageID, self.debPath.lastPathComponent];
    [_scroll addSubview:_statusLabel];
    y += 52;
    _scroll.contentSize = CGSizeMake(w, y + 20);

    // 底部固定操作条
    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, h - 100, w, 100)];
    bar.backgroundColor = [MTTheme cell];
    [self.view addSubview:bar];
    NSArray *titles = MTDebInstallAvailable() ? @[@"保存", @"终端安装", @"Sileo 安装"] : @[@"保存"];
    NSArray *sels   = MTDebInstallAvailable() ? @[NSStringFromSelector(@selector(saveTapped)), NSStringFromSelector(@selector(installTerminal)), NSStringFromSelector(@selector(installSileo))] : @[NSStringFromSelector(@selector(saveTapped))];
    CGFloat bw = (w - 32) / 3.0;
    for (NSInteger i = 0; i < 3; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(16 + i * bw, 24, bw - 8, 40);
        [b setTitle:titles[i] forState:UIControlStateNormal];
        [b setTitleColor:(i == 0 ? [UIColor whiteColor] : [MTTheme accent]) forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        b.backgroundColor = (i == 0 ? [UIColor colorWithRed:0.24 green:0.51 blue:0.96 alpha:1.0] : [MTTheme bg]);
        b.layer.cornerRadius = 6;
        [b addTarget:self action:NSSelectorFromString(sels[i]) forControlEvents:UIControlEventTouchUpInside];
        [bar addSubview:b];
    }
}

#pragma mark - 动作

- (void)closeTapped { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)pickIcon {
    UIImagePickerController *p = [[UIImagePickerController alloc] init];
    p.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<NSString *,id> *)info {
    UIImage *img = info[UIImagePickerControllerOriginalImage];
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (!img) return;
    // 统一缩到 128×128 PNG，避免把大图塞进包
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(128, 128), NO, 1.0);
    CGFloat side = MIN(img.size.width, img.size.height);
    [img drawInRect:CGRectMake((128 - (img.size.width / side) * 128) / 2.0,
                               (128 - (img.size.height / side) * 128) / 2.0,
                               (img.size.width / side) * 128,
                               (img.size.height / side) * 128)];
    UIImage *scaled = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    _iconPNG = UIImagePNGRepresentation(scaled);
    _iconPreview.image = scaled;
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
}

- (void)saveTapped {
    [self.view endEditing:YES];
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    if (_fPackage.text.length) d[@"Package"] = _fPackage.text;
    if (_fName.text.length) d[@"Name"] = _fName.text;
    if (_fVersion.text.length) d[@"Version"] = _fVersion.text;
    if (_fIcon.text.length) d[@"Icon"] = _fIcon.text;
    d[@"Description"] = _fDesc.text ?: @"";
    NSString *err = nil;
    BOOL ok = NO;
    if (_iconPNG.length) {
        ok = [_pkg setIconPNG:_iconPNG error:&err];
        if (ok) {
            // 图标已经写进 data.tar，Icon 字段同步为安装路径
            _fIcon.text = _pkg.fields[@"Icon"];
            ok = [_pkg saveFields:d error:&err];
        }
    } else {
        ok = [_pkg saveFields:d error:&err];
    }
    if (ok) {
        [MTAlertCenter showWithTitle:@"已保存" message:_iconPNG.length
            ? @"图标已写进 data.tar，control 的 Icon 指向安装路径，deb 已重建。原包留了 .mtbak 备份。"
            : @"control 已回写，deb 已重建。原包留了 .mtbak 备份。"];
        if (self.onFinished) self.onFinished();
    } else {
        [MTAlertCenter showWithTitle:@"保存失败" message:err ?: @"未知错误"];
    }
}

- (void)installTerminal {
    NSString *dpkg = MTSystemToolPath(@"dpkg");
    if (!dpkg.length) {
        [MTAlertCenter showWithTitle:@"找不到 dpkg" message:@"装个 dpkg（或 Sileo）再试"];
        return;
    }
    NSString *q = [self.debPath stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"];
    [self runArgv:@[dpkg, @"-i", self.debPath]
             shellCmd:[NSString stringWithFormat:@"'%@' -i '%@'; rc=$?; echo EXIT=$rc; exit $rc", dpkg, q]
               title:@"终端安装"];
}

- (void)installSileo {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = @"/var/mobile/Documents/MTFileDeb";
    [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *dst = [dir stringByAppendingPathComponent:self.debPath.lastPathComponent];
    if (![fm copyItemAtPath:self.debPath toPath:dst error:nil]) {
        [MTAlertCenter showWithTitle:@"推送失败" message:@"复制到 Documents 失败（可能是权限问题）"];
        return;
    }
    UIDocumentInteractionController *dc = [UIDocumentInteractionController interactionControllerWithURL:[NSURL fileURLWithPath:dst]];
    if (![dc presentOpenInMenuFromRect:self.view.bounds inView:self.view animated:YES]) {
        [MTAlertCenter showWithTitle:@"没有可用的安装器"
                             message:[NSString stringWithFormat:@"已复制到：\n%@\n\n没有应用注册 .deb，可先装 Sileo 再用“打开方式”安装。", dst]];
    } else {
        if (self.onFinished) self.onFinished();
    }
}

- (void)runArgv:(NSArray<NSString *> *)argv shellCmd:(NSString *)cmd title:(NSString *)title {
    _statusLabel.text = @"正在执行…";
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSString *sh = MTSystemShellPath();
        NSDictionary *r;
        // 先 root 助手 / sudo -n，最后才退回普通权限（不退回就看不到原始报错）
        if (MTRootHelperAvailable() || MTSystemToolPath(@"sudo").length) {
            if ([argv.lastObject hasSuffix:@".deb"] || [argv containsObject:@"-i"]) {
                r = MTShellInstallDeb([argv.lastObject isKindOfClass:[NSString class]] ? argv.lastObject : cmd, NO, 180);
            } else {
                r = MTShellRunPrivileged(argv, @"/var/mobile", 180);
            }
        } else if ([[NSFileManager defaultManager] isExecutableFileAtPath:sh]) {
            r = MTShellRun(@[ sh, @"-c", cmd ], @"/var/mobile", 180);
            // 没有 root 时明确补一句，而不是只给 dpkg 的原文
            if ([r[@"status"] intValue] != 0) {
                NSString *probe = MTRootHelperProbe();
                NSString *hint = [NSString stringWithFormat:@"\n\n[没有可用的 root 助手（实测 id -u = %@）]\n在终端执行：\nchown 0:0 /var/jb/usr/bin/mtroothelper && chmod 4755 /var/jb/usr/bin/mtroothelper\n然后重新打开 MT 管理器再点终端安装。", probe];
                r = @{@"status": r[@"status"], @"output": [(r[@"output"] ?: @"") stringByAppendingString:hint]};
            }
        } else {
            r = @{@"status": @(-1), @"output": @"设备上没有可用的 shell（/bin/sh 在 rootless 上不存在）"};
        }
        NSString *out = [r[@"output"] description];
        NSInteger st = [r[@"status"] integerValue];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.statusLabel.text = [NSString stringWithFormat:@"退出码 %ld", (long)st];
            UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                        message:(out.length ? out : @"（无输出）")
                                                                 preferredStyle:UIAlertControllerStyleAlert];
            [ac addAction:[UIAlertAction actionWithTitle:@"拷贝" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                [UIPasteboard generalPasteboard].string = out ?: @"";
            }]];
            [ac addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
            [self presentViewController:ac animated:YES completion:nil];
            if (st == 0 && self.onFinished) self.onFinished();
        });
    });
}

@end
