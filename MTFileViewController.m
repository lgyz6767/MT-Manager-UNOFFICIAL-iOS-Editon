#import "MTFileTypes.h"
#import "MTFileViewController.h"
#import "MTRootFS.h"
#import "MTCrashLog.h"
#import "MTIconScale.h"
#import "MTHaptic.h"
#import "MTEnv.h"
#import "MTShell.h"
#import "MTMCPController.h"
#import "MTExtensionsHubController.h"
#import "MTExtensionMarketController.h"
#import "MTZipEdit.h"
#import "MTNet.h"
#import "MTIPATools.h"
#import "MTCompress.h"
#import "MTArchive.h"
#import "MTProgressHUD.h"
#import "MTJBPath.h"
#import "MTMaterialRipple.h"
#import "MTMaterialAlert.h"
#import <QuickLook/QuickLook.h>
#if __has_include(<UniformTypeIdentifiers/UniformTypeIdentifiers.h>)
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#endif
#import "MTFilePaneView.h"
#import "MTAudioPlayerController.h"
#import "MTFileVectorIcon.h"
#import "MTFileStore.h"
#import "MTConflictSheet.h"

// 移动/复制时同名冲突的处理策略：-1 表示逐项询问
static const NSInteger MTConflictAskOverwrite = -1;
#import "MTTheme.h"
#import "MTTutorial.h"
#import "MTIconScale.h"
#import "MTHaptic.h"
#import "MTAndroidBackLink.h"
#import "MTAndroidBack.h"
#import <sys/wait.h>
#import <zlib.h>
#import <unistd.h>
#import "MTTextViewerController.h"
#import "MTExtV2.h"
#import "MTExtSafety.h"
#import "MTPreferenceLoader.h"
#import "MTPlistViewerController.h"
#import "MTImageViewerController.h"
#import "MTInfoController.h"
#import "MTPropsPanel.h"
#import "MTSettingsController.h"
#import "MTSideFeatures.h"
#import "MTTerminalController.h"
#import "MTExtensionManagerController.h"
#import "LGLiquidAssAdapter.h"
#import "MTAlertCenter.h"

extern void BootLog(NSString *msg);   // AppDelegate.m 定义：启动自诊断日志（boot.log）

extern NSString *const MTThemeSettingsChangedNotification;

@interface MTFileViewController (MTBackHandoff)
- (void)performSwipeBack;
- (void)fetchPackagesAtIndex:(NSInteger)idx firstErr:(NSString *)firstErr;
@end

static NSString *const kMTBackHandoffNotif = @"com.lgyz.mt.mtback";

static void MTBackHandoffCallback(CFNotificationCenterRef center, void *observer, CFStringRef name,
                                  const void *object, CFDictionaryRef info) {
    MTFileViewController *vc = (__bridge MTFileViewController *)observer;
    dispatch_async(dispatch_get_main_queue(), ^{ [vc performSwipeBack]; });
}

@interface MTFileViewController () <MTFilePaneViewDelegate, UITableViewDataSource, UITableViewDelegate, UIGestureRecognizerDelegate, QLPreviewControllerDataSource, UIDocumentPickerDelegate, MTTutorialHost, UITextViewDelegate> {
    UIView *_bookmarkPanel;
    UIButton *_bookmarkMask;
    UISegmentedControl *_bookmarkSeg;
    UITableView *_bookmarkTable;
    NSArray *_bmData;
}
- (void)performSwipeBack;
- (void)installBackGesture;
- (void)doExtractVirtualItems:(NSArray<MTFileItem *> *)items fromZip:(NSString *)zip toDir:(NSString *)destDir preserveInnerPath:(BOOL)preserve;
- (BOOL)openArchivePathUnguarded:(NSString *)path inPane:(MTFilePaneView *)pane;
@property (nonatomic, strong) NSURL *quickLookURL;
@property (nonatomic, strong) MTFilePaneView *leftPane;
@property (nonatomic, strong) MTFilePaneView *rightPane;
@property (nonatomic, strong) MTFilePaneView *primaryPane;
@property (nonatomic, strong) UIView *divider;
@property (nonatomic, strong) UIView *toolbar;
@property (nonatomic, strong) UIView *toolbarLine;
@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UIButton *topMoreButton;
@property (nonatomic, strong) UILabel *topPathLabel;
@property (nonatomic, strong) UILabel *topInfoLabel;
@property (nonatomic, strong) UIButton *topSettingsButton;
@property (nonatomic, strong) NSMutableArray<UIButton *> *toolButtons;
@property (nonatomic, strong) MTSettingsController *settingsVC;
@property (nonatomic, strong) UIView *sidebarMask;
@property (nonatomic, strong) UIVisualEffectView *glassBlur;
@property (nonatomic, strong) UIView *glassTopAnchor;
@property (nonatomic, strong) UIView *glassToolAnchor;
@property (nonatomic, strong) UIView *glassLeftAnchor;
@property (nonatomic, strong) UIView *glassRightAnchor;
@property (nonatomic, weak) UILabel *aboutEnvLabel;   // 关于面板里显示「利用方式」的那一行
@end

static NSString *MTICloudDocsDir(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    // 1) iCloud Drive 的展示路径：可能是指向 FileProvider 容器的符号链接，先解链接再判断
    NSString *p = @"/var/mobile/Library/Mobile Documents/com~apple~CloudDocs";
    NSString *real = [p stringByResolvingSymlinksInPath];
    for (NSString *cand in @[real ?: @"", p]) {
        if (!cand.length) continue;
        NSArray *c = [fm contentsOfDirectoryAtPath:cand error:NULL];
        if (c.count) return cand;
    }
    // 2) 展示路径为空/不可读时，直接找 CloudDocs 的 AppGroup 容器（group.com.apple.CloudDocs）
    NSString *groupRoot = @"/var/mobile/Containers/Shared/AppGroup";
    NSMutableArray *emptyCandidates = [NSMutableArray array];
    for (NSString *uuid in [fm contentsOfDirectoryAtPath:groupRoot error:NULL] ?: @[]) {
        NSString *dir = [groupRoot stringByAppendingPathComponent:uuid];
        NSDictionary *meta = [NSDictionary dictionaryWithContentsOfFile:
            [dir stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"]];
        NSString *ident = meta[@"MCMMetadataIdentifier"];
        if (![ident isKindOfClass:[NSString class]]) continue;
        if (!([ident isEqualToString:@"group.com.apple.CloudDocs"] ||
              [ident hasPrefix:@"group.com.apple.CloudDocs"] ||
              [ident isEqualToString:@"group.com.apple.FileProvider.iCloudDrive"])) continue;
        NSString *storage = [dir stringByAppendingPathComponent:@"File Provider Storage"];
        NSArray *c = [fm contentsOfDirectoryAtPath:storage error:NULL];
        if (c.count) return storage;
        if ([fm fileExistsAtPath:storage]) [emptyCandidates addObject:storage];
    }
    // 3) 真没有内容时至少落到存在的那条，避免列表报“不可读”
    if ([fm fileExistsAtPath:real]) return real;
    if (emptyCandidates.count) return emptyCandidates.firstObject;
    if ([fm fileExistsAtPath:p]) return p;
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Mobile Documents/com~apple~CloudDocs"];
}
// “文件”App 里「我的 iPhone」= FileProvider 本地存储 AppGroup
static NSString *MTOnMyPhoneDir(void) {
    static NSString *cached; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *root = @"/var/mobile/Containers/Shared/AppGroup";
        // 容器目录名是 UUID，必须读 metadata 里的 MCMMetadataIdentifier 才是 AppGroup 标识
        for (NSString *uuid in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:root error:NULL] ?: @[]) {
            NSString *dir = [root stringByAppendingPathComponent:uuid];
            NSDictionary *meta = [NSDictionary dictionaryWithContentsOfFile:
                [dir stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"]];
            if (![meta[@"MCMMetadataIdentifier"] isEqual:@"group.com.apple.FileProvider.LocalStorage"]) continue;
            NSString *p = [dir stringByAppendingPathComponent:@"File Provider Storage"];
            if ([[NSFileManager defaultManager] fileExistsAtPath:p]) { cached = p; return; }
        }
        NSString *fb = @"/var/mobile/Library/Mobile Documents";
        if ([[NSFileManager defaultManager] fileExistsAtPath:fb]) cached = fb;
        else cached = @"/var/mobile";
    });
    return cached;
}
// 运行时实测环境：万用版在 TrollStore / rootless / roothide / 纯沙盒 上都显示真实值
static NSString *MTJailbreakKind(void) {
    return MTEnvTitle();
}
static int MTRunShellIPA(NSString *cmd) {
    pid_t pid = fork();
    if (pid == 0) {
        NSString *sh = MTSystemShellPath();
        execl(sh.UTF8String, "sh", "-c", cmd.UTF8String, (char *)NULL);
        _exit(127);
    }
    int st = 0;
    waitpid(pid, &st, 0);
    return st;
}

// ---- 直接从 IPA（zip）里读指定条目，不依赖外部 unzip ----
static uint16_t MTLe16(const uint8_t *p) { return (uint16_t)(p[0] | (p[1] << 8)); }
static uint32_t MTLe32(const uint8_t *p) { return (uint32_t)(p[0] | (p[1] << 8) | (p[2] << 16) | ((uint32_t)p[3] << 24)); }

static NSString *MTFormatSize(unsigned long long b) {
    if (b >= 1073741824ULL) return [NSString stringWithFormat:@"%.2fG", b / 1073741824.0];
    if (b >= 1048576ULL) return [NSString stringWithFormat:@"%.2fM", b / 1048576.0];
    if (b >= 1024ULL) return [NSString stringWithFormat:@"%.1fK", b / 1024.0];
    return [NSString stringWithFormat:@"%lluB", b];
}

static NSData *MTZipReadEntry(NSString *zipPath, NSString *suffix) {
    NSData *all = [NSData dataWithContentsOfFile:zipPath options:NSDataReadingMappedIfSafe error:NULL];
    if (all.length < 22) return nil;
    const uint8_t *p = (const uint8_t *)all.bytes;
    NSUInteger len = all.length;
    NSUInteger lower = len > 66000 ? len - 66000 : 0;
    NSUInteger eocd = NSNotFound;
    for (NSUInteger i = len - 22; i >= lower; i--) {
        if (p[i] == 0x50 && p[i + 1] == 0x4B && p[i + 2] == 0x05 && p[i + 3] == 0x06) { eocd = i; break; }
        if (i == 0) break;
    }
    if (eocd == NSNotFound) return nil;
    uint32_t cdOff = MTLe32(p + eocd + 16);
    uint16_t count = MTLe16(p + eocd + 10);
    uint32_t lo = 0xFFFFFFFFu, method = 0, csize = 0, usize = 0;
    NSUInteger o = cdOff;
    for (uint16_t k = 0; k < count; k++) {
        if (o + 46 > len || p[o] != 0x50 || p[o + 1] != 0x4B || p[o + 2] != 0x01 || p[o + 3] != 0x02) break;
        uint16_t nlen = MTLe16(p + o + 28), elen = MTLe16(p + o + 30), clen = MTLe16(p + o + 32);
        NSString *name = [[NSString alloc] initWithBytes:p + o + 46 length:nlen encoding:NSUTF8StringEncoding];
        if ([name hasSuffix:suffix] && [name hasPrefix:@"Payload/"] && [[name componentsSeparatedByString:@"/"] count] == 3) {
            method = MTLe16(p + o + 10);
            csize = MTLe32(p + o + 20); usize = MTLe32(p + o + 24);
            lo = MTLe32(p + o + 42);
            break;
        }
        o += 46 + nlen + elen + clen;
    }
    if (lo == 0xFFFFFFFFu || lo + 30 > len) return nil;
    uint16_t nlen2 = MTLe16(p + lo + 26), elen2 = MTLe16(p + lo + 28);
    NSUInteger dataOff = lo + 30 + nlen2 + elen2;
    if (dataOff + csize > len) return nil;
    if (method == 0) return [all subdataWithRange:NSMakeRange(dataOff, csize)];
    NSMutableData *out = [NSMutableData dataWithLength:usize];
    z_stream zs; memset(&zs, 0, sizeof zs);
    if (inflateInit2(&zs, -15) != Z_OK) return nil;
    zs.next_in = (Bytef *)(p + dataOff); zs.avail_in = csize;
    zs.next_out = (Bytef *)out.mutableBytes; zs.avail_out = usize;
    int r = inflate(&zs, Z_FINISH);
    inflateEnd(&zs);
    if (r != Z_STREAM_END && r != Z_OK) return nil;
    return out;
}

#pragma mark - 排序方式面板（按名称/大小/日期 + 仅当前文件夹 + 倒序）

@interface MTSortPanelController : UIViewController
@property (nonatomic, weak) MTFilePaneView *pane;
@property (nonatomic, strong) UISwitch *scopeSwitch;
@property (nonatomic, strong) UISwitch *descSwitch;
@property (nonatomic, strong) NSMutableArray<UIButton *> *optionButtons;
@end

@implementation MTFileViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    @try {
        BootLog(@"viewDidLoad 1/7: 主题初始化");
        // 应用已保存的主题与分割栏宽度
        // 默认主题 = MT 黑（mt_theme_mode 未设置时走 MTBlack）；3（旧玻璃）折算成跟随系统
        MTThemeMode savedMode = MTThemeModeMTBlack;
        if ([[NSUserDefaults standardUserDefaults] objectForKey:@"mt_theme_mode"]) {
            savedMode = (MTThemeMode)[[NSUserDefaults standardUserDefaults] integerForKey:@"mt_theme_mode"];
            if (savedMode == MTThemeModeGlass) savedMode = MTThemeModeBlue;
        }
        [MTTheme setMode:savedMode];
        self.view.backgroundColor = [MTTheme panel];

        BootLog(@"viewDidLoad 2/7: 创建双栏");
        _leftPane = [[MTFilePaneView alloc] init];
        _rightPane = [[MTFilePaneView alloc] init];
        _leftPane.isLeftPane = YES;
        _rightPane.isLeftPane = NO;
        _leftPane.peerDirectory = _rightPane.currentDirectory;
        _rightPane.peerDirectory = _leftPane.currentDirectory;
        _leftPane.delegate = self;
        _rightPane.delegate = self;
        _divider = [[UIView alloc] init];
        _divider.backgroundColor = [MTTheme accentDim];

        BootLog(@"viewDidLoad 3/7: 顶栏底栏");
        [self buildTopBar];
        [self.view addSubview:_leftPane];
        [self.view addSubview:_rightPane];
        [self.view addSubview:_divider];
        [self buildToolbar];

        // MT 风格：双栏默认同路径
        BootLog(@"viewDidLoad 4/7: 加载 /var/mobile");
        [_leftPane setCurrentDirectory:@"/var/mobile"];
        [_rightPane setCurrentDirectory:@"/var/mobile"];
        [_leftPane reloadData];
        [_rightPane reloadData];
        self.primaryPane = _leftPane;
        _leftPane.isPrimary = YES;
        [self updateTopBar];


        // 实验室手势 v0.1.12-83：启动路径零手势（排查闪退）；界面显示后按开关注册（见 viewDidAppear）
        BootLog(@"viewDidLoad 5/7: 注册通知");
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applySettings)
                                                     name:MTThemeSettingsChangedNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(compressDidFinish:)
                                                     name:@"MTCompressDidFinish" object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(handleNavigateToPath:)
                                                     name:@"MTNavigateToPath" object:nil];
        BootLog(@"viewDidLoad 6/7: applyGlass");
        [self applyGlass];
        BootLog(@"viewDidLoad 7/7: 完成");
    } @catch (NSException *e) {
        BootLog([NSString stringWithFormat:@"viewDidLoad 异常: %@ | %@", e.name, e.reason]);
        // 兜底：不闪退，显示纯色界面（问题点已在 boot.log 定位）
        self.view.backgroundColor = [UIColor blackColor];
    }
}

// 已安装应用等页面请求跳转目录
- (void)compressDidFinish:(NSNotification *)n {
    NSString *dest = n.object;
    if (![dest isKindOfClass:[NSString class]] || !dest.length) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.primaryPane markNewFileAndReload:dest];
        [self.leftPane reloadData];
        [self.rightPane reloadData];
        [self updateTopBar];
    });
}

- (void)handleNavigateToPath:(NSNotification *)n {
    NSString *path = n.userInfo[@"path"];
    if (!path.length) return;
    // 传进来的是文件时落到它所在目录，避免把文件当目录打开
    BOOL isDir = NO;
    if ([[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isDir] && !isDir) {
        path = [path stringByDeletingLastPathComponent];
    }
    NSString *select = n.userInfo[@"select"];
    if (![select isKindOfClass:[NSString class]]) select = nil;
    [self dismissViewControllerAnimated:NO completion:^{
        MTFilePaneView *pane = self.primaryPane;
        if (![pane.currentDirectory isEqualToString:path]) {
            [pane pushHistory];
            pane.currentDirectory = path;
            pane.enterAnimated = YES;
            [pane reloadData];
        }
        if (select.length) {
            // 分享进来的文件：定位到目录后再把它标绿，方便一眼找到
            [self mtRefreshPane:pane untilFileAppears:select attempts:6];
        } else {
            [pane reloadData];
            [self.leftPane reloadData];
            [self.rightPane reloadData];
        }
        [self updateTopBar];
    }];
}

// 分享/打开方式进来的文件，落盘常常比跳转晚半拍（扩展或系统还在拷贝），
// 只刷新一次会看到空目录、必须手动下拉才出现。这里按 0.4s 一轮轮询，
// 文件出现就标绿并停下，最多试 attempts 次（约 2.4s）。
- (void)mtRefreshPane:(MTFilePaneView *)pane untilFileAppears:(NSString *)file attempts:(NSInteger)attempts {
    if (!file.length) { [pane reloadData]; return; }
    BOOL exists = [[NSFileManager defaultManager] fileExistsAtPath:file];
    if (exists || attempts <= 0) {
        [pane markNewFileAndReload:file];
        [self.leftPane reloadData];
        [self.rightPane reloadData];
        if (exists) [self toast:[NSString stringWithFormat:@"已定位 %@", [file lastPathComponent]]];
        return;
    }
    [pane reloadData];
    __weak typeof(self) ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [ws mtRefreshPane:pane untilFileAppears:file attempts:attempts - 1];
    });
}

// 界面已显示后同步实验室手势（启动路径零手势，避免启动期崩溃嫌疑；try 保护，注册失败不影响使用）
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self syncLabSwipeGesture];
    [self installBackGesture];
    [self installFallbackBackGesture];
    [self maybeRunLaunchTutorial];
}

// 开屏教程：首次启动 → 新手引导；从 1.0 升上来 → 1.0→1.2 升级引导。两者都只自动弹一次
- (void)maybeRunLaunchTutorial {
    static BOOL done = NO;
    if (done) return;
    done = YES;
    [MTTutorial noteLaunchedVersion];
    NSString *tid = [MTTutorial autoTutorialID];
    if (!tid.length) return;
    __weak typeof(self) ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.75 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (ws.view.window) [MTTutorial start:tid host:ws];
    });
}

// 左缘波浪返回：挂到 window 上，模态页（设置/编辑器/终端…）也能用
- (void)installBackGesture {
    static BOOL registered = NO;
    if (!registered) {
        registered = YES;
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                        (__bridge const void *)self, MTBackHandoffCallback,
                                        (__bridge CFStringRef)kMTBackHandoffNotif, NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
    }
    // 内置波浪与手势已移除：只由 AndroidBack 插件负责手势与波浪，这里只接它的返回动作
    (void)self;
}

// 内置 AndroidBack 没挂上（overlay 为空）时，App 自己补一条左缘手势，保证返回永远有反应
- (void)installFallbackBackGesture {
    static BOOL added = NO;
    if (added) return;
    if (MTAndroidBackIsAttached()) return;    // 插件/内置波浪已接管，不重复挂
    UIView *host = self.view.window ?: self.view;
    if (!host) return;
    UIScreenEdgePanGestureRecognizer *g =
        [[UIScreenEdgePanGestureRecognizer alloc] initWithTarget:self action:@selector(fallbackEdgePan:)];
    g.edges = UIRectEdgeLeft;
    g.maximumNumberOfTouches = 1;
    [host addGestureRecognizer:g];
    added = YES;
}

- (void)fallbackEdgePan:(UIScreenEdgePanGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateEnded) return;
    CGPoint t = [g translationInView:g.view];
    if (t.x < 40) return;
    [self performSwipeBack];
}

- (BOOL)hasBackPanel {
    if (self.settingsVC) return YES;
    if (self.sidebarMask) return YES;
    if (_bookmarkMask) return YES;
    for (NSNumber *n in @[@9778, @9901, @9903, @9908, @9910]) {
        if ([self.view.window viewWithTag:n.integerValue]) return YES;
    }
    return NO;
}

- (BOOL)canSwipeBack {
    if (self.presentedViewController) return YES;
    if ([self hasBackPanel]) return YES;
    return [self.primaryPane canGoUp];
}

- (void)performSwipeBack {
    // 1) 模态栈最上层（设置 / 编辑器 / 终端 / 已安装应用 …）
    if (self.presentedViewController) {
        UIViewController *top = [self topVC];
        id<MTBackable> backable = (id<MTBackable>)top;
        if ([backable respondsToSelector:@selector(mtBack)] &&
            (![backable respondsToSelector:@selector(mtCanBack)] || [backable mtCanBack])) {
            [backable mtBack];
            return;
        }
        if (top.navigationController && top.navigationController.viewControllers.count > 1) {
            [top.navigationController popViewControllerAnimated:YES];
        } else {
            [top dismissViewControllerAnimated:YES completion:nil];
        }
        return;
    }
    // 2) 菜单遮罩 / 覆盖层 / 侧栏 / 面板
    for (NSNumber *n in @[@9778, @9901]) {
        UIView *mv = [self.view.window viewWithTag:n.integerValue];
        if (mv) { [mv removeFromSuperview]; return; }
    }
    if (self.settingsVC) { [self closeSettings]; return; }
    if (self.sidebarMask) { [self closeSidebar]; return; }
    if (_bookmarkMask) { [self hideBookmarkPanel]; return; }
    if ([self.view.window viewWithTag:9903]) { [self dismissAccountPanel:nil]; return; }
    if ([self.view.window viewWithTag:9910]) { [self dismissInfoPanel:nil]; return; }
    UIView *v9908 = [self.view.window viewWithTag:9908];
    if (v9908) { [v9908 removeFromSuperview]; return; }
    // 3) 文件目录返回上级
    [self.primaryPane goUp];
    [self updateTopBar];
}

// 按开关注册/移除左右两栏的滑动切换手势（设置页开关变化经 applySettings 通知同步）
- (void)syncLabSwipeGesture {
    BOOL on = [[NSUserDefaults standardUserDefaults] boolForKey:@"mt_lab_pane_swipe"];
    @try {
        for (MTFilePaneView *pane in @[_leftPane, _rightPane]) {
            NSMutableArray *toRemove = [NSMutableArray array];
            for (UIGestureRecognizer *gr in pane.gestureRecognizers) {
                if ([gr isKindOfClass:[UISwipeGestureRecognizer class]] &&
                    [gr.delegate isEqual:self]) [toRemove addObject:gr];
            }
            for (UIGestureRecognizer *gr in toRemove) [pane removeGestureRecognizer:gr];
            if (on) {
                UISwipeGestureRecognizer *up = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(labSwipeToggle:)];
                up.direction = UISwipeGestureRecognizerDirectionUp;
                up.delegate = self;
                [pane addGestureRecognizer:up];
                UISwipeGestureRecognizer *down = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(labSwipeToggle:)];
                down.direction = UISwipeGestureRecognizerDirectionDown;
                down.delegate = self;
                [pane addGestureRecognizer:down];
            }
        }
    } @catch (NSException *e) {
        NSLog(@"实验室手势同步异常(忽略): %@", e);
    }
}

// 副文件夹上下滑动一下 → 把副文件夹设为主文件夹（实验室，设置开关）
// 上滑或下滑都算；滑到主文件夹则提示不切换
- (void)labSwipeToggle:(UISwipeGestureRecognizer *)g {
    if (![[NSUserDefaults standardUserDefaults] boolForKey:@"mt_lab_pane_swipe"]) return;
    if (g.state != UIGestureRecognizerStateEnded) return;
    MTFilePaneView *pane = (MTFilePaneView *)g.view;
    if (pane == self.primaryPane) return;
    self.primaryPane = pane;
    self.leftPane.isPrimary = (pane == self.leftPane);
    self.rightPane.isPrimary = (pane == self.rightPane);
    [self updateTopBar];
    [self.view setNeedsLayout];
}

// 允许实验室滑动手势与表格滚动手势同时识别（swipe 在 scrollView 内默认会被 pan 抢占）
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}

// 液态玻璃：优先调用 LiquidAss 真 API（经透明锚点视图，内容视图保持可见），未安装时回退系统毛玻璃
- (void)applyGlass {
    @try {
        if ([MTTheme isGlass]) {
            self.view.backgroundColor = [MTTheme panel];
            if ([LGLiquidAssAdapter available]) {
                [self.glassBlur removeFromSuperview];
                self.glassBlur = nil;
                [self ensureGlassAnchors];
                return;
            }
            // 降级：系统毛玻璃
            if (!self.glassBlur) {
                self.glassBlur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialLight]];
                [self.view insertSubview:self.glassBlur atIndex:0];
            }
            self.glassBlur.frame = self.view.bounds;
        } else {
            [self removeAllGlass];
            [self.glassBlur removeFromSuperview];
            self.glassBlur = nil;
            self.view.backgroundColor = [MTTheme panel];
        }
    } @catch (NSException *e) {
        BootLog([NSString stringWithFormat:@"applyGlass 异常: %@ | %@", e.name, e.reason]);
    }
}

- (UIView *)makeGlassAnchor {
    UIView *v = [[UIView alloc] initWithFrame:CGRectZero];
    v.backgroundColor = [UIColor clearColor];
    v.userInteractionEnabled = NO;   // 透明锚点不拦截触摸
    [self.view addSubview:v];        // 后添加 → 位于内容视图之上，玻璃捕捉其下内容
    return v;
}

- (void)ensureGlassAnchors {
    if (!self.glassTopAnchor)   self.glassTopAnchor   = [self makeGlassAnchor];
    if (!self.glassToolAnchor)  self.glassToolAnchor  = [self makeGlassAnchor];
    if (!self.glassLeftAnchor)  self.glassLeftAnchor  = [self makeGlassAnchor];
    if (!self.glassRightAnchor) self.glassRightAnchor = [self makeGlassAnchor];
}

- (void)layoutGlassAnchors {
    self.glassTopAnchor.frame   = self.topBar.frame;
    self.glassToolAnchor.frame  = self.toolbar.frame;
    self.glassLeftAnchor.frame  = self.leftPane.frame;
    self.glassRightAnchor.frame = self.rightPane.frame;
}

- (void)ensureGlassInjected {
    UIEdgeInsets o = UIEdgeInsetsMake(0, 0, 0, 0);
    [LGLiquidAssAdapter injectGlassIntoMaterial:self.glassTopAnchor outset:o cornerRadius:20
                                         group:@"MTFileTop" filter:@"dylv.liquidglass.refraction"];
    [LGLiquidAssAdapter injectGlassIntoMaterial:self.glassToolAnchor outset:o cornerRadius:0
                                         group:@"MTFileTool" filter:@"dylv.liquidglass.refraction"];
    [LGLiquidAssAdapter injectGlassIntoMaterial:self.glassLeftAnchor outset:o cornerRadius:0
                                         group:@"MTFileLeft" filter:@"dylv.liquidglass.refraction"];
    [LGLiquidAssAdapter injectGlassIntoMaterial:self.glassRightAnchor outset:o cornerRadius:0
                                         group:@"MTFileRight" filter:@"dylv.liquidglass.refraction"];
}

- (void)removeAllGlass {
    [LGLiquidAssAdapter removeGlassFromMaterial:self.glassTopAnchor];
    [LGLiquidAssAdapter removeGlassFromMaterial:self.glassToolAnchor];
    [LGLiquidAssAdapter removeGlassFromMaterial:self.glassLeftAnchor];
    [LGLiquidAssAdapter removeGlassFromMaterial:self.glassRightAnchor];
}

// 合并顶栏：一条全宽顶栏（MT 双栏顶栏合并），显示主文件夹路径+统计+设置入口
- (void)buildTopBar {
    _topBar = [[UIView alloc] init];
    _topBar.backgroundColor = [MTTheme topBarColor];
    [self.view addSubview:_topBar];

    _topSettingsButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_topSettingsButton setImage:[MTFileVectorIcon iconNamed:@"hamburger" size:22 color:[MTTheme accent]] forState:UIControlStateNormal];
    _topSettingsButton.tintColor = [MTTheme accent];
    [_topSettingsButton addTarget:self action:@selector(openSidebar) forControlEvents:UIControlEventTouchUpInside];
    [MTMaterialRipple enableOnButton:_topSettingsButton style:1];
    [_topBar addSubview:_topSettingsButton];
    MTApplyToolbarIconScale(_topSettingsButton);

    _topMoreButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_topMoreButton setImage:[MTFileVectorIcon iconNamed:@"dots3" size:[self toolbarIconSize] + 2 color:[MTTheme accent]] forState:UIControlStateNormal];
    _topMoreButton.tintColor = [MTTheme accent];
    [MTMaterialRipple enableOnButton:_topMoreButton style:1];
    [self configureTopMoreButton];
    [_topBar addSubview:_topMoreButton];
    MTApplyToolbarIconScale(_topMoreButton);

    _topPathLabel = [[UILabel alloc] init];
    _topPathLabel.textColor = [MTTheme text];
    _topPathLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    _topPathLabel.lineBreakMode = NSLineBreakByTruncatingHead;
    _topPathLabel.userInteractionEnabled = YES;
    UITapGestureRecognizer *pathTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(editTopPath)];
    [_topPathLabel addGestureRecognizer:pathTap];
    [_topBar addSubview:_topPathLabel];

    _topInfoLabel = [[UILabel alloc] init];
    _topInfoLabel.textColor = [MTTheme textDim];
    _topInfoLabel.font = [UIFont systemFontOfSize:11];
    [_topBar addSubview:_topInfoLabel];
}

- (void)topUp { [self.primaryPane goUp]; [self updateTopBar]; }

- (void)editTopPath {
    NSString *cur = self.primaryPane.currentDirectory ?: @"/";
    [self promptText:@"输入路径" initial:cur placeholder:@"/var/mobile" onConfirm:^(NSString *text) {
        if ([[NSFileManager defaultManager] fileExistsAtPath:text]) {
            [self.primaryPane gotoPath:text];
            [self updateTopBar];
        } else {
            [self alert:@"路径不存在" message:text];
        }
    }];
}

// 顶栏内容跟随主文件夹刷新
- (void)openInbox {
    NSString *inbox = @"/var/mobile/Documents/MTFile/Inbox";
    [[NSFileManager defaultManager] createDirectoryAtPath:inbox withIntermediateDirectories:YES attributes:nil error:NULL];
    [self.primaryPane gotoPath:inbox];
    [self updateTopBar];
    [self toast:@"已导入收件箱（系统分享不提供原文件路径）"];
}

// 通用跳转（侧栏功能页"打开目录"等）
- (void)openFolderNote:(NSNotification *)n {
    NSString *p = n.userInfo[@"path"];
    if (!p.length) return;
    [[NSFileManager defaultManager] createDirectoryAtPath:p withIntermediateDirectories:YES attributes:nil error:NULL];
    [self.primaryPane gotoPath:p];
    [self updateTopBar];
    [self toast:[NSString stringWithFormat:@"已打开 %@", [p lastPathComponent]]];
}

- (void)setupBookmarkGesture {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UISwipeGestureRecognizer *sw = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(showBookmarkPanel)];
        sw.direction = UISwipeGestureRecognizerDirectionUp;
        [self.toolbar addGestureRecognizer:sw];
    });
}

- (void)updateTopBar {
    NSString *cd = self.primaryPane.currentDirectory ?: @"/";
    if ([cd hasPrefix:@"zipv://"]) {
        NSString *zip = [cd substringFromIndex:7];
        NSRange h = [zip rangeOfString:@"#"];
        NSString *inner = @"";
        if (h.location != NSNotFound) { inner = [zip substringFromIndex:h.location + 1]; zip = [zip substringToIndex:h.location]; }
        NSString *ov = self.primaryPane.displayPathOverride;
        if (ov.length) cd = inner.length ? [ov stringByAppendingFormat:@"/%@", inner] : ov;
        else cd = inner.length ? [NSString stringWithFormat:@"%@/%@", zip, inner] : zip;
    } else {
        self.primaryPane.displayPathOverride = nil;   // 离开压缩包，清掉嵌套显示名
    }
    self.topPathLabel.text = cd;
    NSDictionary *st = [self.primaryPane stats];
    if ([st[@"error"] length]) {
        self.topInfoLabel.text = [NSString stringWithFormat:@"无权限或读取失败：%@", st[@"error"]];
        return;
    }
    if (self.primaryPane.hasActiveSearch) {
        NSUInteger hit = [self.primaryPane visibleItemCount];
        self.topInfoLabel.text = [NSString stringWithFormat:@"搜索「%@」：%lu 项（含子目录）", self.primaryPane.activeSearchQuery ?: @"", (unsigned long)hit];
        return;
    }
    if (self.primaryPane.multiSelectMode) {
        NSUInteger n = [self.primaryPane selectedItems].count;
        self.topInfoLabel.text = [NSString stringWithFormat:@"文件夹: %@  文件: %@  已选: %lu", st[@"dirs"], st[@"files"], (unsigned long)n];
    } else {
        self.topInfoLabel.text = [NSString stringWithFormat:@"文件夹: %@  文件: %@", st[@"dirs"], st[@"files"]];
    }
}

- (void)openSettings {
    if (self.settingsVC) return;   // 防重复打开
    // 保险：清掉可能残留的设置页视图（历史 bug 根治：多进几次不再叠加）
    for (UIView *sub in [self.view.subviews copy]) {
        if (sub.tag == 9777) [sub removeFromSuperview];
    }
    MTSettingsController *vc = [[MTSettingsController alloc] init];
    __weak typeof(self) ws = self;
    vc.onClose = ^{ [ws closeSettings]; };
    vc.onGotoPath = ^(NSString *path) {
        [ws closeSettings];
        [ws.primaryPane gotoPath:path];
        [ws updateTopBar];
    };
    self.settingsVC = vc;
    [self addChildViewController:vc];
    vc.view.tag = 9777;
    CGRect f = self.view.bounds;
    f.origin.x = -f.size.width;              // 从左边滑入
    vc.view.frame = f;
    [self.view addSubview:vc.view];
    [vc didMoveToParentViewController:self];
    [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        vc.view.frame = self.view.bounds;
    } completion:nil];
}

- (void)closeSettings {
    MTSettingsController *vc = self.settingsVC;
    if (!vc) return;
    [vc willMoveToParentViewController:nil];
    [UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        CGRect f = vc.view.frame;
        f.origin.x = -f.size.width;
        vc.view.frame = f;
    } completion:^(BOOL finished) {
        [vc.view removeFromSuperview];   // 覆盖层直接移除，滑块必然消失
        [vc removeFromParentViewController];
    }];
    self.settingsVC = nil;
}


static UIColor *MTColorDimmed(UIColor *c, CGFloat alpha) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![c getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat w = 0; if ([c getWhite:&w alpha:&a]) { r = g = b = w; }
    }
    return [UIColor colorWithRed:r * (1 - alpha) green:g * (1 - alpha) blue:b * (1 - alpha) alpha:a];
}

#pragma mark - 教程锚点（MTTutorialHost）

// 教程按名字取控件位置：不写死坐标，DPI / 侧栏宽度 / 横竖屏变了也不会偏
- (CGRect)mtTutorialRectForAnchor:(NSString *)anchor {
    if (!anchor.length) return CGRectNull;
    UIWindow *win = self.view.window;
    if (!win) return CGRectNull;
    UIView *target = nil;
    if ([anchor isEqualToString:@"hamburger"]) target = _topSettingsButton;
    else if ([anchor isEqualToString:@"topbar"]) target = _topBar;
    else if ([anchor isEqualToString:@"more"]) target = _topMoreButton;
    else if ([anchor isEqualToString:@"path"]) target = _topPathLabel;
    else if ([anchor isEqualToString:@"pane"]) target = (UIView *)self.primaryPane;
    else if ([anchor isEqualToString:@"toolbar"]) target = _toolbar;
    else if ([anchor hasPrefix:@"side:"]) {
        NSString *name = [anchor substringFromIndex:5];
        UIView *drawer = self.sidebarMask.subviews.firstObject;
        target = [self mtTutorialFindButton:name inView:drawer];
    }
    if (!target || target.hidden || target.alpha < 0.05 || !target.window) return CGRectNull;
    CGRect r = [target convertRect:target.bounds toView:win];
    if (r.size.width < 4 || r.size.height < 4) return CGRectNull;
    return r;
}

- (UIButton *)mtTutorialFindButton:(NSString *)title inView:(UIView *)root {
    if (!root) return nil;
    if ([root isKindOfClass:[UIButton class]]) {
        UIButton *b = (UIButton *)root;
        NSString *t = b.configuration.title ?: [b titleForState:UIControlStateNormal];
        if ([t isEqualToString:title] || [b.accessibilityIdentifier isEqualToString:title]) return b;
    }
    for (UIView *v in root.subviews) {
        UIButton *r = [self mtTutorialFindButton:title inView:v];
        if (r) return r;
    }
    return nil;
}

- (void)mtTutorialPerform:(NSString *)action {
    if ([action isEqualToString:@"openSidebar"]) {
        if (!self.sidebarMask) [self openSidebar];
        return;
    }
    if ([action isEqualToString:@"closeSidebar"]) {
        if (self.sidebarMask) [self closeSidebar];
        return;
    }
    if ([action isEqualToString:@"goICloud"]) {
        if (self.sidebarMask) [self closeSidebar];
        NSString *p = MTICloudDocsDir();
        [self.primaryPane gotoPath:p];
        [self.leftPane reloadData];
        [self.rightPane reloadData];
        [self updateTopBar];
        return;
    }
    if ([action isEqualToString:@"openBackIndicator"]) {
        // 教程里让用户真操作一次：直接开「返回指示器」设置页
        if (self.sidebarMask) [self closeSidebar];
        [self presentModalFeature:[[MTBackIndicatorVC alloc] init]];
        return;
    }
    if ([action isEqualToString:@"closeTutorialModal"]) {
        if (self.presentedViewController) [self dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    if ([action isEqualToString:@"goRoot"]) {
        if (self.sidebarMask) [self closeSidebar];
        [self.primaryPane gotoPath:@"/var/mobile"];
        [self updateTopBar];
        return;
    }
}

#pragma mark - 侧边栏（顶栏三条杠入口，从左滑出）

- (void)openSidebar {
    if (self.sidebarMask) return;
    UIView *mask = [[UIView alloc] initWithFrame:self.view.bounds];
    mask.tag = 9779;
    mask.backgroundColor = [UIColor colorWithWhite:0 alpha:0.4];
    mask.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closeSidebar)];
    [mask addGestureRecognizer:tap];
    NSNumber *sw = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_sidebar_w"];
    CGFloat w = sw ? MAX(180, MIN(480, [sw floatValue])) : 300.0;
    UIView *drawer = [[UIView alloc] initWithFrame:CGRectMake(-w, 0, w, self.view.bounds.size.height)];
    drawer.backgroundColor = [MTTheme isGlass] ? [UIColor colorWithWhite:0.1 alpha:0.94] : [MTTheme bg];
    drawer.layer.shadowColor = [UIColor blackColor].CGColor;
    drawer.layer.shadowOpacity = 0.35;
    drawer.layer.shadowRadius = 10;
    drawer.layer.shadowOffset = CGSizeMake(4, 0);
    [self buildSidebarContent:drawer width:w];
    [mask addSubview:drawer];
    [self.view addSubview:mask];
    self.sidebarMask = mask;
    [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        drawer.frame = CGRectMake(0, 0, w, self.view.bounds.size.height);
    } completion:nil];
}

- (void)closeSidebar {
    UIView *mask = self.sidebarMask;
    if (!mask) return;
    self.sidebarMask = nil;
    UIView *drawer = [mask.subviews firstObject];
    CGFloat w = drawer.bounds.size.width;
    [UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        drawer.frame = CGRectMake(-w, 0, w, mask.bounds.size.height);
    } completion:^(BOOL f) {
        [mask removeFromSuperview];
    }];
}

- (CGFloat)sidebarRowHeight {
    NSNumber *rh = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_sidebar_row_h"];
    return rh ? MAX(36, MIN(72, [rh floatValue])) : 48.0;
}

- (UIButton *)sidebarRow:(UIView *)parent y:(CGFloat)y icon:(UIImage *)icon title:(NSString *)title tag:(NSInteger)tag {
    CGFloat rowH = [self sidebarRowHeight];
    NSNumber *fs = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_sidebar_font"];
    CGFloat fontS = fs ? MAX(11, MIN(22, [fs floatValue])) : 15.0;
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = CGRectMake(8, y, parent.bounds.size.width - 16, rowH);
    b.tag = tag;
    UIButtonConfiguration *cfg = [UIButtonConfiguration plainButtonConfiguration];
    cfg.title = title;
    cfg.image = icon;
    cfg.imagePlacement = NSDirectionalRectEdgeLeading;
    cfg.imagePadding = 12;
    cfg.baseForegroundColor = [MTTheme text];
    cfg.contentInsets = NSDirectionalEdgeInsetsMake(0, 14, 0, 8);
    cfg.titleTextAttributesTransformer = ^NSDictionary<NSString *,id> *(NSDictionary<NSString *,id> *incoming) {
        NSMutableDictionary *md = [incoming mutableCopy];
        md[NSFontAttributeName] = [UIFont systemFontOfSize:fontS];
        return md;
    };
    b.configuration = cfg;
    // 内容左对齐（UIButtonConfiguration 默认居中）
    b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    b.tintColor = [MTTheme accent];
    [b addTarget:self action:@selector(sidebarTap:) forControlEvents:UIControlEventTouchUpInside];
    [MTMaterialRipple enableOnButton:b style:0];   // 侧栏行圆角矩形波纹
    [parent addSubview:b];
    return b;
}

- (void)buildSidebarContent:(UIView *)drawer width:(CGFloat)w {
    // 侧栏内顶栏：颜色/高度跟随主顶栏（mt_topbar_h），显示“MT 管理器”+ 未登录副标题 + 安卓机器人
    UIEdgeInsets si = UIEdgeInsetsZero;
    if (@available(iOS 11.0, *)) si = self.view.safeAreaInsets;
    CGFloat safeTop = MAX(0, si.top);
    NSNumber *tb = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_topbar_h"];
    CGFloat sTopH0 = (tb ? [tb floatValue] : 56.0) * [MTTheme uiScale];
    CGFloat sbH = 20.0;
    if (@available(iOS 13.0, *)) {
        UIStatusBarManager *mgr = self.view.window.windowScene.statusBarManager;
        if (mgr) sbH = MAX(20.0, mgr.statusBarFrame.size.height);
    }
    safeTop = MAX(safeTop, sbH);   // 取较大值：之前 MIN 会把内容顶进刘海/状态栏下面，导致整条消失
    CGFloat sTopH = MAX(sTopH0, safeTop + 38.0 * [MTTheme uiScale]);
    UIView *sbarTop = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, sTopH)];
    // 侧栏外整片被 0.4 黑色遮罩压暗，顶栏若用原色会明显偏亮；这里按同样比例合成，
    // 视觉上与外层顶栏完全一致。
    sbarTop.backgroundColor = MTColorDimmed([MTTheme topBarColor], 0.4);
    [drawer addSubview:sbarTop];
    UIButton *logo = [UIButton buttonWithType:UIButtonTypeSystem];
    CGFloat sMid = safeTop + (sTopH - safeTop) / 2.0;
    logo.frame = CGRectMake(12, sMid - 14, 28, 28);
    [logo setImage:[MTFileVectorIcon iconNamed:@"android" size:26 color:[MTTheme accent]] forState:UIControlStateNormal];
    logo.tintColor = [MTTheme accent];
    logo.userInteractionEnabled = YES;
    [logo addTarget:self action:@selector(showSidebarAccountPanel) forControlEvents:UIControlEventTouchUpInside];
    [MTMaterialRipple enableOnButton:logo style:1];
    [sbarTop addSubview:logo];
    UILabel *app = [[UILabel alloc] initWithFrame:CGRectMake(48, sMid - 19, w - 60, 18)];   // 相对 sbarTop
    app.text = @"MT 管理器";
    app.font = [UIFont boldSystemFontOfSize:16];
    app.textColor = [MTTheme topBarTextColor];
    [sbarTop addSubview:app];
    // 副标题：不再显示“未登录”，改为运行环境
    UILabel *login = [[UILabel alloc] initWithFrame:CGRectMake(48, sMid + 3, w - 60, 15)];
    login.text = MTJailbreakKind() ?: @"iOS";
    login.font = [UIFont systemFontOfSize:12];
    login.textColor = [MTTheme topBarTextColor];
    login.alpha = 0.72;
    [sbarTop addSubview:login];
    // 顶栏底部细线
    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0, sTopH - 1, w, 1)];   // 相对 sbarTop
    line.backgroundColor = [MTTheme separator];
    [sbarTop addSubview:line];

    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, sTopH, w, drawer.bounds.size.height - sTopH)];
    scroll.autoresizingMask = UIViewAutoresizingFlexibleHeight;
    [drawer addSubview:scroll];
    CGFloat y = 10;

    // 本地板块
    [self sidebarSectionTitle:scroll y:y title:@"本地"];
    y += 30;
    // 我的 iPhone
    y = [self sidebarStorageRow:scroll y:y path:@"onmyphone:/" title:@"我的 iPhone" icon:[UIImage systemImageNamed:@"iphone"]];
    // iCloud 云盘（虚拟目录 cloud:/）
    y = [self sidebarStorageRow:scroll y:y path:@"cloud:/" title:@"iCloud 云盘" icon:[MTFileVectorIcon iconNamed:@"icloud" size:22 color:[MTTheme accent]]];
    // 内部储存
    y = [self sidebarStorageRow:scroll y:y path:@"/var/mobile" title:@"内部储存" icon:[MTFileVectorIcon iconNamed:@"storage" size:22 color:[MTTheme accent]]];
    y += 16;

    // 工具板块
    [self sidebarSectionTitle:scroll y:y title:@"工具"];
    y += 30;
    CGFloat rh = [self sidebarRowHeight];
    y += rh;
    [self sidebarRow:scroll y:y - rh icon:[MTFileVectorIcon iconNamed:@"settings" size:22 color:[MTTheme accent]] title:@"设置" tag:100];
    y = [self sidebarRow:scroll y:y icon:[UIImage systemImageNamed:@"terminal.fill"] title:@"终端模拟器" tag:101].frame.origin.y + rh;
    NSArray *tools = @[
        @[@"bag", @"扩展市场", @"9999"],
        @[@"puzzlepiece.extension", @"扩展", @"130"],
        @[@"globe", @"远程管理", @"103"],
        @[@"iphone", @"已安装应用", @"104"],
        @[@"doc.text", @"文本编辑器", @"105"],
        @[@"bolt", @"MCP服务", @"106"],
        @[@"clock", @"Activity记录", @"107"],
        @[@"ellipsis", @"更多工具", @"108"],
        @[@"link", @"插件联动", @"112"],
        @[@"arrow.uturn.backward", @"返回指示器", @"120"],
        @[@"arrow.down.circle", @"后台任务", @"121"],
    ];
    for (NSArray *t in tools) {
        // 终端 / 返回指示器用官方矢量图标（其余仍走 SF Symbol）
        UIImage *ic = nil;
        if ([t[0] isEqualToString:@"terminal.fill"]) {
            ic = [MTFileVectorIcon iconNamed:@"terminal" size:22 color:[MTTheme accent]];
        } else if ([t[0] isEqualToString:@"arrow.uturn.backward"]) {
            ic = [MTFileVectorIcon iconNamed:@"step_back" size:22 color:[MTTheme accent]];
        }
        [self sidebarRow:scroll y:y icon:(ic ?: [UIImage systemImageNamed:t[0]]) title:t[1] tag:[t[2] integerValue]];
        y += [self sidebarRowHeight];
    }

    // v2 扩展注入的分类：已安装就铺在侧栏（未安装时为空）
    NSArray *extGroups = [MTExtV2Store sidebarGroups];
    if (extGroups.count) {
        y += 14;
        [self sidebarSectionTitle:scroll y:y title:@"扩展"];
        y += 28;
        for (NSDictionary *g in extGroups) {
            UILabel *cat = [[UILabel alloc] initWithFrame:CGRectMake(18, y, w - 36, 18)];
            cat.text = g[@"title"];
            cat.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
            cat.textColor = [MTTheme textDim];
            [scroll addSubview:cat];
            y += 22;
            for (NSDictionary *it in g[@"items"]) {
                UIImage *ic = [MTExtV2Store iconForItem:it];
                if (!ic) ic = [UIImage systemImageNamed:@"puzzlepiece.extension"];
                UIButton *b = [self sidebarRow:scroll y:y icon:ic title:it[@"title"] tag:9998];
                b.accessibilityIdentifier = [NSString stringWithFormat:@"ext2:%@:%@", it[@"extID"], it[@"id"]];
                y += [self sidebarRowHeight];
            }
        }
    }

    // PreferenceLoader 模拟：把已装 tweak 的 Root.plist 分组映射成侧栏项
    NSArray *plGroups = [MTPreferenceLoader sidebarGroups];
    if (plGroups.count) {
        y += 14;
        [self sidebarSectionTitle:scroll y:y title:@"偏好设置"];
        y += 28;
        for (NSDictionary *g in plGroups) {
            UILabel *cat = [[UILabel alloc] initWithFrame:CGRectMake(18, y, w - 36, 18)];
            cat.text = g[@"title"];
            cat.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
            cat.textColor = [MTTheme textDim];
            [scroll addSubview:cat];
            y += 22;
            for (NSDictionary *it in g[@"items"]) {
                UIButton *b = [self sidebarRow:scroll y:y icon:[UIImage systemImageNamed:it[@"icon"] ?: @"slider.horizontal.3"] title:it[@"title"] tag:9997];
                b.accessibilityIdentifier = [NSString stringWithFormat:@"pl:%@:%@", it[@"bundle"], it[@"id"]];
                y += [self sidebarRowHeight];
            }
        }
    }
    scroll.contentSize = CGSizeMake(w, y + 30);
}

- (UILabel *)sidebarSectionTitle:(UIView *)parent y:(CGFloat)y title:(NSString *)t {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(16, y, parent.bounds.size.width - 32, 22)];
    l.text = t;
    l.font = [UIFont boldSystemFontOfSize:13];
    l.textColor = [MTTheme accent];
    [parent addSubview:l];
    return l;
}

- (void)dismissAccountPanel:(UITapGestureRecognizer *)g {
    UIView *v = g.view ?: [self.view.window viewWithTag:9903];
    [v removeFromSuperview];
}

// 关于面板那一行：版本 + iOS + 当前利用方式（多套漏洞时提示可点切换）
- (NSString *)aboutEnvLineText {
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    NSString *ver = [NSString stringWithFormat:@"版本 %@ (%@)",
                     info[@"CFBundleShortVersionString"] ?: @"1.0.0",
                     info[@"CFBundleVersion"] ?: @"-"];
    NSString *line = [NSString stringWithFormat:@"%@ · %@", ver, MTEnvSummaryLine()];
    if (MTEnvAvailableExploitsDeep().count > 1) line = [line stringByAppendingString:@" · 点此切换"];
    return line;
}

- (void)refreshAboutEnvLabel {
    self.aboutEnvLabel.text = [self aboutEnvLineText];
}

// 点「利用方式」：设备上有多套漏洞时列出可选项，选哪个就按哪个工作
- (void)aboutEnvTapped:(UITapGestureRecognizer *)g {
    NSArray<NSNumber *> *avail = MTEnvAvailableExploitsDeep();
    MTExploitMode cur = MTEnvActiveExploit();
    if (avail.count <= 1) {
        [self toast:[NSString stringWithFormat:@"只检测到一种利用方式：%@", MTEnvExploitName(cur)]];
        return;
    }
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"当前利用方式"
                                                                  message:@"点选后立即按这套漏洞的能力工作（个别后端需重启 App 生效）"
                                                           preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSNumber *n in avail) {
        MTExploitMode m = (MTExploitMode)n.integerValue;
        NSString *title = [NSString stringWithFormat:@"%@%@", MTEnvExploitName(m), (m == cur ? @"  ✓" : @"")];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            MTEnvSetActiveExploit(m);
            [self refreshAboutEnvLabel];
            [self toast:[NSString stringWithFormat:@"利用方式已切换为 %@", MTEnvExploitName(m)]];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    UIPopoverPresentationController *pop = sheet.popoverPresentationController;
    if (pop) {
        pop.sourceView = g.view;
        pop.sourceRect = g.view.bounds;
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)dismissInfoPanel:(id)sender {
    UIView *mask = [sender isKindOfClass:[UIGestureRecognizer class]] ? ((UIGestureRecognizer *)sender).view
                                                                        : [self.view.window viewWithTag:9910];
    [UIView animateWithDuration:0.18 animations:^{ mask.alpha = 0; } completion:^(BOOL f){ [mask removeFromSuperview]; }];
}

- (void)showInfoPanelTitle:(NSString *)title body:(NSString *)body showSileo:(BOOL)showSileo {
    NSMutableAttributedString *ab = [[NSMutableAttributedString alloc] initWithString:body ?: @""];
    [ab addAttributes:@{NSForegroundColorAttributeName: [MTTheme textDim],
                        NSFontAttributeName: [UIFont systemFontOfSize:13]}
                range:NSMakeRange(0, ab.length)];
    [self showInfoPanelTitle:title attributedBody:ab showSileo:showSileo];
}

- (void)showInfoPanelTitle:(NSString *)title attributedBody:(NSAttributedString *)body showSileo:(BOOL)showSileo {
    UIWindow *win = self.view.window;
    UIView *mask = [[UIView alloc] initWithFrame:win.bounds];
    mask.tag = 9910;
    mask.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissInfoPanel:)];
    [mask addGestureRecognizer:tap];

    CGFloat w = MIN(win.bounds.size.width - 32, 380);
    CGFloat h = MIN(win.bounds.size.height * 0.74, 540);
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake((win.bounds.size.width - w) / 2.0,
                                                           (win.bounds.size.height - h) / 2.0, w, h)];
    card.backgroundColor = [MTTheme panel];
    card.layer.cornerRadius = [MTTheme panelRadius];
    card.clipsToBounds = YES;
    [card addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:nil action:nil]];

    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(16, 0, w - 64, 50)];
    t.text = title;
    t.font = [UIFont boldSystemFontOfSize:16];
    t.textColor = [MTTheme text];
    t.adjustsFontSizeToFitWidth = YES;
    t.minimumScaleFactor = 0.7;
    [card addSubview:t];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.frame = CGRectMake(w - 48, 0, 48, 50);
    [close setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
    close.tintColor = [MTTheme textDim];
    [close addTarget:self action:@selector(dismissInfoPanel:) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:close];

    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0, 50, w, 0.5)];
    line.backgroundColor = [MTTheme listDividerColor];
    [card addSubview:line];

    BOOL isAbout = [title isEqualToString:@"MT 管理器"];
    CGFloat btnH = (showSileo || isAbout) ? 60 : 0;
    CGFloat headerExtra = 0;
    if ([title isEqualToString:@"MT 管理器"]) {
        headerExtra = 88;
        UIImage *icon = nil;
        for (NSString *n in @[@"AppIcon60x60@3x", @"AppIcon60x60@2x", @"AppIcon60x60"]) {
            icon = [UIImage imageNamed:n];
            if (icon) break;
        }
        UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(16, 62, 64, 64)];
        iv.image = icon;
        iv.contentMode = UIViewContentModeScaleAspectFit;
        iv.layer.cornerRadius = 14;
        iv.clipsToBounds = YES;
        [card addSubview:iv];

        NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
        UILabel *nm = [[UILabel alloc] initWithFrame:CGRectMake(92, 64, w - 108, 26)];
        nm.text = @"MT 管理器";
        nm.font = [UIFont boldSystemFontOfSize:18];
        nm.textColor = [MTTheme text];
        [card addSubview:nm];

        UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(92, 92, w - 108, 18)];
        sub.text = [self aboutEnvLineText];
        sub.font = [UIFont systemFontOfSize:12];
        sub.textColor = [MTTheme textDim];
        sub.adjustsFontSizeToFitWidth = YES;
        sub.minimumScaleFactor = 0.7;
        sub.userInteractionEnabled = YES;
        [sub addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(aboutEnvTapped:)]];
        [card addSubview:sub];
        self.aboutEnvLabel = sub;

        UIView *hdrLine = [[UIView alloc] initWithFrame:CGRectMake(0, 51 + 84, w, 0.5)];
        hdrLine.backgroundColor = [MTTheme listDividerColor];
        [card addSubview:hdrLine];

        // 反馈群二维码（QQ 群 1137296245）：整张卡片图，含群名与群号
        headerExtra = 84 + 196;
        UIImage *qr = [UIImage imageNamed:@"qr_feedback_group"];
        if (qr) {
            CGFloat qh = 170, qw = qh * (qr.size.width / MAX(qr.size.height, 1));
            UIImageView *qiv = [[UIImageView alloc] initWithFrame:CGRectMake((w - qw) / 2.0, 132, qw, qh)];
            qiv.image = qr;
            qiv.contentMode = UIViewContentModeScaleAspectFit;
            qiv.layer.cornerRadius = 10;
            qiv.clipsToBounds = YES;
            [card addSubview:qiv];
        } else {
            UILabel *ql = [[UILabel alloc] initWithFrame:CGRectMake(16, 136, w - 32, 20)];
            ql.text = @"反馈群：QQ 1137296245";
            ql.textColor = [MTTheme textDim];
            ql.font = [UIFont systemFontOfSize:12];
            [card addSubview:ql];
        }
        UIView *qrLine = [[UIView alloc] initWithFrame:CGRectMake(0, 51 + 84 + 192, w, 0.5)];
        qrLine.backgroundColor = [MTTheme listDividerColor];
        [card addSubview:qrLine];
    } else if ([title isEqualToString:@"捐赠"]) {
        // 微信收款二维码（长按可保存/识别），下面一行支付宝图标作说明
        headerExtra = 186;
        UIImage *wx = [UIImage imageNamed:@"qr_donate_wechat"];
        CGFloat qs = 132;
        if (wx) {
            UIImageView *qiv = [[UIImageView alloc] initWithFrame:CGRectMake((w - qs) / 2.0, 58, qs, qs)];
            qiv.image = wx;
            qiv.contentMode = UIViewContentModeScaleAspectFit;
            qiv.layer.cornerRadius = 8;
            qiv.clipsToBounds = YES;
            [card addSubview:qiv];
            UILabel *cap = [[UILabel alloc] initWithFrame:CGRectMake(0, 58 + qs + 4, w, 16)];
            cap.text = @"微信支付 · 长按可保存或识别";
            cap.font = [UIFont systemFontOfSize:11];
            cap.textColor = [MTTheme textDim];
            cap.textAlignment = NSTextAlignmentCenter;
            [card addSubview:cap];
        }
        UIView *hdrLine = [[UIView alloc] initWithFrame:CGRectMake(0, 51 + headerExtra - 6, w, 0.5)];
        hdrLine.backgroundColor = [MTTheme listDividerColor];
        [card addSubview:hdrLine];
    }
    UITextView *tv = [[UITextView alloc] initWithFrame:CGRectMake(8, 51 + headerExtra, w - 16, h - 51 - btnH - headerExtra)];
    tv.editable = NO;
    tv.selectable = YES;
    tv.backgroundColor = [UIColor clearColor];
    tv.textColor = [MTTheme textDim];
    tv.font = [UIFont systemFontOfSize:13];
    tv.attributedText = body;
    tv.textContainerInset = UIEdgeInsetsMake(8, 8, 8, 8);
    tv.dataDetectorTypes = UIDataDetectorTypeLink;   // 正文里的链接点一下直接进 Safari
    // 正文里的路径不交给 dataDetector：自己接管，点了在 App 内跳目录
    UITapGestureRecognizer *pathTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(infoPanelTextTapped:)];
    pathTap.cancelsTouchesInView = NO;
    pathTap.delegate = self;
    [tv addGestureRecognizer:pathTap];
    [card addSubview:tv];

    if (showSileo) {
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
        btn.frame = CGRectMake(12, h - 56, w - 24, 44);
        btn.backgroundColor = [MTTheme cell];
        btn.layer.cornerRadius = 8;
        btn.clipsToBounds = YES;
        [btn setTitle:@"跳转到 Sileo 安装更新" forState:UIControlStateNormal];
        [btn setTitleColor:[UIColor colorWithRed:0.30 green:0.60 blue:1.0 alpha:1.0] forState:UIControlStateNormal];
        btn.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        [btn addTarget:self action:@selector(openSileoUpdate) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:btn];
    }
    [mask addSubview:card];
    [win addSubview:mask];
    mask.alpha = 0;
    card.transform = CGAffineTransformMakeScale(0.96, 0.96);
    [UIView animateWithDuration:0.18 animations:^{
        mask.alpha = 1;
        card.transform = CGAffineTransformIdentity;
    }];
}

// 更新提示：稍后 / 忽略此版 / 跳转 Sileo 更新（TrollStore 版置灰）
- (void)showUpdatePanelTitle:(NSString *)title body:(NSString *)body remoteBuild:(NSInteger)remote {
    UIWindow *win = self.view.window;
    UIView *mask = [[UIView alloc] initWithFrame:win.bounds];
    mask.tag = 9910;   // 与信息面板同一个 dismissInfoPanel 收口
    mask.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissInfoPanel:)];
    tap.cancelsTouchesInView = NO;
    [mask addGestureRecognizer:tap];

    CGFloat w = MIN(win.bounds.size.width - 32, 380);
    CGFloat h = MIN(win.bounds.size.height * 0.74, 540);
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake((win.bounds.size.width - w) / 2.0,
                                                           (win.bounds.size.height - h) / 2.0, w, h)];
    card.backgroundColor = [MTTheme panel];
    card.layer.cornerRadius = [MTTheme panelRadius];
    card.clipsToBounds = YES;

    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(16, 0, w - 64, 50)];
    t.text = title;
    t.font = [UIFont boldSystemFontOfSize:16];
    t.textColor = [MTTheme text];
    t.adjustsFontSizeToFitWidth = YES;
    t.minimumScaleFactor = 0.7;
    [card addSubview:t];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.frame = CGRectMake(w - 48, 0, 48, 50);
    [close setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
    close.tintColor = [MTTheme textDim];
    [close addTarget:self action:@selector(dismissInfoPanel:) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:close];

    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0, 50, w, 0.5)];
    line.backgroundColor = [MTTheme listDividerColor];
    [card addSubview:line];

    UITextView *tv = [[UITextView alloc] initWithFrame:CGRectMake(8, 51, w - 16, h - 51 - 60)];
    tv.editable = NO;
    tv.selectable = YES;
    tv.backgroundColor = [UIColor clearColor];
    tv.textColor = [MTTheme textDim];
    tv.font = [UIFont systemFontOfSize:13];
    tv.text = body;
    tv.textContainerInset = UIEdgeInsetsMake(8, 8, 8, 8);
    tv.dataDetectorTypes = UIDataDetectorTypeLink;   // 正文里的链接点一下直接进 Safari
    [card addSubview:tv];

    BOOL ts = MTEnvIsTrollStore();
    NSArray *titles = @[@"稍后", @"忽略此版", ts ? @"跳转 Sileo 更新（TrollStore 版不可用）" : @"跳转 Sileo 更新"];
    CGFloat bw = (w - 24) / 3.0;
    for (NSInteger i = 0; i < titles.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(12 + i * bw, h - 56, bw, 44);
        b.backgroundColor = [MTTheme cell];
        b.layer.cornerRadius = 8;
        b.clipsToBounds = YES;
        [b setTitle:titles[i] forState:UIControlStateNormal];
        [b setTitleColor:[UIColor colorWithRed:0.30 green:0.60 blue:1.0 alpha:1.0] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        b.titleLabel.adjustsFontSizeToFitWidth = YES;
        b.titleLabel.minimumScaleFactor = 0.65;
        b.tag = i;
        b.accessibilityValue = [NSString stringWithFormat:@"%ld", (long)remote];
        b.enabled = !(ts && i == 2);        // TrollStore 版：Sileo 按钮置灰
        b.alpha = b.enabled ? 1 : 0.45;
        [b addTarget:self action:@selector(updatePanelAction:) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:b];
    }
    [mask addSubview:card];
    [win addSubview:mask];
    mask.alpha = 0;
    card.transform = CGAffineTransformMakeScale(0.96, 0.96);
    [UIView animateWithDuration:0.18 animations:^{
        mask.alpha = 1;
        card.transform = CGAffineTransformIdentity;
    }];
}

- (void)updatePanelAction:(UIButton *)b {
    NSInteger remote = [b.accessibilityValue integerValue];
    if (b.tag == 1) {   // 忽略此版：直到出现更新的版本号才再提示
        [[NSUserDefaults standardUserDefaults] setInteger:remote forKey:@"mt_ignored_build"];
        [[NSUserDefaults standardUserDefaults] synchronize];
        [self toast:[NSString stringWithFormat:@"已忽略 1.0.0-%ld", (long)remote]];
    } else if (b.tag == 2) {
        [self openSileoUpdate];
    }
    [self dismissInfoPanel:nil];
}

- (void)openSileoUpdate {
    NSURL *sileo = [NSURL URLWithString:@"sileo://package/com.lgyz.mtfile"];
    [[UIApplication sharedApplication] openURL:sileo options:@{} completionHandler:^(BOOL ok) {
        if (ok) return;
        NSURL *cydia = [NSURL URLWithString:@"cydia://package/com.lgyz.mtfile"];
        [[UIApplication sharedApplication] openURL:cydia options:@{} completionHandler:^(BOOL ok2) {
            if (!ok2) dispatch_async(dispatch_get_main_queue(), ^{
                [self toast:@"没有找到 Sileo / Cydia"];
            });
        }];
    }];
}

- (NSInteger)remoteBuildFromPackages:(NSString *)text {
    if (!text.length) return 0;
    NSInteger maxBuild = 0;
    NSString *curPkg = nil;
    for (NSString *raw in [text componentsSeparatedByString:@"\n"]) {
        NSString *line = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([line hasPrefix:@"Package:"]) {
            curPkg = [line substringFromIndex:8];
            curPkg = [curPkg stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        } else if ([line hasPrefix:@"Version:"] && [curPkg isEqualToString:@"com.lgyz.mtfile"]) {
            NSString *v = [[line substringFromIndex:8] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            NSRange dash = [v rangeOfString:@"-" options:NSBackwardsSearch];
            NSInteger b = (dash.location != NSNotFound) ? [[v substringFromIndex:dash.location + 1] integerValue] : 0;
            if (b > maxBuild) maxBuild = b;
        }
    }
    return maxBuild;
}

- (void)checkAppUpdate {
    [self toast:@"正在检查更新…"];
    [self fetchVersionJSONAtIndex:0 firstErr:nil silent:NO];
}

// 启动时静默检查一次（失败不弹窗；有新版才提示）
- (void)checkUpdateOnLaunch {
    [self fetchVersionJSONAtIndex:0 firstErr:nil silent:YES];
}

// 新版更新源：站点根目录的 version.json（体积小，Termux 可直接从 IPA 内提取）
- (NSArray<NSString *> *)versionJSONURLs {
    return @[@"https://lgyz6767.github.io/version.json",
             @"https://cdn.jsdelivr.net/gh/lgyz6767/lgyz6767.github.io@main/version.json",
             @"https://testingcf.jsdelivr.net/gh/lgyz6767/lgyz6767.github.io@main/version.json",
             @"https://fastly.jsdelivr.net/gh/lgyz6767/lgyz6767.github.io@main/version.json",
             @"https://raw.githubusercontent.com/lgyz6767/lgyz6767.github.io/main/version.json",
             @"https://raw.gitmirror.com/lgyz6767/lgyz6767.github.io/main/version.json",
             @"https://cdn.jsdelivr.net/gh/lgyz6767/lgyz6767.github.io@master/version.json"];
}

// 本地包内 version.json（离线、秒开，不依赖网络）
- (NSDictionary *)bundledVersionJSON {
    static NSDictionary *cached = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *p = [[NSBundle mainBundle] pathForResource:@"version" ofType:@"json"];
        NSData *d = p ? [NSData dataWithContentsOfFile:p] : nil;
        NSDictionary *j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL] : nil;
        cached = [j isKindOfClass:[NSDictionary class]] ? j : nil;
    });
    return cached;
}

static NSInteger MTMaxBuildInVersions(NSArray *versions) {
    NSInteger max = 0;
    for (NSDictionary *v in versions) {
        if (![v isKindOfClass:[NSDictionary class]]) continue;
        NSInteger b = [[v[@"build"] description] integerValue];
        if (b > max) max = b;
    }
    return max;
}

// 把 build 号翻成「1.2.3」这种可读版本名，找不到就用 build 号兜底
- (NSString *)versionNameForBuild:(NSInteger)build inVersions:(NSArray *)versions {
    for (NSDictionary *v in versions) {
        if (![v isKindOfClass:[NSDictionary class]]) continue;
        if ([[v[@"build"] description] integerValue] != build) continue;
        NSString *name = v[@"version"];
        if ([name isKindOfClass:[NSString class]] && name.length) return name;
    }
    return [NSString stringWithFormat:@"1.0.0-%ld", (long)build];
}

// 组装“落后多个版本”的更新说明：按 build 升序，每个版本一行
- (NSString *)updateBodyForVersions:(NSArray *)versions localBuild:(NSInteger)local remote:(NSInteger)remote {
    NSMutableArray *missed = [NSMutableArray array];
    for (NSDictionary *v in versions) {
        if (![v isKindOfClass:[NSDictionary class]]) continue;
        if ([[v[@"build"] description] integerValue] > local) [missed addObject:v];
    }
    // 新版本在上（版本号大的排前面）
    [missed sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSInteger ba = [[a[@"build"] description] integerValue];
        NSInteger bb = [[b[@"build"] description] integerValue];
        return ba > bb ? NSOrderedAscending : (ba < bb ? NSOrderedDescending : NSOrderedSame);
    }];
    if (!missed.count) {
        return [NSString stringWithFormat:@"最新版本：%ld", (long)remote];
    }
    NSMutableString *body = [NSMutableString string];
    if (local > 0) {
        [body appendFormat:@"当前版本：%ld\n最新版本：%ld\n\n", (long)local, (long)remote];
    } else {
        [body appendFormat:@"最新版本：%ld\n\n", (long)remote];
    }
    for (NSDictionary *v in missed) {
        NSInteger build = [[v[@"build"] description] integerValue];
        NSString *ver = [v[@"version"] isKindOfClass:[NSString class]] ? v[@"version"]
                                                                       : [NSString stringWithFormat:@"1.0.0-%ld", (long)build];
        NSString *notes = [v[@"notes"] isKindOfClass:[NSString class]] ? v[@"notes"] : @"";
        if (!notes.length) notes = @"（暂无说明）";
        [body appendFormat:@"%@：%@\n", ver, notes];
    }
    return body;
}

- (void)fetchVersionJSONAtIndex:(NSInteger)idx firstErr:(NSString *)firstErr silent:(BOOL)silent {
    NSArray *urls = [self versionJSONURLs];
    if (idx >= (NSInteger)urls.count) {
        // version.json 全部失败：非静默时才走旧 changelog 兜底
        if (!silent) [self fetchChangelogAtIndex:0 firstErr:firstErr ?: @"version.json 读取失败"];
        return;
    }
    NSString *u = urls[idx];
    NSURL *url = [NSURL URLWithString:[u stringByAppendingFormat:@"?t=%ld", (long)[[NSDate date] timeIntervalSince1970]]];
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSString *netErr = nil;
        NSData *data = MTNetFetchData(url, 20, &netErr);
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        NSArray *versions = [json[@"versions"] isKindOfClass:[NSArray class]] ? json[@"versions"] : nil;
        NSInteger remote = [[json[@"latest"] description] integerValue];
        if (!remote) remote = MTMaxBuildInVersions(versions);
        if (![json isKindOfClass:[NSDictionary class]] || remote <= 0) {
            NSString *msg = netErr.length ? netErr : [NSString stringWithFormat:@"%@ 内容无法解析", u];
            dispatch_async(dispatch_get_main_queue(), ^{
                [ws fetchVersionJSONAtIndex:idx + 1 firstErr:firstErr ?: msg silent:silent];
            });
            return;
        }
        NSInteger local = [ws localBuildNumber];
        NSInteger ignored = [[NSUserDefaults standardUserDefaults] integerForKey:@"mt_ignored_build"];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (remote > local && remote > ignored) {
                NSString *body = [ws updateBodyForVersions:versions localBuild:local remote:remote];
                [ws showUpdatePanelTitle:[NSString stringWithFormat:@"发现新版本 %@", [ws versionNameForBuild:remote inVersions:versions]]
                                    body:body remoteBuild:remote];
            } else if (!silent) {
                [ws toast:[NSString stringWithFormat:@"当前已是最新版本（%@）", [[NSBundle mainBundle] infoDictionary][@"CFBundleShortVersionString"] ?: @"1.2.3"]];
            }
        });
    });
}

- (NSArray<NSString *> *)changelogURLs {
    return @[@"https://lgyz6767.github.io/repo/changelog.json",
             @"https://cdn.jsdelivr.net/gh/lgyz6767/lgyz6767.github.io@main/repo/changelog.json",
             @"https://cdn.jsdelivr.net/gh/lgyz6767/lgyz6767.github.io@master/repo/changelog.json",
             @"https://lgyz6767.github.io/changelog.json"];
}

- (NSInteger)localBuildNumber {
    // CFBundleVersion 形如 1.0.0-140：integerValue 会停在第一个小数点（得到 1），必须取最后一段
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    NSString *v = [info[@"CFBundleVersion"] description] ?: @"";
    NSRange dash = [v rangeOfString:@"-" options:NSBackwardsSearch];
    NSInteger b = (dash.location != NSNotFound) ? [[v substringFromIndex:dash.location + 1] integerValue]
                                                : [v integerValue];
    if (b >= 100) return b;   // 旧方案 1.0.0-N（N 三位递增）
    // 新方案 1.1.0-1：换算成 AABBCCDD（major/minor/patch/序号）保证单调递增
    NSArray *parts = [(dash.location != NSNotFound ? [v substringToIndex:dash.location] : v) componentsSeparatedByString:@"."];
    NSInteger major = parts.count > 0 ? [parts[0] integerValue] : 1;
    NSInteger minor = parts.count > 1 ? [parts[1] integerValue] : 0;
    NSInteger patch = parts.count > 2 ? [parts[2] integerValue] : 0;
    // 与历史 version.json 对齐：1.2.0-40 → 102040、1.2.1 → 102100，即 patch 占百位
    NSInteger nb = major * 100000 + minor * 1000 + patch * 100 + b;
    if (nb > 0) return nb;
    // 兜底：读包内 version.json 的 latest（与打包版本一致），避免 Info.plist 异常时显示 0
    NSString *latestStr = [[self bundledVersionJSON][@"latest"] description];
    NSInteger latest = [latestStr integerValue];
    return latest > 0 ? latest : 0;
}

// 读仓库 changelog.json：取最新版本号与该版本更新内容；全部源失败再兜底解析 Packages
- (void)fetchChangelogAtIndex:(NSInteger)idx firstErr:(NSString *)firstErr {
    NSArray *urls = [self changelogURLs];
    if (idx >= (NSInteger)urls.count) {
        [self fetchPackagesAtIndex:0 firstErr:firstErr];
        return;
    }
    NSString *u = urls[idx];
    NSURL *url = [NSURL URLWithString:[u stringByAppendingFormat:@"?t=%ld", (long)[[NSDate date] timeIntervalSince1970]]];
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSString *netErr = nil;
        NSData *data = MTNetFetchData(url, 20, &netErr);
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSInteger remote = [json[@"latest"] integerValue];
        if (!json || remote <= 0) {
            NSString *msg = netErr.length ? netErr : [NSString stringWithFormat:@"%@ 返回空内容", u];
            dispatch_async(dispatch_get_main_queue(), ^{
                [ws fetchChangelogAtIndex:idx + 1 firstErr:firstErr ?: msg];
            });
            return;
        }
        NSString *notes = nil;
        for (NSDictionary *v in json[@"versions"]) {
            if ([v isKindOfClass:[NSDictionary class]] && [[v[@"build"] description] integerValue] == remote) {
                notes = v[@"notes"]; break;
            }
        }
        NSInteger local = [ws localBuildNumber];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (remote > local) {
                NSString *body = [NSString stringWithFormat:@"当前版本：1.0.0-%ld\n最新版本：1.0.0-%ld\n\n更新内容：\n%@",
                                  (long)local, (long)remote, notes.length ? notes : @"（暂无说明）"];
                [ws showInfoPanelTitle:[NSString stringWithFormat:@"发现新版本 1.0.0-%ld", (long)remote]
                                  body:body showSileo:YES];
            } else {
                [ws showInfoPanelTitle:@"已是最新版本" body:[NSString stringWithFormat:@"当前 1.0.0-%ld，源上最新 1.0.0-%ld。", (long)local, (long)remote] showSileo:NO];
            }
        });
    });
}

- (void)fetchPackagesAtIndex:(NSInteger)idx firstErr:(NSString *)firstErr {
    NSArray *urls = @[@"https://lgyz6767.github.io/repo/Packages",
                      @"https://cdn.jsdelivr.net/gh/lgyz6767/lgyz6767.github.io@main/repo/Packages",
                      @"https://cdn.jsdelivr.net/gh/lgyz6767/lgyz6767.github.io@master/repo/Packages",
                      @"https://lgyz6767.github.io/Packages"];
    if (idx >= (NSInteger)urls.count) {
        [self showInfoPanelTitle:@"检查更新失败"
                             body:[NSString stringWithFormat:@"当前版本：1.0.0-%ld\n\n无法读取更新源。\n错误：%@\n\n已尝试：GitHub Pages / jsDelivr（cdn、testingcf、fastly）/ raw.githubusercontent / gitmirror。\n\n可能原因：\n1. https://lgyz6767.github.io/version.json 还没上传（404）；\n2. 设备网络不可用（越狱版若被限制联网，可在 Sileo 里检查网络权限）；\n3. GitHub Pages 暂时不可达。\n\n可直接打开 https://lgyz6767.github.io/version.json 手动确认。", (long)[self localBuildNumber], firstErr ?: @"网络不可达"]
                        showSileo:NO];
        return;
    }
    NSString *u = urls[idx];
    NSURL *url = [NSURL URLWithString:[u stringByAppendingFormat:@"?t=%ld", (long)[[NSDate date] timeIntervalSince1970]]];
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSString *netErr = nil;
        NSData *data = MTNetFetchData(url, 20, &netErr);
        NSString *text = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        NSInteger remote = [ws remoteBuildFromPackages:text];
        NSInteger local = [ws localBuildNumber];
        if (!text.length || remote <= 0) {
            NSString *msg = netErr.length ? netErr : [NSString stringWithFormat:@"%@ 返回空内容", u];
            dispatch_async(dispatch_get_main_queue(), ^{
                [ws fetchPackagesAtIndex:idx + 1 firstErr:firstErr ?: msg];
            });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (remote > local) {
                [ws showInfoPanelTitle:[NSString stringWithFormat:@"发现新版本 1.0.0-%ld", (long)remote]
                                   body:[NSString stringWithFormat:@"当前版本：1.0.0-%ld\n最新版本：1.0.0-%ld\n\n更新内容可在「更新内容」中查看。\n直接点下方按钮跳到 Sileo 安装。", (long)local, (long)remote]
                              showSileo:YES];
            } else {
                [ws showInfoPanelTitle:@"已是最新版本" body:[NSString stringWithFormat:@"当前 1.0.0-%ld，源上最新 1.0.0-%ld。", (long)local, (long)remote] showSileo:NO];
            }
        });
    });
}


- (void)showCreditsPanel {
    NSString *body =
        @"本项目使用或参考了以下开源项目（GitHub）：\n\n"
        @"· hbang/NewTerm — 终端 VT100/ANSI 内核与按键序列\n"
        @"· libarchive/libarchive — 压缩包读取与写入引擎（zip/7z/tar/rar 等）\n"
        @"· ip7z/7zip — LZMA SDK，7z 解码与 xz 编码\n"
        @"· madler/zlib — deflate/CRC32（zip 打包与重打包）\n"
        @"· tukaani-project/xz — liblzma，xz 压缩\n"
        @"· BesiktasliSeba/MacStatusBarAndDock — 「我的 iPhone」File Provider 方案参考\n"
        @"· opa334/TrollStore — 越狱/TrollStore 签名与权限（entitlements）参考\n"
        @"· Filza / FilzaEscaped（TIGI Software）— Filza 脚本约定与文件管理器交互参考\n"
        @"· jailbreakdotparty/Filos — 开源文件管理器（Swift，iOS 15+），参考其 plist/文本编辑与权限查看\n"
        @"· owngoal-dev/Fila — 文件管理器，参考其 root daemon、压缩与「保存到」动作的设计\n"
        @"· lucide-icons/lucide — 界面音符等矢量图标\n"
        @"· google/material-design-icons — Material 图标（菜单动作图标）\n"
        @"· aperturerobotics? none — 无\n"
        @"\n感谢以上作者与社区。";
    body = [body stringByReplacingOccurrencesOfString:@"· aperturerobotics? none — 无\n" withString:@""];
    [self showInfoPanelTitle:@"Credits" body:body showSileo:NO];
}

- (void)showDonatePanel {
    NSString *body = @"MT 管理器一直免费、无广告、无内购。\n\n"
                      "捐赠用于：开发者账号续费、测试设备、以及偶尔的服务器开销。\n"
                      "金额随意，一杯奶茶也算支持。\n\n"
                      "GitHub：https://github.com/lgyz6767\n"
                      "项目主页：https://github.com/lgyz6767/MT-Manager-UNOFFICIAL-iOS-Editon\n\n"
                      "感谢每一位愿意反馈问题的人——那本身就是一种捐赠。";
    [self showInfoPanelTitle:@"捐赠" body:body showSileo:NO];
}

// 关于：仓库指向新仓库；崩溃日志路径可点，点一下在 App 内跳过去（文件名按新建/重命名同一套绿色）
- (void)showAboutPanel {
    NSString *logPath = MTCrashLogPath();
    NSString *head = @"iOS 文件管理器（安卓 MT 管理器风格还原）\n\n"
                      "反馈群：QQ 1137296245（扫码入群）\n"
                      "仓库：https://github.com/lgyz6767/MT-Manager-UNOFFICIAL-iOS-Editon\n\n"
                      "遇到闪退，把这份日志发到群里（点路径直接跳过去）：\n";
    UIColor *green = [UIColor colorWithRed:0.30 green:0.78 blue:0.42 alpha:1.0];
    NSAttributedString *body = [self infoPanelBodyWithPath:logPath head:head linkColor:green];
    [self showInfoPanelTitle:@"MT 管理器" attributedBody:body showSileo:NO];
}

- (void)accountRowTap:(UIButton *)b {
    [self dismissAccountPanel:nil];
    NSString *title = b.accessibilityLabel;
    if ([title isEqualToString:@"教程"]) {
        UIViewController *vc = self.presentedViewController ?: self;
        [MTTutorial presentChooserFrom:vc host:self];
        return;
    }
    if ([title isEqualToString:@"更新内容"]) {
        [self showChangelogPanel];
        return;
    }
    if ([title isEqualToString:@"捐赠"]) {
        [self showDonatePanel];
        return;
    }
    if ([title isEqualToString:@"Credits"]) {
        [self showCreditsPanel];
        return;
    }
    if ([title isEqualToString:@"关于"]) {
        [self showAboutPanel];
    } else if ([title isEqualToString:@"检测更新"]) {
        [self checkAppUpdate];
    } else {
        [self toast:[NSString stringWithFormat:@"%@（开发中）", title]];
    }
}

- (void)openGuideInSafari {
    NSURL *u = [NSURL URLWithString:@"https://mt.cc/guide/"];
    if (@available(iOS 10.0, *)) [[UIApplication sharedApplication] openURL:u options:@{} completionHandler:nil];
    else [[UIApplication sharedApplication] openURL:u];
}

#pragma mark - 信息面板里的路径跳转

// 面板正文里的路径不挂 NSLink（那样颜色会被 linkTextAttributes 统一改掉），
// 改用自定义属性标记区段，点击时用 layoutManager 反查点中的字符。
static NSString *const MTInfoPanelPathKey = @"MTInfoPanelPath";

- (NSAttributedString *)infoPanelBodyWithPath:(NSString *)path
                                         head:(NSString *)head
                                    linkColor:(UIColor *)linkColor {
    NSString *text = [head stringByAppendingString:path ?: @""];
    NSMutableAttributedString *ab = [[NSMutableAttributedString alloc] initWithString:text];
    [ab addAttributes:@{NSForegroundColorAttributeName: [MTTheme textDim],
                        NSFontAttributeName: [UIFont systemFontOfSize:13]}
                range:NSMakeRange(0, ab.length)];
    if (path.length) {
        [ab addAttributes:@{NSForegroundColorAttributeName: linkColor,
                            MTInfoPanelPathKey: path}
                    range:NSMakeRange(head.length, path.length)];
    }
    return ab;
}

- (void)infoPanelTextTapped:(UITapGestureRecognizer *)g {
    UITextView *tv = (UITextView *)g.view;
    NSAttributedString *text = tv.attributedText;
    if (!text.length) return;
    CGPoint p = [g locationInView:tv];
    p.x -= tv.textContainerInset.left;
    p.y -= tv.textContainerInset.top;
    NSLayoutManager *lm = tv.layoutManager;
    NSTextContainer *tc = tv.textContainer;
    NSRange glyphRange = [lm glyphRangeForTextContainer:tc];
    if (!glyphRange.length) return;
    NSUInteger glyph = [lm glyphIndexForPoint:p inTextContainer:tc];
    if (glyph >= NSMaxRange(glyphRange)) return;   // 点在文字外面
    NSUInteger idx = [lm characterIndexForGlyphAtIndex:glyph];
    if (idx >= text.length) return;
    NSString *path = [text attribute:MTInfoPanelPathKey atIndex:idx effectiveRange:NULL];
    if (![path isKindOfClass:[NSString class]] || !path.length) return;
    [self revealPathFromInfoPanel:path];
}

// 关掉面板，跳到文件所在目录；文件存在就给文件名上「新建/绿色」标记（和重命名后同一套着色）
- (void)revealPathFromInfoPanel:(NSString *)path {
    [self dismissInfoPanel:nil];
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDir = NO;
    BOOL exists = [fm fileExistsAtPath:path isDirectory:&isDir];
    NSString *dir = (exists && isDir) ? path : [path stringByDeletingLastPathComponent];
    MTFilePaneView *pane = self.primaryPane ?: self.leftPane;
    if (!dir.length) { [self toast:@"路径无效"]; return; }
    if (![pane.currentDirectory isEqualToString:dir]) {
        [pane pushHistory];
        pane.currentDirectory = dir;
        pane.enterAnimated = YES;
    }
    if (exists && !isDir) {
        [pane markNewFileAndReload:path];
    } else {
        [pane reloadData];
    }
    [self updateTopBar];
    if (!exists) [self toast:@"日志还没生成，先复现一次闪退"];
}

- (void)showChangelogPanel {
    // 包内 version.json 体积小、离线可用，先本地渲染；没有再走网络
    NSDictionary *local = [self bundledVersionJSON];
    NSArray *versions = [local[@"versions"] isKindOfClass:[NSArray class]] ? local[@"versions"] : nil;
    if (versions.count) {
        [self showInfoPanelTitle:@"更新内容" body:[self updateBodyForVersions:versions localBuild:0 remote:MTMaxBuildInVersions(versions)] showSileo:NO];
        return;
    }
    [self toast:@"正在读取更新内容…"];
    [self fetchChangelogNotesAtIndex:0 firstErr:nil];
}

- (void)fetchChangelogNotesAtIndex:(NSInteger)idx firstErr:(NSString *)firstErr {
    NSArray *urls = [self changelogURLs];
    if (idx >= (NSInteger)urls.count) { [self showFallbackChangelog]; return; }
    NSString *u = urls[idx];
    NSURL *url = [NSURL URLWithString:[u stringByAppendingFormat:@"?t=%ld", (long)[[NSDate date] timeIntervalSince1970]]];
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSString *netErr = nil;
        NSData *data = MTNetFetchData(url, 20, &netErr);
        (void)netErr;
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSArray *versions = [json[@"versions"] isKindOfClass:[NSArray class]] ? json[@"versions"] : nil;
        if (!versions.count) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [ws fetchChangelogNotesAtIndex:idx + 1 firstErr:firstErr];
            });
            return;
        }
        NSMutableArray *vers = [NSMutableArray arrayWithArray:versions];
        [vers sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            NSInteger ba = [[b[@"build"] description] integerValue];
            NSInteger aa = [[a[@"build"] description] integerValue];
            return ba > aa ? NSOrderedAscending : (ba < aa ? NSOrderedDescending : NSOrderedSame);
        }];
        NSMutableString *body = [NSMutableString string];
        for (NSDictionary *v in vers) {
            NSInteger build = [[v[@"build"] description] integerValue];
            NSString *ver = v[@"version"] ?: [NSString stringWithFormat:@"1.0.0-%ld", (long)build];
            NSString *date = v[@"date"];
            NSString *notes = v[@"notes"] ?: @"";
            [body appendFormat:@"%@%@\n%@\n\n", ver, date.length ? [NSString stringWithFormat:@"（%@）", date] : @"", notes];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [ws showInfoPanelTitle:@"更新内容" body:body showSileo:NO];
        });
    });
}

- (void)showFallbackChangelog {
    [self showInfoPanelTitle:@"更新内容" body:
     @"-118 安卓式「创建压缩文件」面板、屏幕中间压缩进度、下拉黑色弧形刷新动画、设置页分组排版\n"
     @"-119 IPA 优先判为安装包、单文件压缩也弹面板、压缩包内条目可直接预览\n"
     @"-120 内置 7-Zip（LZMA SDK 23.01）解码：7z 包可浏览/预览/解压\n"
     @"-121 接入 libarchive 3.7.4 默认引擎：zip/7z/rar/tar/gz/bz2/xz/cab/iso 浏览解压\n"
     @"-122 修压缩包列表空白：UTF-8→GB18030→Latin1 逐级解码\n"
     @"-123 压缩包读取按 Fila ArchiveReader 对齐，名字 pathname_utf8 优先\n"
     @"-124 修条目名带前导 / 或 ./ 导致虚拟目录首段空串被丢弃\n"
     @"-125 下拉刷新弧跟随下拉量实时下移；诊断弹窗给出 libarchive format/错误\n"
     @"-126 刷新头固定在列表顶部；目录失效自愈回根目录并缓存条目\n"
     @"-127 根目录直接用已读条目渲染；IPA 详情读取包内真实图标\n"
     @"-128 刷新中列表整体下移让位，黑弧只占上方空白\n"
     @"-129~133 压缩包子文件夹导航修复、解压/IPA 提取中间进度 HUD、条目入场动画、侧栏顶栏自定义、Material 弹窗开关、压缩面板格式/级别/分卷补全、条目修改时间" showSileo:NO];
}

- (void)showSidebarAccountPanel {
    UIWindow *win = self.view.window;
    UIView *mask = [[UIView alloc] initWithFrame:win.bounds];
    mask.tag = 9903;
    mask.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissAccountPanel:)];
    [mask addGestureRecognizer:tap];

    CGFloat W = win.bounds.size.width;
    CGFloat H = win.bounds.size.height;
    CGFloat w = W * 0.87;                       // 截图：左右各留约 6.5%
    CGFloat headerH = w * 0.31;
    CGFloat rowH = w * 0.148;
    CGFloat cardH = headerH + rowH * 6;
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake((W - w) / 2.0,
                                                           MAX(40, (H - cardH) / 2.0 - H * 0.02),
                                                           w, cardH)];
    card.backgroundColor = [MTTheme sheetCard];
    card.layer.cornerRadius = 8;
    card.clipsToBounds = YES;
    UIView *banner = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, headerH)];
    banner.clipsToBounds = YES;
    [card addSubview:banner];

    CAGradientLayer *bg = [CAGradientLayer layer];
    bg.frame = banner.bounds;
    bg.colors = @[(id)[UIColor colorWithRed:0.16 green:0.20 blue:0.25 alpha:1.0].CGColor,
                  (id)[UIColor colorWithRed:0.30 green:0.30 blue:0.29 alpha:1.0].CGColor,
                  (id)[UIColor colorWithRed:0.47 green:0.40 blue:0.28 alpha:1.0].CGColor,
                  (id)[UIColor colorWithRed:0.28 green:0.27 blue:0.25 alpha:1.0].CGColor];
    bg.startPoint = CGPointMake(0.05, 0.0);
    bg.endPoint = CGPointMake(0.95, 1.0);
    [banner.layer addSublayer:bg];

    // 右上暖色光斑（模拟壁纸上的灯光虚化）
    CAGradientLayer *glow = [CAGradientLayer layer];
    glow.type = kCAGradientLayerRadial;
    glow.frame = CGRectMake(w * 0.35, -headerH * 0.55, w * 0.9, w * 0.9);
    glow.colors = @[(id)[UIColor colorWithRed:0.92 green:0.75 blue:0.38 alpha:0.55].CGColor,
                    (id)[UIColor colorWithRed:0.92 green:0.75 blue:0.38 alpha:0.18].CGColor,
                    (id)[UIColor colorWithWhite:0 alpha:0.0].CGColor];
    glow.startPoint = CGPointMake(0.5, 0.5);
    glow.endPoint = CGPointMake(1.0, 1.0);
    [banner.layer addSublayer:glow];

    // 底部压暗，保证白色标题可读
    CAGradientLayer *scrim = [CAGradientLayer layer];
    scrim.frame = banner.bounds;
    scrim.colors = @[(id)[UIColor colorWithWhite:0 alpha:0.0].CGColor,
                     (id)[UIColor colorWithWhite:0 alpha:0.45].CGColor];
    scrim.startPoint = CGPointMake(0.5, 0.35);
    scrim.endPoint = CGPointMake(0.5, 1.0);
    [banner.layer addSublayer:scrim];

    UIImage *logo = nil;
    for (NSString *n in @[@"AppIcon60x60@3x", @"AppIcon60x60@2x", @"AppIcon60x60"]) {
        logo = [UIImage imageNamed:n];
        if (logo) break;
    }
    CGFloat iconS = w * 0.190;
    CGFloat iconX = w * 0.079;
    CGFloat iconY = headerH * 0.17;
    UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(iconX, iconY, iconS, iconS)];
    iv.image = logo;
    iv.contentMode = UIViewContentModeScaleAspectFit;
    iv.layer.cornerRadius = iconS * 0.225;
    iv.clipsToBounds = YES;
    iv.backgroundColor = [UIColor colorWithRed:0.24 green:0.24 blue:0.24 alpha:1.0];
    [banner addSubview:iv];

    CGFloat textX = w * 0.335;
    CGFloat titleFs = w * 0.085;
    CGFloat nameH = titleFs * 1.22;
    CGFloat verH  = w * 0.065;
    CGFloat textGap = headerH * 0.030;
    // 文字块（名称 + 版本）整体与左侧图标垂直居中对齐，不再固定从 headerH*0.30 起排
    CGFloat blockH = nameH + textGap + verH;
    CGFloat blockY = iconY + iconS / 2.0 - blockH / 2.0;
    blockY = MAX(blockY, headerH * 0.06);
    UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(textX, blockY, w - textX - 16, nameH)];
    name.text = @"MT 管理器";
    name.font = [UIFont systemFontOfSize:titleFs weight:UIFontWeightMedium];
    name.textColor = [UIColor colorWithWhite:0.96 alpha:1.0];  // 横幅是深色渐变图，两种主题都白字
    [banner addSubview:name];

    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    NSString *shortVer = info[@"CFBundleShortVersionString"] ?: @"1.0.0";
    NSString *buildVer = info[@"CFBundleVersion"] ?: @"-";
    UILabel *ver = [[UILabel alloc] initWithFrame:CGRectMake(textX, CGRectGetMaxY(name.frame) + textGap, w - textX - 16, verH)];
    ver.text = [NSString stringWithFormat:@"%@ (%@)", shortVer, buildVer];
    ver.font = [UIFont systemFontOfSize:w * 0.052];
    ver.textColor = [UIColor colorWithWhite:0.78 alpha:1.0];  // 同上
    [banner addSubview:ver];

    UILabel *root = [[UILabel alloc] initWithFrame:CGRectMake(w - w * 0.18 - 12, w * 0.022, w * 0.18, w * 0.045)];
    root.text = MTJailbreakKind();
    root.font = [UIFont systemFontOfSize:w * 0.031 weight:UIFontWeightMedium];
    root.textColor = [UIColor colorWithWhite:0.66 alpha:1.0];
    root.textAlignment = NSTextAlignmentRight;
    root.adjustsFontSizeToFitWidth = YES;
    root.minimumScaleFactor = 0.6;
    [banner addSubview:root];

    // ── 列表：图标 + 标题 + 右侧箭头，分隔线从文字处开始 ──
    NSArray *rows = @[@[@"sparkles", @"教程"],
                      @[@"hand.thumbsup.fill", @"捐赠"],
                      @[@"chart.line.uptrend.xyaxis", @"更新内容"],
                      @[@"paperplane.fill", @"检测更新"],
                      @[@"heart.fill", @"Credits"],
                      @[@"exclamationmark.circle.fill", @"关于"]];
    CGFloat rowY = headerH;
    CGFloat glyphS = w * 0.066;
    CGFloat glyphX = w * 0.079;
    CGFloat labelX = w * 0.155;
    CGFloat labelFs = w * 0.052;

    for (NSArray *r in rows) {
        UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, rowY, w, rowH)];
        row.backgroundColor = [UIColor clearColor];
        [card addSubview:row];

        UIImageView *ic = [[UIImageView alloc] initWithFrame:CGRectMake(glyphX, (rowH - glyphS) / 2.0, glyphS, glyphS)];
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:glyphS weight:UIImageSymbolWeightRegular];
        ic.image = [UIImage systemImageNamed:r[0] withConfiguration:cfg];
        ic.tintColor = [MTTheme sheetIcon];
        ic.contentMode = UIViewContentModeScaleAspectFit;
        [row addSubview:ic];

        UILabel *lb = [[UILabel alloc] initWithFrame:CGRectMake(labelX, 0, w - labelX - w * 0.10, rowH)];
        lb.text = r[1];
        lb.font = [UIFont systemFontOfSize:labelFs];
        lb.textColor = [MTTheme sheetText];
        [row addSubview:lb];

        UIImageView *chev = [[UIImageView alloc] initWithFrame:CGRectMake(w - w * 0.044 - w * 0.025, (rowH - w * 0.032) / 2.0, w * 0.032, w * 0.032)];
        chev.image = [UIImage systemImageNamed:@"chevron.right" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:w * 0.030 weight:UIImageSymbolWeightMedium]];
        chev.tintColor = [MTTheme sheetChevron];
        chev.contentMode = UIViewContentModeScaleAspectFit;
        [row addSubview:chev];

        UIView *line = [[UIView alloc] initWithFrame:CGRectMake(labelX, rowH - 0.5, w - labelX, 0.5)];
        line.backgroundColor = [MTTheme sheetSeparator];
        [row addSubview:line];

        UIButton *hit = [UIButton buttonWithType:UIButtonTypeCustom];
        hit.frame = row.bounds;
        hit.accessibilityLabel = r[1];
        [hit addTarget:self action:@selector(accountRowTap:) forControlEvents:UIControlEventTouchUpInside];
        [MTMaterialRipple enableOnButton:hit style:2];   // 侧栏账号面板行：方形波纹
        [row addSubview:hit];

        rowY += rowH;
    }
    [mask addSubview:card];

    UITapGestureRecognizer *cardTap = [[UITapGestureRecognizer alloc] initWithTarget:nil action:nil];
    [card addGestureRecognizer:cardTap];
    [win addSubview:mask];
    mask.alpha = 0;
    card.transform = CGAffineTransformMakeScale(0.96, 0.96);
    [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        mask.alpha = 1;
        card.transform = CGAffineTransformIdentity;
    } completion:nil];
}

- (NSString *)mtRealPathForVirtual:(NSString *)path {
    if ([path isEqualToString:@"cloud:/"]) return MTICloudDocsDir();
    if ([path isEqualToString:@"onmyphone:/"]) return MTOnMyPhoneDir();
    return path;
}

- (void)sidebarStorageTapped:(UIButton *)b {
    NSString *path = [self mtRealPathForVirtual:b.accessibilityIdentifier];
    if (!path.length) return;
    [self closeSidebar];
    [self.primaryPane gotoPath:path];
    [self.leftPane reloadData];
    [self.rightPane reloadData];
    [self updateTopBar];
}

- (CGFloat)sidebarStorageRow:(UIView *)parent y:(CGFloat)y path:(NSString *)path title:(NSString *)title icon:(UIImage *)icon {
    UIButton *b = [self sidebarRow:parent y:y icon:icon title:title tag:9999];
    [b removeTarget:self action:@selector(sidebarTap:) forControlEvents:UIControlEventTouchUpInside];
    [b addTarget:self action:@selector(sidebarStorageTapped:) forControlEvents:UIControlEventTouchUpInside];
    b.accessibilityIdentifier = path;   // 记录真实/虚拟路径
    b.tintColor = [MTTheme textDim];
    // iCloud / 我的 iPhone 不显示容量（它们不是独立卷，数字来自共享卷，容易误导）
    if ([path isEqualToString:@"cloud:/"] || [path isEqualToString:@"onmyphone:/"]) {
        return y + [self sidebarRowHeight] + 6;
    }
    // 容量条（iCloud 等虚拟目录没有文件系统用量，隐藏）
    NSString *realPath = [self mtRealPathForVirtual:path];
    NSDictionary *a = realPath ? [[NSFileManager defaultManager] attributesOfFileSystemForPath:realPath error:NULL] : nil;
    uint64_t total = [a[NSFileSystemSize] unsignedLongLongValue];
    uint64_t free = [a[NSFileSystemFreeSize] unsignedLongLongValue];
    uint64_t used = total > free ? total - free : 0;
    if (!total) return y + [self sidebarRowHeight] + 6;   // 无容量信息
    CGFloat pct = total ? (CGFloat)used / (CGFloat)total : 0;
    CGFloat rh = [self sidebarRowHeight];
    UIView *track = [[UIView alloc] initWithFrame:CGRectMake(16, y + rh - 2, parent.bounds.size.width - 32, 5)];
    track.backgroundColor = [UIColor colorWithWhite:0.5 alpha:0.25];
    track.layer.cornerRadius = 2.5;
    track.clipsToBounds = YES;
    UIView *fill = [[UIView alloc] initWithFrame:CGRectMake(0, 0, track.bounds.size.width * pct, 5)];
    fill.backgroundColor = [UIColor colorWithRed:0.24 green:0.51 blue:0.96 alpha:1.0];   // 占用条固定蓝（不随用量变橙）
    [track addSubview:fill];
    [parent addSubview:track];
    UILabel *detail = [[UILabel alloc] initWithFrame:CGRectMake(16, y + rh + 8, parent.bounds.size.width - 32, 16)];
    detail.text = [NSString stringWithFormat:@"%@已用,%@可用  %.0f%%", [MTFileViewController formatBytes:used], [MTFileViewController formatBytes:free], pct * 100];
    detail.font = [UIFont systemFontOfSize:12];
    detail.textColor = [MTTheme textDim];
    [parent addSubview:detail];
    return y + 78;
}

+ (NSString *)formatBytes:(uint64_t)b {
    if (b >= 1024ULL * 1024 * 1024) return [NSString stringWithFormat:@"%.2fG", b / 1073741824.0];
    if (b >= 1024ULL * 1024) return [NSString stringWithFormat:@"%.2fM", b / 1048576.0];
    if (b >= 1024ULL) return [NSString stringWithFormat:@"%.1fK", b / 1024.0];
    return [NSString stringWithFormat:@"%lluB", b];
}

// v2 扩展 zip：安装确认
- (void)promptInstallExtension:(NSString *)zip {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"安装扩展"
                                                                message:[NSString stringWithFormat:@"%@\n\n安装到 MTFile/Extensions2，重启应用后生效。", zip.lastPathComponent]
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"安装" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSError *err = nil;
        if ([MTExtV2Store installZipAtPath:zip error:&err]) {
            [MTAlertCenter showWithTitle:@"扩展已安装" message:@"重新打开侧栏即可看到新分类（必要时重启应用）。"];
        } else {
            [MTAlertCenter showWithTitle:@"安装失败" message:err.localizedDescription ?: @"未知错误"];
        }
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

// 侧栏功能页统一入口：present 模态导航栈，并在根页左上角加“退出”
- (void)presentModalFeature:(UIViewController *)vc {
    [self presentModalFeature:vc opaqueBar:NO];
}

// 扩展页：导航栏改成不透明，内容天然从栏下开始（扩展自己按 view.bounds 排版也不会被压住）
- (void)presentModalFeature:(UIViewController *)vc opaqueBar:(BOOL)opaque {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    if (opaque) {
        nav.navigationBar.translucent = NO;
        nav.navigationBar.barTintColor = [MTTheme bg];
        nav.navigationBar.tintColor = [MTTheme accent];
    }
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    vc.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"退出" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(dismissModalFeature)];
    vc.navigationItem.leftBarButtonItem.tintColor = [MTTheme accent];
    [self presentViewController:nav animated:YES completion:nil];
}
- (void)dismissModalFeature {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)sidebarTap:(UIButton *)b {
    NSInteger tag = b.tag;
    [self closeSidebar];
    if (tag == 100) { [self openSettings]; return; }
    if (tag == 101) {
        MTTerminalController *t = [[MTTerminalController alloc] initWithDirectory:self.primaryPane.currentDirectory ?: @"/"];
        [self presentModalFeature:t];
        return;
    }
    if (tag == 130) {   // 扩展：内部细分 dylib 扩展 / Filza script
        [self presentModalFeature:[[MTExtensionsHubController alloc] init]];
        return;
    }
    if (tag == 102) {
        MTExtensionManagerController *m = [[MTExtensionManagerController alloc] init];
        [self presentModalFeature:m];
        return;
    }
    if (tag == 103) {   // 远程管理（前置说明）
        [self presentModalFeature:[[MTRemoteVC alloc] init]];
        return;
    }
    if (tag == 104) {   // 已安装应用
        [self presentModalFeature:[[MTInstalledAppsVC alloc] init]];
        return;
    }
    if (tag == 105) {   // 文本编辑器
        MTTextEditorVC *v = [[MTTextEditorVC alloc] initWithDirectory:self.primaryPane.currentDirectory ?: @"/"];
        [self presentModalFeature:v];
        return;
    }
    if (tag == 106) {   // MCP 服务：内置 MCP 服务端，AI 工具可直接读写文件
        [self presentModalFeature:[[MTMCPController alloc] init]];
        return;
    }
    if (tag == 107) {   // Activity 记录
        [self presentModalFeature:[[MTActivityVC alloc] init]];
        return;
    }
    if (tag == 121) {   // 后台任务
        [MTCompressCenter presentTasksFrom:self];
        return;
    }
    if (tag == 108) {   // 更多工具
        [self presentModalFeature:[[MTMoreToolsVC alloc] init]];
        return;
    }
    if (tag == 109) {
        [[UIApplication sharedApplication] openURL:[NSURL URLWithString:@"mtksu://"] options:@{} completionHandler:nil];
        return;
    }
    if (tag == 110) {
        [[UIApplication sharedApplication] openURL:[NSURL URLWithString:@"mtlsp://"] options:@{} completionHandler:nil];
        return;
    }
    if (tag == 111) {   // 扩展面板：扩展 hook 进侧栏的 UI
        [self presentModalFeature:[[MTExtensionPanelVC alloc] init]];
        return;
    }
    if (tag == 112) {   // 插件联动
        [self presentModalFeature:[[MTAIertLinkVC alloc] init]];
        return;
    }
    if (tag == 120) {   // 返回指示器（联动 AndroidBack）
        [self presentModalFeature:[[MTBackIndicatorVC alloc] init]];
        return;
    }
    if (tag == 9999) {   // 扩展市场（固定入口，不依赖是否装了扩展）
        [self presentModalFeature:[[MTExtensionMarketController alloc] init]];
        return;
    }
    if (tag == 9997) {  // PreferenceLoader 模拟的侧栏条目
        NSString *ident = b.accessibilityIdentifier ?: @"";
        NSArray *parts = [ident componentsSeparatedByString:@":"];
        if (parts.count < 3) return;
        UIViewController *vc = [MTPreferenceLoader pageForBundle:parts[1] section:parts[2]];
        if (!vc) { [self alert:@"未找到偏好设置" message:@"bundle 可能已被卸载，回到首页重新扫描。"]; return; }
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
        nav.navigationBar.translucent = NO;
        [self presentModalFeature:nav opaqueBar:YES];
        return;
    }
    if (tag == 9998) {  // v2 扩展注入的侧栏条目
        NSString *ident = b.accessibilityIdentifier ?: @"";
        NSArray *parts = [ident componentsSeparatedByString:@":"];
        if (parts.count < 3) return;
        NSString *ctxPath = self.primaryPane.currentDirectory ?: @"/";
        UIViewController *vc = [MTExtV2Store pageForExtension:parts[1] item:parts[2]
                                                       context:@{@"path": ctxPath, @"extensionDir": [[MTExtV2Store rootPath] stringByAppendingPathComponent:parts[1]]}];
        if (vc) {
            // 扩展页自己按 view.bounds 排版，这里让它从导航栏下沿开始，避免内容被顶栏盖住
            vc.edgesForExtendedLayout = UIRectEdgeNone;
            [self presentModalFeature:vc opaqueBar:YES];
            return;
        }
        [self alert:@"扩展未加载" message:@"dylib 加载失败。请确认扩展包完整（manifest 的 dylib 文件名与实际一致），并重新安装一次扩展。"];
        return;
    }
    [self toast:@"功能开发中"];
}

// ---------- 书签 / 最近 / 首页 ----------
- (void)addBookmarkForPath:(NSString *)path {
    NSMutableArray *bms = [[[NSUserDefaults standardUserDefaults] arrayForKey:@"mt_bookmarks"] ?: @[] mutableCopy];
    for (NSDictionary *b in bms) {
        if ([b[@"path"] isEqualToString:path]) { [self toast:@"该目录已在书签中"]; return; }
    }
    [bms addObject:@{@"name": path.lastPathComponent.length ? path.lastPathComponent : @"/", @"path": path}];
    [[NSUserDefaults standardUserDefaults] setObject:bms forKey:@"mt_bookmarks"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self toast:@"已添加书签"];
}
- (void)recordRecentPath:(NSString *)path {
    NSMutableArray *rec = [[[NSUserDefaults standardUserDefaults] arrayForKey:@"mt_recent"] ?: @[] mutableCopy];
    NSMutableArray *rec2 = [NSMutableArray array];
    for (NSString *p2 in rec) { if (![p2 isEqualToString:path]) [rec2 addObject:p2]; }
    [rec2 insertObject:path atIndex:0];
    while (rec2.count > 20) [rec2 removeLastObject];
    [[NSUserDefaults standardUserDefaults] setObject:rec2 forKey:@"mt_recent"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
- (void)showBookmarkPanel {
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    if (!_bookmarkMask) {
        _bookmarkMask = [[UIButton alloc] initWithFrame:CGRectMake(0, 0, w, h)];
        _bookmarkMask.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
        _bookmarkMask.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [_bookmarkMask addTarget:self action:@selector(hideBookmarkPanel) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:_bookmarkMask];
        CGFloat ph = 340;
        _bookmarkPanel = [[UIView alloc] initWithFrame:CGRectMake(0, h, w, ph)];
        _bookmarkPanel.backgroundColor = [UIColor colorWithWhite:0.13 alpha:1];
        _bookmarkPanel.layer.cornerRadius = 18;
        _bookmarkPanel.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
        [self.view addSubview:_bookmarkPanel];
        UILabel *tt = [[UILabel alloc] initWithFrame:CGRectMake(16, 12, 120, 24)];
        tt.text = @"书签";
        tt.textColor = [UIColor whiteColor];
        tt.font = [UIFont boldSystemFontOfSize:17];
        [_bookmarkPanel addSubview:tt];
        _bookmarkSeg = [[UISegmentedControl alloc] initWithItems:@[@"最近", @"书签"]];
        _bookmarkSeg.frame = CGRectMake(w - 176, 10, 160, 30);
        _bookmarkSeg.selectedSegmentIndex = 0;
        [_bookmarkSeg addTarget:self action:@selector(bookmarkSegChanged) forControlEvents:UIControlEventValueChanged];
        [_bookmarkPanel addSubview:_bookmarkSeg];
        _bookmarkTable = [[UITableView alloc] initWithFrame:CGRectMake(0, 48, w, ph - 48) style:UITableViewStylePlain];
        _bookmarkTable.dataSource = self;
        _bookmarkTable.delegate = self;
        _bookmarkTable.backgroundColor = [UIColor clearColor];
        _bookmarkTable.separatorColor = [UIColor colorWithWhite:0.25 alpha:1];
        [_bookmarkPanel addSubview:_bookmarkTable];
    }
    _bookmarkMask.hidden = NO;
    _bookmarkMask.alpha = 0;
    _bookmarkPanel.frame = CGRectMake(0, h, w, 340);
    [self bookmarkSegChanged];
    [UIView animateWithDuration:0.28 animations:^{
        _bookmarkMask.alpha = 1;
        _bookmarkPanel.frame = CGRectMake(0, h - 340, w, 340);
    }];
}
- (void)hideBookmarkPanel {
    CGFloat h = self.view.bounds.size.height;
    [UIView animateWithDuration:0.24 animations:^{
        _bookmarkMask.alpha = 0;
        _bookmarkPanel.frame = CGRectMake(0, h, self.view.bounds.size.width, 340);
    } completion:^(BOOL f){ _bookmarkMask.hidden = YES; }];
}
- (void)bookmarkSegChanged {
    _bmData = _bookmarkSeg.selectedSegmentIndex == 0
        ? [[NSUserDefaults standardUserDefaults] arrayForKey:@"mt_recent"] ?: @[]
        : [[NSUserDefaults standardUserDefaults] arrayForKey:@"mt_bookmarks"] ?: @[];
    [_bookmarkTable reloadData];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    if (t != _bookmarkTable) return 0;
    return _bmData.count;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    if (t != _bookmarkTable) return [[UITableViewCell alloc] init];
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"bm"];
    if (!c) c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"bm"];
    if (_bookmarkSeg.selectedSegmentIndex == 0) {
        c.textLabel.text = [[(NSString *)_bmData[ip.row] lastPathComponent] length] ? [(NSString *)_bmData[ip.row] lastPathComponent] : @"/";
        c.detailTextLabel.text = _bmData[ip.row];
    } else {
        NSDictionary *b = _bmData[ip.row];
        c.textLabel.text = b[@"name"];
        c.detailTextLabel.text = b[@"path"];
    }
    c.textLabel.textColor = [UIColor whiteColor];
    c.detailTextLabel.textColor = [UIColor colorWithWhite:0.5 alpha:1];
    c.backgroundColor = [UIColor clearColor];
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    if (t != _bookmarkTable) return;
    [t deselectRowAtIndexPath:ip animated:YES];
    NSString *path = _bookmarkSeg.selectedSegmentIndex == 0 ? _bmData[ip.row] : _bmData[ip.row][@"path"];
    if (path.length && [path hasPrefix:@"/"]) {
        [self hideBookmarkPanel];
        [self.primaryPane gotoPath:path];
        [self updateTopBar];
    }
}

- (void)toast:(NSString *)msg {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 220, 40)];
    l.center = CGPointMake(self.view.bounds.size.width / 2, self.view.bounds.size.height * 0.6);
    l.backgroundColor = [UIColor colorWithWhite:0 alpha:0.75];
    l.textColor = [UIColor whiteColor];
    l.textAlignment = NSTextAlignmentCenter;
    l.font = [UIFont systemFontOfSize:14];
    l.layer.cornerRadius = 8;
    l.clipsToBounds = YES;
    l.text = msg;
    [self.view addSubview:l];
    [UIView animateWithDuration:1.2 delay:0.3 options:UIViewAnimationOptionCurveEaseOut animations:^{
        l.alpha = 0;
    } completion:^(BOOL f) { [l removeFromSuperview]; }];
}

// 转屏 / iPad 分屏或 Stage Manager 改窗口大小：⋮ 菜单是按旧尺寸贴右定位的，
// 留着会跑到屏幕外、遮罩也只盖一半，直接收起（安卓上配置变化时同样会关掉弹出菜单）
- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    if ([self.view viewWithTag:9902]) [self closeAndroidMoreDrawer];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (@available(iOS 13.0, *)) {
        if (previousTraitCollection && previousTraitCollection.userInterfaceStyle != self.traitCollection.userInterfaceStyle) {
            [self applySettings];
        }
    }
}

- (void)applySettings {
    [self applyGlass];
    self.view.backgroundColor = [MTTheme panel];   // 空白区背景 = 顶栏色
    self.topBar.backgroundColor = [MTTheme topBarColor];   // 主顶栏跟随自定义主题 topBar（不再用 bg 覆盖）
    self.topMoreButton.tintColor = [MTTheme accent];
    self.topPathLabel.textColor = [MTTheme topBarTextColor];
    self.topInfoLabel.textColor = [MTTheme topBarTextColor];
    self.topSettingsButton.tintColor = [MTTheme topBarTextColor];
    [self.topMoreButton setImage:[MTFileVectorIcon iconNamed:@"dots3" size:[self toolbarIconSize] + 2 color:[MTTheme accent]] forState:UIControlStateNormal];
    MTApplyToolbarIconScale(self.topMoreButton);
    MTApplyToolbarIconScale(self.topSettingsButton);
    UIColor *listBG = self.primaryPane.tableView.backgroundColor;
    self.toolbar.backgroundColor = [MTTheme isGlass] ? [UIColor colorWithWhite:1 alpha:0.45] : (listBG ?: [MTTheme cell]);
    self.toolbar.opaque = YES;
    self.toolbar.subviews.firstObject.backgroundColor = self.toolbar.backgroundColor;
    NSNumber *lw = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_bottombar_line_w"];
    self.toolbarLine.hidden = !(lw && [lw floatValue] > 0);
    for (UIView *sub in self.toolbar.subviews) {
        if ([sub isKindOfClass:[UIButton class]]) {
            ((UIButton *)sub).tintColor = [MTTheme bottomBarTextColor];
            [((UIButton *)sub) setTitleColor:[MTTheme bottomBarTextColor] forState:UIControlStateNormal];
        }
    }
    self.divider.backgroundColor = [MTTheme accentDim];
    [self configureTopMoreButton];   // 菜单样式切换后三点行为要跟着变
    [self rebuildToolbar];   // 图标大小滑块变化后重建底栏
    [self applyToolbarText];
    [self.leftPane applyTheme];
    [self.rightPane applyTheme];
    [self syncLabSwipeGesture];   // 实验室手势开关变化 → 立即注册/移除
    [self.leftPane reloadData];   // 图标/字体等设置变化 → 重画列表（含只读锁标记）
    [self.rightPane reloadData];
    [self.view setNeedsLayout];
}

// 共享底部工具栏（MT 单条导航栏，作用于主文件夹）
- (UIButton *)toolButton:(NSString *)symbol title:(NSString *)title action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    CGFloat isz = [self toolbarIconSize];
    UIImage *vimg = nil;
    NSString *act = @{@"doc.on.doc": @"copy", @"arrow.right.doc.on.clipboard": @"move", @"trash": @"delete"}[symbol];
    if (act.length) {
        vimg = [[UIImage imageNamed:[@"mt_action_" stringByAppendingString:act]] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    } else if ([symbol isEqualToString:@"sync"]) {
        // 同步主文件夹：静态单色双箭头（Android VectorDrawable 原版路径，上下同色）
        CGFloat ss = [self syncIconSize];
        vimg = [MTFileVectorIcon iconNamed:@"sync" size:ss color:[MTTheme accent]];
    } else {
        vimg = [MTFileVectorIcon iconNamed:symbol size:isz color:[MTTheme accent]];
    }
    [b setImage:(vimg ?: [UIImage systemImageNamed:symbol]) forState:UIControlStateNormal];
    [b setTitle:title forState:UIControlStateNormal];
    b.accessibilityLabel = title;
    b.tintColor = [MTTheme bottomBarTextColor];
    b.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    [b setTitleColor:[MTTheme bottomBarTextColor] forState:UIControlStateNormal];
    b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
    b.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    // 波纹由 MTBandPress 负责（画在按钮外，可溢出键位），这里不再挂按钮内波纹
    MTApplyToolbarIconScale(b);
    return b;
}

// 底栏/顶栏图标大小（设置可调）
- (CGFloat)toolbarIconSize {
    NSNumber *v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_toolbar_icon_size"];
    CGFloat base = v ? [v floatValue] : 18.0;
    return MAX(10, MIN(56, base * [MTTheme uiScale]));
}

// 同步主文件夹双色图标大小（设置可调，默认 16）
- (CGFloat)syncIconSize {
    NSNumber *v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_sync_icon_size"];
    return v ? MAX(10, MIN(30, [v floatValue])) : 16.0;
}

- (void)buildToolbar {
    _toolbar = [[UIView alloc] init];
    _toolbar.backgroundColor = [MTTheme isGlass] ? [UIColor colorWithWhite:1 alpha:0.45] : (self.primaryPane.tableView.backgroundColor ? self.primaryPane.tableView.backgroundColor : [MTTheme cell]);
    _toolbar.opaque = YES;
    [self.view addSubview:_toolbar];
    _toolbarLine = [[UIView alloc] init];
    _toolbarLine.backgroundColor = [UIColor whiteColor];
    _toolbarLine.hidden = YES;
    _toolbarLine.userInteractionEnabled = NO;
    [self.view addSubview:_toolbarLine];   // 放主视图，rebuildToolbar 清空底栏子视图时不会误删
    _toolButtons = [NSMutableArray array];
    [self rebuildToolbar];
}

// 多选模式：底栏 5 功能切换为 全选/复制/移动/删除/更多
- (void)rebuildToolbar {
    for (UIView *v in [_toolbar.subviews copy]) [v removeFromSuperview];
    [_toolButtons removeAllObjects];
    BOOL multi = self.primaryPane.multiSelectMode;
    NSArray *specs = multi ? @[
        @[@"select_all", @"全选", NSStringFromSelector(@selector(multiSelectAll:))],
        @[@"doc.on.doc", @"复制", NSStringFromSelector(@selector(multiCopy:))],
        @[@"arrow.right.doc.on.clipboard", @"移动", NSStringFromSelector(@selector(multiMove:))],
        @[@"trash", @"删除", NSStringFromSelector(@selector(multiDelete:))],
        @[@"dots3", @"更多", NSStringFromSelector(@selector(sharedMore:))],
    ] : @[
        @[@"chevron_left", @"后退", NSStringFromSelector(@selector(sharedBack:))],
        @[@"chevron_right", @"前进", NSStringFromSelector(@selector(sharedForward:))],
        @[@"plus", @"添加", NSStringFromSelector(@selector(sharedNew:))],
        @[@"sync", @"同步主栏", NSStringFromSelector(@selector(sharedSync:))],
        @[@"arrow_up", @"上级", NSStringFromSelector(@selector(sharedUp:))],
    ];
    BOOL zipVirtual = [self.primaryPane.currentDirectory hasPrefix:@"zipv://"];
    for (NSArray *sp in specs) {
        NSString *title = sp[1];
        if (zipVirtual && multi) {
            if ([title isEqualToString:@"复制"]) title = @"解压到";
        }
        UIButton *b = [self toolButton:sp[0] title:title action:NSSelectorFromString(sp[2])];
        [MTBandPress attachToButton:b];   // 底栏：从键位中心展开的大圆，超出底栏部分被裁掉
        if (zipVirtual && multi && ([sp[1] isEqualToString:@"移动"] || [sp[1] isEqualToString:@"删除"] || [sp[1] isEqualToString:@"全选"])) {
            b.enabled = NO;          // 压缩包内不可移动/删除/全选（变灰）
            b.alpha = 0.35;
        }
        [_toolbar addSubview:b];
        [_toolButtons addObject:b];
    }
    [self applyToolbarText];   // 按设置隐藏/显示文字
    [self layoutToolbar];      // 立即布局，否则新按钮 frame=0 不可见
    // 切换动画：旋转 + 渐变（从 90° 转正并淡入，逐个错开 0.04s）
    [_toolButtons enumerateObjectsUsingBlock:^(UIButton *b, NSUInteger i, BOOL *stop) {
        b.alpha = 0;
        b.transform = CGAffineTransformMakeRotation((CGFloat)(M_PI_2));
        [UIView animateWithDuration:0.20 delay:i * 0.04 options:UIViewAnimationOptionCurveEaseOut animations:^{
            b.alpha = 1;
            b.transform = CGAffineTransformIdentity;
        } completion:nil];
    }];
}

- (void)multiSelectAll:(id)sender  { [self.primaryPane selectAll]; [self updateTopBar]; }
- (void)multiCopy:(id)sender {
    if ([self.primaryPane.currentDirectory hasPrefix:@"zipv://"]) {
        NSArray *sel = [self.primaryPane selectedItems];
        if (sel.count) [self pane:self.primaryPane extractVirtualItems:sel toOtherPane:YES];
        [self.primaryPane exitMultiSelect];
        return;
    }
    [self transferItems:[self.primaryPane selectedItems] fromPane:self.primaryPane moving:NO];
    [self.primaryPane exitMultiSelect];
}
- (void)multiMove:(id)sender {
    if ([self.primaryPane.currentDirectory hasPrefix:@"zipv://"]) {
        [self toast:@"压缩包内文件不可移动，请用「解压到」"];
        return;
    }
    [self transferItems:[self.primaryPane selectedItems] fromPane:self.primaryPane moving:YES];
    [self.primaryPane exitMultiSelect];
}

// 通用解压：后台线程 + 屏幕中间进度 HUD（条目进度回调）
- (void)extractArchive:(NSString *)zip toDest:(NSString *)dest title:(NSString *)title
             completion:(void(^)(BOOL ok, NSError *err))completion {
    NSArray *entries = MTArchiveListEntries(zip);
    NSUInteger total = entries.count;
    [[MTProgressHUD shared] showWithTitle:title];
    MTArchiveProgressEntryHook = ^(NSUInteger done, NSString *name) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[MTProgressHUD shared] updateDone:done total:total
                                       detail:[NSString stringWithFormat:@"%@ · %lu/%lu", name ?: @"", (unsigned long)done, (unsigned long)total]];
        });
    };
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *err = nil;
        BOOL ok = MTArchiveExtractAll(zip, dest, &err);
        dispatch_async(dispatch_get_main_queue(), ^{
            MTArchiveProgressEntryHook = nil;
            [[MTProgressHUD shared] hide];
            if (completion) completion(ok, err);
        });
    });
}

#pragma mark - 打开压缩包预览（IPA 的「查看」也走这里）

- (BOOL)openArchivePath:(NSString *)path inPane:(MTFilePaneView *)pane {
    // 换了一个压缩包就清掉上一个包的口令，避免拿旧密码去解新包（表现为「密码永远错误」）
    static NSString *sLastZip = nil;
    if (![path isEqualToString:sLastZip]) {
        if (MTArchivePassphrase().length) MTArchiveSetPassphrase(nil);
        sLastZip = [path copy];
    }
    if (MTArchiveIsEncrypted(path) && !MTArchivePassphrase().length) {
        __weak typeof(self) ws = self;
        MTPromptArchivePassword(path, self, ^(BOOL ok) {
            __strong typeof(ws) ss = ws;
            if (!ss) return;
            // 取消也照样进列表：zip 中央目录是明文，条目名可以正常浏览
            [ss openArchivePathUnguarded:path inPane:pane];
        });
        return YES;
    }
    return [self openArchivePathUnguarded:path inPane:pane];
}

- (BOOL)openArchivePathUnguarded:(NSString *)path inPane:(MTFilePaneView *)pane {
    // 压缩包套娃：打开的是“压缩包内的某个压缩包”时，先把它落到临时文件，再按普通压缩包打开，
    // 并记住原来的虚拟目录，退出时回到外层压缩包内，而不是临时目录。
    NSString *openPath = path;
    NSString *returnTo = pane.currentDirectory;
    if ([path hasPrefix:@"zipv://"]) {
        NSString *outer = [MTFilePaneView zipPathOfVirtual:path];
        NSString *inner = MTInnerOfVirtual(path);
        NSData *d = MTArchiveReadEntryAt(outer, inner) ?: MTZipReadEntryNamed(outer, inner);
        if (!d.length) {
            [MTAlertCenter showWithTitle:@"无法打开" message:@"读不出内层压缩包内容（可能已加密或格式不支持）。"];
            return NO;
        }
        NSString *tmpDir = @"/var/mobile/Documents/MTFile/.tmp/Nested";
        [[NSFileManager defaultManager] createDirectoryAtPath:tmpDir withIntermediateDirectories:YES attributes:nil error:NULL];
        NSString *tmpZip = [tmpDir stringByAppendingPathComponent:path.lastPathComponent.length ? path.lastPathComponent : @"inner.zip"];
        [d writeToFile:tmpZip atomically:YES];
        openPath = tmpZip;
        returnTo = path.stringByDeletingLastPathComponent;   // 外层压缩包内的所在目录
        pane.pendingDisplayPath = [NSString stringWithFormat:@"%@/%@", outer.lastPathComponent, path.lastPathComponent];
    }
    NSArray *ents = MTArchiveListEntries(openPath);
    if (ents.count) {
        pane.mtZipReturnPath = returnTo;
        pane.mtZipTempPath = nil;
        [pane cacheZipEntries:openPath entries:ents];
        pane.mtZipFellBack = NO;
        pane.displayPathOverride = pane.pendingDisplayPath;
        pane.pendingDisplayPath = nil;
        pane.currentDirectory = [NSString stringWithFormat:@"zipv://%@#", openPath];
        pane.enterAnimated = YES;
        [pane reloadData];
        [self updateTopBar];
        return YES;
    }
    // 兜底：虚拟目录渲染不出条目时，解压到临时目录占位，用普通文件目录浏览，
    // 不污染压缩包所在目录（临时目录系统可随时清理）。
    NSString *base = [path.lastPathComponent stringByDeletingPathExtension] ?: @"zip";
    NSString *dest = [@"/var/mobile/Documents/MTFile/.tmp/MTZipPreview" stringByAppendingPathComponent:base];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:dest error:NULL];
    NSError *exErr = nil;
    if (MTArchiveExtractAll(path, dest, &exErr)) {
        pane.currentDirectory = dest;
        pane.enterAnimated = YES;
        [pane reloadData];
        [self updateTopBar];
        [self toast:[NSString stringWithFormat:@"已解压到临时目录 %@", base]];
        return YES;
    }
    [MTAlertCenter showWithTitle:@"无法打开压缩包"
                          message:[NSString stringWithFormat:@"%@\n\n%@",
                                   exErr.localizedDescription ?: @"读不到目录结构：可能已加密、是分卷压缩，或文件已损坏。",
                                   MTArchiveDebugInfo(path)]];
    return NO;
}

#pragma mark - 压缩包内条目导出（只读包里的“复制”）

static NSString *MTInnerOfVirtual(NSString *vp) {
    NSRange h = [vp rangeOfString:@"#"];
    if (h.location == NSNotFound) return @"";
    return [[vp substringFromIndex:h.location + 1]
            stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
}

static NSString *MTUniquePath(NSString *path) {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:path]) return path;
    NSString *dir = path.stringByDeletingLastPathComponent;
    NSString *name = path.lastPathComponent;
    NSString *base = name.stringByDeletingPathExtension;
    NSString *ext = name.pathExtension;
    for (NSInteger i = 1; i < 500; i++) {
        NSString *n = ext.length ? [NSString stringWithFormat:@"%@ (%ld).%@", base, (long)i, ext]
                                 : [NSString stringWithFormat:@"%@ (%ld)", base, (long)i];
        NSString *p = [dir stringByAppendingPathComponent:n];
        if (![fm fileExistsAtPath:p]) return p;
    }
    return path;
}

- (void)pane:(MTFilePaneView *)pane editVirtualItem:(MTFileItem *)item {
    NSString *zip = [MTFilePaneView zipPathOfVirtual:item.path];
    NSString *inner = [MTFilePaneView zipInnerOfVirtual:item.path];
    NSData *d = zip.length ? MTArchiveReadEntryAt(zip, inner) : nil;
    if (!d.length) {
        [MTAlertCenter showWithTitle:@"无法编辑" message:@"这个条目读不出来（可能已加密或算法不支持）。"];
        return;
    }
    NSString *tmpDir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"MTZipEditOpen"];
    [[NSFileManager defaultManager] createDirectoryAtPath:tmpDir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *tmp = [tmpDir stringByAppendingPathComponent:item.name.length ? item.name : @"entry.txt"];
    [d writeToFile:tmp atomically:YES];
    MTTextViewerController *ed = [[MTTextViewerController alloc] initWithPath:tmp];
    ed.virtualZipPath = zip;
    ed.virtualInnerPath = inner;
    __weak typeof(self) ws = self;
    __weak typeof(pane) wp = pane;
    ed.onVirtualSave = ^{
        [wp reloadData];
        [ws updateTopBar];
        (void)ws;
    };
    [self presentEditor:ed];
}

- (void)pane:(MTFilePaneView *)pane extractVirtualItems:(NSArray<MTFileItem *> *)items toOtherPane:(BOOL)toOther {
    if (!items.count) return;
    NSString *cd = pane.currentDirectory;
    if (![cd hasPrefix:@"zipv://"]) return;
    NSString *rest = [cd substringFromIndex:7];
    NSRange h = [rest rangeOfString:@"#"];
    NSString *zip = h.location == NSNotFound ? rest : [rest substringToIndex:h.location];
    MTFilePaneView *other = (pane == self.leftPane) ? self.rightPane : self.leftPane;
    if (!toOther) other = pane;
    NSString *destDir = other.currentDirectory;
    if ([destDir hasPrefix:@"zipv://"]) {
        NSString *r2 = [destDir substringFromIndex:7];
        NSRange h2 = [r2 rangeOfString:@"#"];
        destDir = (h2.location == NSNotFound ? r2 : [r2 substringToIndex:h2.location]).stringByDeletingLastPathComponent;
    }
    if (!destDir.length) destDir = @"/var/mobile/Documents";

    NSString *names = [[items valueForKey:@"name"] componentsJoinedByString:@"、"];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"解压到副文件夹"
                                                                message:[NSString stringWithFormat:@"将 %@ 解压到：\n%@", names, destDir]
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"解压" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self doExtractVirtualItems:items fromZip:zip toDir:destDir];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)doExtractVirtualItems:(NSArray<MTFileItem *> *)items fromZip:(NSString *)zip toDir:(NSString *)destDir {
    [self doExtractVirtualItems:items fromZip:zip toDir:destDir preserveInnerPath:NO];
}

// 解压到指定目录；preserveInnerPath=YES 时按包内相对路径落盘（MT 安卓版「解压到当前目录」的目录结构）
- (void)doExtractVirtualItems:(NSArray<MTFileItem *> *)items fromZip:(NSString *)zip toDir:(NSString *)destDir preserveInnerPath:(BOOL)preserve {
    if (MTArchiveIsEncrypted(zip) && !MTArchivePassphrase().length) {
        __weak typeof(self) ws = self;
        MTPromptArchivePassword(zip, self, ^(BOOL ok) {
            __strong typeof(ws) ss = ws;
            if (!ss || !ok) return;   // 取消 = 放弃这次解压
            [ss doExtractVirtualItems:items fromZip:zip toDir:destDir preserveInnerPath:preserve];
        });
        return;
    }
    NSArray *all = MTArchiveListEntries(zip);
    NSArray *jobs = items;
    NSUInteger total = jobs.count;
    [[MTProgressHUD shared] showWithTitle:@"解压中"];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm createDirectoryAtPath:destDir withIntermediateDirectories:YES attributes:nil error:NULL];
        __block NSUInteger failed = 0;
        __block NSString *lastErr = nil;
        for (NSUInteger i = 0; i < jobs.count; i++) {
            MTFileItem *it = jobs[i];
            NSString *inner = MTInnerOfVirtual(it.path);
            while ([inner hasPrefix:@"/"]) inner = [inner substringFromIndex:1];
            if (!inner.length) inner = it.name;
            NSString *relName = preserve ? inner : it.name;
            if (!relName.length) relName = it.name;
            NSString *target = MTUniquePath([destDir stringByAppendingPathComponent:relName]);
            if (it.isDirectory) {
                [fm createDirectoryAtPath:target withIntermediateDirectories:YES attributes:nil error:NULL];
                NSString *prefix = [inner stringByAppendingString:@"/"];
                for (NSDictionary *e in all) {
                    NSString *en = e[@"name"];
                    if (![en isKindOfClass:[NSString class]] || ![en hasPrefix:prefix]) continue;
                    NSString *rel = [en substringFromIndex:prefix.length];
                    if (!rel.length) continue;
                    NSString *out = [target stringByAppendingPathComponent:rel];
                    if ([e[@"isDir"] boolValue] || [en hasSuffix:@"/"]) {
                        [fm createDirectoryAtPath:out withIntermediateDirectories:YES attributes:nil error:NULL];
                        continue;
                    }
                    NSData *d = MTArchiveReadEntryAt(zip, en);
                    if (!d) { failed++; lastErr = en; continue; }
                    [fm createDirectoryAtPath:out.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
                    if (![d writeToFile:out atomically:NO]) { failed++; lastErr = en; }
                }
            } else {
                NSData *d = MTArchiveReadEntryAt(zip, inner);
                if (!d) { failed++; lastErr = it.name; }
                else {
                    [fm createDirectoryAtPath:target.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
                    if (![d writeToFile:target atomically:NO]) { failed++; lastErr = it.name; }
                }
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                [[MTProgressHUD shared] updateDone:i + 1 total:total detail:it.name];
            });
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [[MTProgressHUD shared] hide];
            if (failed) {
                [MTAlertCenter showWithTitle:@"部分解压失败"
                                      message:[NSString stringWithFormat:@"%lu 个条目写入失败（最后一个：%@）\n目标目录：\n%@",
                                               (unsigned long)failed, lastErr ?: @"-", destDir]];
            } else {
                [MTAlertCenter showWithTitle:@"已解压"
                                      message:[NSString stringWithFormat:@"输出目录：\n%@", destDir]];
            }
            // 解压出的文件按 MT 的做法：带动画刷新一次，文件名变绿（离开目录/重启/改动后恢复）
            NSMutableArray *produced = [NSMutableArray array];
            for (MTFileItem *it in jobs) {
                NSString *p = [destDir stringByAppendingPathComponent:it.name];
                if ([[NSFileManager defaultManager] fileExistsAtPath:p]) [produced addObject:p];
            }
            MTFilePaneView *destPane = nil;
            if ([self.leftPane.currentDirectory isEqualToString:destDir]) destPane = self.leftPane;
            else if ([self.rightPane.currentDirectory isEqualToString:destDir]) destPane = self.rightPane;
            if (produced.count && destPane) {
                [destPane markNewFilesAndReload:produced];
            } else {
                [self.leftPane reloadData];
                [self.rightPane reloadData];
            }
        });
    });
}

- (void)pane:(MTFilePaneView *)pane extractVirtualItems:(NSArray<MTFileItem *> *)items
      fromZip:(NSString *)zip toDir:(NSString *)dir preserveInnerPath:(BOOL)preserve {
    if (!items.count || !zip.length || !dir.length) return;
    [self doExtractVirtualItems:items fromZip:zip toDir:dir preserveInnerPath:preserve];
}

// 解压整包到另一窗口当前目录
- (void)extractVirtualZipToOtherPane {
    NSString *cd = self.primaryPane.currentDirectory;
    NSString *zip = [cd substringFromIndex:7];
    NSRange h = [zip rangeOfString:@"#"];
    if (h.location != NSNotFound) zip = [zip substringToIndex:h.location];
    MTFilePaneView *other = (self.primaryPane == self.leftPane) ? self.rightPane : self.leftPane;
    NSString *destDir = other.currentDirectory;
    if ([destDir hasPrefix:@"zipv://"]) {
        NSString *z2 = [destDir substringFromIndex:7];
        NSRange h2 = [z2 rangeOfString:@"#"];
        if (h2.location != NSNotFound) z2 = [z2 substringToIndex:h2.location];
        destDir = z2.stringByDeletingLastPathComponent;
    }
    NSString *dest = [destDir stringByAppendingPathComponent:zip.lastPathComponent.stringByDeletingPathExtension];
    [self extractArchive:zip toDest:dest title:@"解压中" completion:^(BOOL ok, NSError *err) {
        if (ok) {
            [MTAlertCenter showWithTitle:@"已解压" message:[NSString stringWithFormat:@"输出目录：\n%@", dest]];
            [other reloadData];
        } else {
            [MTAlertCenter showWithTitle:@"解压失败" message:err.localizedDescription ?: @"未知错误"];
        }
    }];
}
- (void)multiDelete:(id)sender {
    [self confirmDelete:[self.primaryPane selectedItems]];
    [self.primaryPane exitMultiSelect];
}

- (void)applyToolbarText {
    BOOL show = NO;   // 底栏文字默认关闭
    NSNumber *saved = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_toolbar_text"];
    if (saved) show = [saved boolValue];
    for (UIButton *b in self.toolButtons) {
        if (show) {
            [b setTitle:b.accessibilityLabel ?: @"" forState:UIControlStateNormal];
        } else {
            [b setTitle:@"" forState:UIControlStateNormal];
        }
    }
}

- (void)layoutToolbar {
    CGFloat w = self.view.bounds.size.width;
    CGFloat bw = w / 5.0;
    NSArray *btns = _toolbar.subviews;
    for (NSUInteger i = 0; i < btns.count; i++) {
        ((UIButton *)btns[i]).frame = CGRectMake(i * bw, 0, bw, 44);
    }
}

- (void)sharedBack:(id)sender    { [self.primaryPane goBack]; [self updateTopBar]; }
- (void)sharedForward:(id)sender { [self.primaryPane goForward]; [self updateTopBar]; }
- (void)sharedSync:(id)sender {
    if ([self.primaryPane.currentDirectory hasPrefix:@"zipv://"]) { [self extractVirtualZipToZipFolder]; return; }
    [self paneDidRequestSync:self.primaryPane];
}

// 压缩包虚拟目录：把整包解压到 zip 所在目录（同名文件夹）
- (void)extractVirtualZipToZipFolder {
    NSString *cd = self.primaryPane.currentDirectory;
    NSString *zip = [cd substringFromIndex:7];
    NSRange h = [zip rangeOfString:@"#"];
    if (h.location != NSNotFound) zip = [zip substringToIndex:h.location];
    NSString *base = zip.lastPathComponent.stringByDeletingPathExtension;
    NSString *dest = [zip.stringByDeletingLastPathComponent stringByAppendingPathComponent:base];
    if ([[NSFileManager defaultManager] fileExistsAtPath:dest]) {
        dest = [MTFileStore uniqueDestinationPathForSource:zip inDirectory:zip.stringByDeletingLastPathComponent];
        dest = [[dest stringByDeletingPathExtension] stringByAppendingPathExtension:base.length ? @"" : @""];
        dest = [[zip.stringByDeletingLastPathComponent stringByAppendingPathComponent:base] stringByAppendingString:@"_1"];
    }
    [self extractArchive:zip toDest:dest title:@"解压中" completion:^(BOOL ok, NSError *err) {
        if (ok) {
            [MTAlertCenter showWithTitle:@"已解压" message:[NSString stringWithFormat:@"输出目录：\n%@", dest]];
            [self.primaryPane reloadData];
        } else {
            [MTAlertCenter showWithTitle:@"解压失败" message:err.localizedDescription ?: @"未知错误"];
        }
    }];
}
- (void)sharedUp:(id)sender      {
    if ([self.primaryPane hasActiveSearch]) {
        // 搜索中：返回上一级 = 退出搜索
        [self.primaryPane exitSearch];
        [self toast:@"已退出搜索"];
        return;
    }
    [self.primaryPane goUp]; [self updateTopBar];
}
- (void)sharedNew:(id)sender {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"新建" message:self.primaryPane.currentDirectory preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"新建文件夹" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self promptText:@"新建文件夹" initial:@"" placeholder:@"文件夹名称" onConfirm:^(NSString *text) {
            NSError *err = nil;
            if (![MTFileStore createDirectoryAtPath:[self.primaryPane.currentDirectory stringByAppendingPathComponent:text] error:&err]) {
                [self alert:@"新建失败" message:err.localizedDescription ?: @"可能已存在"];
            }
            [self.leftPane reloadData]; [self.rightPane reloadData];
        }];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"新建文件" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self promptText:@"新建文件" initial:@"" placeholder:@"文件名（可带扩展名）" onConfirm:^(NSString *text) {
            NSString *path = [self.primaryPane.currentDirectory stringByAppendingPathComponent:text];
            if ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
                [self alert:@"新建失败" message:@"文件已存在"];
                return;
            }
            BOOL ok = [[NSFileManager defaultManager] createFileAtPath:path contents:[NSData data] attributes:nil];
            if (!ok) [self alert:@"新建失败" message:@"无权限或路径无效"];
            [self.leftPane reloadData]; [self.rightPane reloadData];
        }];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"新建 plist" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self promptText:@"新建 plist" initial:@"" placeholder:@"plist 文件名" onConfirm:^(NSString *text) {
            if (!text.length) return;
            NSString *name = [text hasSuffix:@".plist"] ? text : [text stringByAppendingString:@".plist"];
            NSString *path = [self.primaryPane.currentDirectory stringByAppendingPathComponent:name];
            if ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
                [self alert:@"新建失败" message:@"文件已存在"];
                return;
            }
            NSError *err = nil;
            NSData *empty = [NSPropertyListSerialization dataWithPropertyList:[NSMutableDictionary dictionary]
                                                                      format:NSPropertyListXMLFormat_v1_0 options:0 error:&err];
            BOOL ok = [empty writeToFile:path atomically:YES];
            if (!ok && [MTRootFS available]) ok = [MTRootFS writeData:empty toPath:path error:&err];
            if (!ok) [self alert:@"新建失败" message:err.localizedDescription ?: @"无权限"];
            [self.leftPane reloadData]; [self.rightPane reloadData];
        }];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"新建符号链接" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self promptText:@"新建符号链接" initial:@"" placeholder:@"输入目标路径，如 /var/mobile/Documents" onConfirm:^(NSString *target) {
            if (!target.length) return;
            NSString *name = target.lastPathComponent;
            NSString *link = [self.primaryPane.currentDirectory stringByAppendingPathComponent:name];
            NSError *err = nil;
            if (![[NSFileManager defaultManager] createSymbolicLinkAtPath:link withDestinationPath:target error:&err]) {
                [self alert:@"新建失败" message:err.localizedDescription ?: @"可能已存在"];
            }
            [self.leftPane reloadData]; [self.rightPane reloadData];
        }];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"导入文件" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        // Filos 模式：UIDocumentPicker 从 Files/其他 app 取文件（绕开 palera1n 分享扩展环境 bug）
        // iOS14+ 现代 API（替代已在 iOS14 弃用的 initWithDocumentTypes:inMode:Import）；asCopy:YES 等价原 import
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeItem] asCopy:YES];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [[self topVC] presentViewController:ac animated:YES completion:nil];
}
- (void)sharedMore:(id)sender {
    if (self.primaryPane.multiSelectMode) [self.primaryPane showBatchMenu];
    else [self.primaryPane showPaneMenu];
}

// iOS 上下文菜单项（三点按钮）
- (NSArray<UIMenuElement *> *)buildMoreMenuItems {
    MTFilePaneView *p = self.primaryPane;
    NSMutableArray *items = [NSMutableArray array];
    if (p.multiSelectMode) {
        [items addObject:[UIAction actionWithTitle:@"全选" image:[UIImage systemImageNamed:@"checkmark.circle"] identifier:nil handler:^(UIAction *a) { [p selectAll]; }]];
        UIImage *icCopy = [[UIImage imageNamed:@"mt_action_copy"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        UIImage *icMove = [[UIImage imageNamed:@"mt_action_move"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        UIImage *icZip = [[UIImage imageNamed:@"mt_action_zip"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        UIImage *icDel = [[UIImage imageNamed:@"mt_action_delete"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        [items addObject:[UIAction actionWithTitle:@"复制到另一窗口" image:icCopy identifier:nil handler:^(UIAction *a) { [p.delegate pane:p requestCopyItems:[p selectedItems] toOtherPane:YES]; [p exitMultiSelect]; }]];
        [items addObject:[UIAction actionWithTitle:@"移动到另一窗口" image:icMove ?: [UIImage systemImageNamed:@"folder"] identifier:nil handler:^(UIAction *a) { [p.delegate pane:p requestMoveItems:[p selectedItems] toOtherPane:YES]; [p exitMultiSelect]; }]];
        [items addObject:[UIAction actionWithTitle:@"压缩为 zip" image:icZip ?: [UIImage systemImageNamed:@"archivebox"] identifier:nil handler:^(UIAction *a) { [p compressItems:[p selectedItems]]; [p exitMultiSelect]; }]];
        UIAction *delA = [UIAction actionWithTitle:@"删除" image:icDel ?: [UIImage systemImageNamed:@"trash"] identifier:nil handler:^(UIAction *a) { [p.delegate pane:p requestDeleteItems:[p selectedItems]]; [p exitMultiSelect]; }];
    delA.attributes = UIMenuElementAttributesDestructive;
    [items addObject:delA];
        [items addObject:[UIAction actionWithTitle:@"取消多选" image:[UIImage systemImageNamed:@"xmark.circle"] identifier:nil handler:^(UIAction *a) { [p exitMultiSelect]; }]];
        return items;
    }
    // MT 原版三点菜单：刷新/搜索/全选/过滤/排序方式/打开终端/隐藏文件/添加书签/设为首页/交换窗口/设置/退出
    [items addObject:[UIAction actionWithTitle:@"刷新" image:[UIImage systemImageNamed:@"arrow.clockwise"] identifier:nil handler:^(UIAction *a) { [p refresh]; }]];
    [items addObject:[UIAction actionWithTitle:@"搜索" image:[UIImage systemImageNamed:@"magnifyingglass"] identifier:nil handler:^(UIAction *a) { [p.delegate pane:p requestSearchInDirectory:p.currentDirectory]; }]];
    [items addObject:[UIAction actionWithTitle:@"全选" image:[UIImage systemImageNamed:@"checkmark.circle"] identifier:nil handler:^(UIAction *a) { [p selectAll]; }]];
    UIAction *f0 = [UIAction actionWithTitle:@"全部" image:nil identifier:nil handler:^(UIAction *a) { [p setFilterType:0]; }];
    UIAction *f1 = [UIAction actionWithTitle:@"仅文件夹" image:nil identifier:nil handler:^(UIAction *a) { [p setFilterType:1]; }];
    UIAction *f2 = [UIAction actionWithTitle:@"仅文件" image:nil identifier:nil handler:^(UIAction *a) { [p setFilterType:2]; }];
    NSInteger ft = p.filterType;
    f0.state = ft == 0 ? UIMenuElementStateOn : UIMenuElementStateOff;
    f1.state = ft == 1 ? UIMenuElementStateOn : UIMenuElementStateOff;
    f2.state = ft == 2 ? UIMenuElementStateOn : UIMenuElementStateOff;
    [items addObject:[UIMenu menuWithTitle:@"过滤" children:@[f0, f1, f2]]];
    UIAction *s0 = [UIAction actionWithTitle:@"按名称" image:nil identifier:nil handler:^(UIAction *a) { [p setSortMode:0]; }];
    UIAction *s1 = [UIAction actionWithTitle:@"按大小" image:nil identifier:nil handler:^(UIAction *a) { [p setSortMode:1]; }];
    UIAction *s2 = [UIAction actionWithTitle:@"按修改时间" image:nil identifier:nil handler:^(UIAction *a) { [p setSortMode:2]; }];
    UIAction *s3 = [UIAction actionWithTitle:@"按类型" image:nil identifier:nil handler:^(UIAction *a) { [p setSortMode:3]; }];
    NSInteger sm = p.sortMode;
    s0.state = sm == 0 ? UIMenuElementStateOn : UIMenuElementStateOff;
    s1.state = sm == 1 ? UIMenuElementStateOn : UIMenuElementStateOff;
    s2.state = sm == 2 ? UIMenuElementStateOn : UIMenuElementStateOff;
    s3.state = sm == 3 ? UIMenuElementStateOn : UIMenuElementStateOff;
    [items addObject:[UIMenu menuWithTitle:@"排序方式" children:@[s0, s1, s2, s3]]];
    [items addObject:[UIAction actionWithTitle:@"打开终端" image:[UIImage systemImageNamed:@"terminal"] identifier:nil handler:^(UIAction *a) {
        MTTerminalController *t = [[MTTerminalController alloc] initWithDirectory:p.currentDirectory ?: @"/"];
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:t];
        nav.modalPresentationStyle = UIModalPresentationFullScreen;
        [self presentViewController:nav animated:YES completion:nil];
    }]];
    [items addObject:[UIAction actionWithTitle:p.hiddenFilesVisible ? @"隐藏隐藏文件" : @"显示隐藏文件" image:[UIImage systemImageNamed:@"eye"] identifier:nil handler:^(UIAction *a) {
        [p toggleHiddenFiles];
    }]];
    [items addObject:[UIAction actionWithTitle:@"添加书签" image:[UIImage systemImageNamed:@"bookmark"] identifier:nil handler:^(UIAction *a) {
        [self addBookmarkForPath:p.currentDirectory];
    }]];
    [items addObject:[UIAction actionWithTitle:@"设为首页" image:[UIImage systemImageNamed:@"house"] identifier:nil handler:^(UIAction *a) {
        [[NSUserDefaults standardUserDefaults] setObject:p.currentDirectory forKey:@"mt_home_dir"];
        [[NSUserDefaults standardUserDefaults] synchronize];
        [self toast:[NSString stringWithFormat:@"首页已设为 %@", p.currentDirectory]];
    }]];
    [items addObject:[UIAction actionWithTitle:@"交换窗口" image:[UIImage systemImageNamed:@"arrow.left.arrow.right"] identifier:nil handler:^(UIAction *a) {
        [p.delegate paneDidRequestSwap:p];
    }]];
    [items addObject:[UIAction actionWithTitle:@"设置" image:[UIImage systemImageNamed:@"gearshape"] identifier:nil handler:^(UIAction *a) {
        [self openSettings];
    }]];
    UIAction *exitA = [UIAction actionWithTitle:@"退出" image:[UIImage systemImageNamed:@"xmark.circle"] identifier:nil handler:^(UIAction *a) {
        [MTAlertCenter confirmWithTitle:@"退出 mt 管理器" message:@"确定退出？"
                             confirmTitle:@"退出" cancelTitle:@"取消"
                                  handler:^(BOOL ok) {
            if (ok) exit(0);
        }];
    }];
    exitA.attributes = UIMenuElementAttributesDestructive;
    [items addObject:exitA];
    return items;
}

- (void)configureTopMoreButton {
    if (!_topMoreButton) return;
    [_topMoreButton removeTarget:self action:@selector(topMoreAndroidTapped) forControlEvents:UIControlEventTouchUpInside];
    _topMoreButton.menu = nil;
    _topMoreButton.showsMenuAsPrimaryAction = NO;
    NSNumber *ls = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_longpress_style"];
    __weak MTFileViewController *wself = self;
    // 默认用自绘安卓抽屉（系统 UIMenu 没有 Material 波纹）；只有显式设成 0 才回退系统菜单
    if (!ls || [ls integerValue] == 1) {
        [_topMoreButton addTarget:self action:@selector(topMoreAndroidTapped) forControlEvents:UIControlEventTouchUpInside];
    } else {
        _topMoreButton.menu = [UIMenu menuWithTitle:@"" children:@[
            [UIDeferredMenuElement elementWithProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
                completion([wself buildMoreMenuItems]);
            }]
        ]];
        _topMoreButton.showsMenuAsPrimaryAction = YES;
    }
}

- (void)topMoreAndroidTapped { [self showAndroidMoreDrawer]; }


- (void)promptJumpPath {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"跳转路径" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = self.primaryPane.currentDirectory;
        tf.placeholder = @"/var/mobile/...";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"前往" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self.primaryPane gotoPathString:ac.textFields.firstObject.text];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptFilterText {
    NSString *cur = [self.primaryPane filterText] ?: @"";
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"过滤"
        message:@"关键字；! 开头为排除；/ 开头为正则；!/ 开头为正则排除（例如 /\\.png$）"
        preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.text = cur; tf.placeholder = @"关键字 / !排除 / 正则"; }];
    [ac addAction:[UIAlertAction actionWithTitle:@"清除" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self.primaryPane setFilterText:nil];
        [self.primaryPane refresh];
        [self updateTopBar];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"应用" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self.primaryPane setFilterText:ac.textFields.firstObject.text];
        [self updateTopBar];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)androidMoreAction:(UIButton *)b {
    [self closeAndroidMoreDrawer];
    NSString *key = b.accessibilityIdentifier;
    if ([key isEqualToString:@"refresh"]) { [self.primaryPane refresh]; [self updateTopBar]; }
    else if ([key isEqualToString:@"search"]) { [self pane:self.primaryPane requestSearchInDirectory:self.primaryPane.currentDirectory]; }
    else if ([key isEqualToString:@"selectall"]) { [self.primaryPane selectAll]; [self updateTopBar]; }
    else if ([key isEqualToString:@"filter"]) { [self promptFilterText]; }
    else if ([key isEqualToString:@"jump"]) { [self promptJumpPath]; }
    else if ([key isEqualToString:@"sort"]) { [self pane:self.primaryPane requestSortInDirectory:self.primaryPane.currentDirectory]; }
    else if ([key isEqualToString:@"terminal"]) {
        MTTerminalController *t = [[MTTerminalController alloc] initWithDirectory:self.primaryPane.currentDirectory ?: @"/"];
        [self presentModalFeature:t];
    }
    else if ([key isEqualToString:@"hidden"]) {
        BOOL now = ![[NSUserDefaults standardUserDefaults] boolForKey:@"mt_show_hidden"];
        [[NSUserDefaults standardUserDefaults] setBool:now forKey:@"mt_show_hidden"];
        [[NSUserDefaults standardUserDefaults] synchronize];
        [self toast:(now ? @"显示隐藏文件" : @"隐藏隐藏文件")];
        [self.primaryPane reloadData];
    }
    else if ([key isEqualToString:@"bookmark"]) { [self addBookmarkForPath:self.primaryPane.currentDirectory ?: @"/"]; }
    else if ([key isEqualToString:@"home"]) {
        [[NSUserDefaults standardUserDefaults] setObject:self.primaryPane.currentDirectory ?: @"/" forKey:@"mt_home_dir"];
        [[NSUserDefaults standardUserDefaults] synchronize];
        [self toast:@"已设为首页"];
    }
    else if ([key isEqualToString:@"swap"]) {
        NSString *l = self.leftPane.currentDirectory ?: @"/";
        NSString *r = self.rightPane.currentDirectory ?: @"/";
        [self.leftPane gotoPath:r]; [self.rightPane gotoPath:l];
        [self updateTopBar];
    }
    else if ([key isEqualToString:@"settings"]) { [self openSettings]; }
    else if ([key isEqualToString:@"quit"]) { exit(0); }
}

- (void)closeAndroidMoreDrawer {
    UIView *mask = [self.view viewWithTag:9901];
    UIView *panel = [self.view viewWithTag:9902];
    [UIView animateWithDuration:0.16 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        mask.alpha = 0;
        panel.alpha = 0;
        panel.transform = CGAffineTransformMakeScale(0.97, 0.97);
    } completion:^(BOOL f){ [mask removeFromSuperview]; }];
}

- (void)showAndroidMoreDrawer {
    if ([self.view viewWithTag:9902]) return;
    CGFloat w = self.view.bounds.size.width, h = self.view.bounds.size.height;
    CGFloat panelW = 0;   // 稍后按内容自适应
    CGFloat topY = CGRectGetMaxY(self.topBar.frame);
    CGFloat botY = CGRectGetMinY(self.toolbar.frame) > 0 ? CGRectGetMinY(self.toolbar.frame) : h;
    UIView *mask = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, h)];
    mask.backgroundColor = [UIColor colorWithWhite:0 alpha:0.28];
    mask.tag = 9901;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closeAndroidMoreDrawer)];
    [mask addGestureRecognizer:tap];

    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake(w - panelW - 8, topY + 8, panelW, botY - topY - 16)];
    panel.tag = 9902;
    panel.backgroundColor = [MTTheme isGlass] ? [UIColor colorWithWhite:0.15 alpha:0.96] : [MTTheme cell];

    NSArray *rows = @[@[@"arrow.clockwise", @"刷新", @"refresh"],
                      @[@"magnifyingglass", @"搜索", @"search"],
                      @[@"checkmark.circle", @"全选", @"selectall"],
                      @[@"arrow.turn.down.right", @"跳转路径", @"jump"],
                      @[@"line.3.horizontal.decrease.circle", @"过滤", @"filter"],
                      @[@"arrow.up.arrow.down", @"排序方式", @"sort"],
                      @[@"terminal", @"打开终端", @"terminal"],
                      @[@"eye", @"隐藏文件(✕)" , @"hidden"],
                      @[@"bookmark", @"添加书签", @"bookmark"],
                      @[@"house", @"设为首页", @"home"],
                      @[@"arrow.left.arrow.right", @"交换窗口", @"swap"],
                      @[@"gearshape", @"设置", @"settings"],
                      @[@"rectangle.portrait.and.arrow.right", @"退出", @"quit"]];
    UIFont *lf = [UIFont systemFontOfSize:15];
    CGFloat maxText = 0;
    for (NSArray *r in rows) {
        CGFloat tw = [r[1] sizeWithAttributes:@{NSFontAttributeName: lf}].width;
        if (tw > maxText) maxText = tw;
    }
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    NSNumber *wm = [ud objectForKey:@"mt_menu_width_mode"];
    if (wm && [wm integerValue] == 1) {
        NSNumber *mv = [ud objectForKey:@"mt_menu_width"];
        panelW = mv ? [mv floatValue] : 280.0;
    } else {
        panelW = maxText + 58;   // 图标 22 + 间距 8 + 左右留白 28
    }
    panelW = MAX(170, MIN(panelW, w - 40));
    CGFloat availH = MAX(botY - topY - 16, 120);
    CGFloat contentH = rows.count * 48;
    CGFloat panelH = MIN(contentH, availH);
    UIScrollView *scroll = nil;
    if (contentH > availH) {
        scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, panelW, panelH)];
        scroll.contentSize = CGSizeMake(panelW, contentH);
        scroll.showsVerticalScrollIndicator = YES;
        [panel addSubview:scroll];
    }
    panel.frame = CGRectMake(w - panelW - 8, topY + 8, panelW, panelH);
    UIView *host = scroll ? (UIView *)scroll : panel;
    CGFloat rh = 48;
    for (NSInteger i = 0; i < rows.count; i++) {
        NSArray *r = rows[i];
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(0, i * rh, panelW, rh);
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        b.accessibilityIdentifier = r[2];
        b.tintColor = [MTTheme textDim];
        [b setImage:[UIImage systemImageNamed:r[0]] forState:UIControlStateNormal];
        [b setTitle:r[1] forState:UIControlStateNormal];
        [b setTitleColor:[MTTheme text] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:15];
        if ([r[2] isEqualToString:@"hidden"]) {
            UIImageView *arrow = [[UIImageView alloc] initWithFrame:CGRectMake(panelW - 26, i * rh + 15, 12, 18)];
            arrow.image = [UIImage systemImageNamed:@"chevron_right"];
            arrow.tintColor = [MTTheme textDim];
            [host addSubview:arrow];
        }
        [b addTarget:self action:@selector(androidMoreAction:) forControlEvents:UIControlEventTouchUpInside];
        b.clipsToBounds = YES;
        [MTMaterialRipple enableOnButton:b style:2];   // 安卓方形波纹
        b.alpha = 0;
        b.transform = CGAffineTransformMakeTranslation(10, 0);
        [host addSubview:b];
        [UIView animateWithDuration:0.22 delay:0.02 * i options:UIViewAnimationOptionCurveEaseOut animations:^{
            b.alpha = 1; b.transform = CGAffineTransformIdentity;
        } completion:nil];
        UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0, (i + 1) * rh - 0.5, panelW, 0.5)];
        line.backgroundColor = [MTTheme listDividerColor];
        line.alpha = 0.5;
        [host addSubview:line];
    }
    panel.transform = CGAffineTransformMakeScale(0.97, 0.97);
    panel.alpha = 0;
    mask.alpha = 0;
    [mask addSubview:panel];
    [self.view addSubview:mask];
    [UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        mask.alpha = 1;
        panel.alpha = 1;
        panel.transform = CGAffineTransformIdentity;
    } completion:nil];
}

- (CGFloat)dividerWidth {
    NSNumber *saved = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_divider_width"];
    if (!saved) return 6;
    CGFloat d = [saved floatValue];
    return d < 0.1 ? 0 : d * [MTTheme uiScale];   // 0 → 隐藏分割栏
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    static BOOL regOnce = NO;
    if (!regOnce) {
        regOnce = YES;
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(openInbox) name:@"MTFileOpenInbox" object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(openFolderNote:) name:@"MTFileOpenFolder" object:nil];
    }
    [self setupBookmarkGesture];
    static BOOL firstShow = YES;
    if (firstShow) {
        firstShow = NO;
        NSString *home = [[NSUserDefaults standardUserDefaults] stringForKey:@"mt_home_dir"];
        if (home.length && [home hasPrefix:@"/"]) {
            [self.leftPane gotoPath:home];
            [self updateTopBar];
        }
    }
    if ([MTTheme isGlass]) {
        if ([LGLiquidAssAdapter available]) {
            [self layoutGlassAnchors];
            [self ensureGlassInjected];
        } else if (self.glassBlur) {
            self.glassBlur.frame = self.view.bounds;
        }
    }
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    // 刘海/安全区适配：内容整体下坠状态栏高度，底部避开 Home Indicator
    UIEdgeInsets si = UIEdgeInsetsZero;
    if (@available(iOS 11.0, *)) si = self.view.safeAreaInsets;
    CGFloat safeTop = MAX(0, si.top);
    // 状态栏实际高度（含状态栏插件加高）；取二者较小，避免“跌两次”
    CGFloat sbH = 20.0;
    if (@available(iOS 13.0, *)) {
        UIStatusBarManager *mgr = self.view.window.windowScene.statusBarManager;
        if (mgr) sbH = MAX(20.0, mgr.statusBarFrame.size.height);
    }
    safeTop = MIN(safeTop, sbH);
    CGFloat safeBot = MAX(0, si.bottom);
    CGFloat dpiScale = [MTTheme uiScale];
    NSNumber *tb = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_topbar_h"];
    NSNumber *bb = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_bottombar_h"];
    CGFloat topH0 = tb ? [tb floatValue] * dpiScale : 56.0;   // 默认 56 不缩放，iPhone 7/8 上才和截图一致
    CGFloat botH = (bb ? [bb floatValue] : 44.0) * dpiScale;
    // 顶栏内容一律“从底边往上量固定像素”，不再用内容区中点算（之前在中点 + 固定偏移，
    // 刘海机型上 topH 变化时整条会被推出去），这样任何机型都贴着顶栏下沿排布。
    // 这几段用固定 pt，不再乘 DPI 缩放：iPhone 7/8（750×1334）上缩放后整条明显偏高
    CGFloat padB   = 2.0;    // 距顶栏底边
    CGFloat textH  = 20.0;   // 路径行
    CGFloat gapTxt = 2.0;    // 路径行与统计行间距
    CGFloat infoH  = 16.0;   // 统计行
    CGFloat iconH  = 28.0;
    CGFloat needH  = padB + infoH + gapTxt + textH;
    CGFloat topH   = MAX(topH0, safeTop + needH);
    _topBar.frame = CGRectMake(0, 0, w, topH);          // 背景铺到屏幕顶

    NSNumber *to = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_topbar_text_off"];
    CGFloat textOff = to ? [to floatValue] : 0.0;       // 手动微调：正数向下、负数向上
    CGFloat contentBottom = topH - padB + MIN(0, textOff);
    CGFloat infoY  = contentBottom - infoH;
    CGFloat pathY  = infoY - gapTxt - textH;
    // 文字再怎样也不能钻到状态栏/刘海下面
    if (pathY < safeTop) { CGFloat d = safeTop - pathY; pathY += d; infoY += d; }
    CGFloat iconCY = (pathY + contentBottom) / 2.0;
    _topSettingsButton.frame = CGRectMake(6, iconCY - iconH / 2.0, 40, iconH);
    _topMoreButton.frame = CGRectMake(w - 52, iconCY - iconH / 2.0, 40, iconH);
    _topPathLabel.frame = CGRectMake(52, pathY, w - 104, textH);
    _topInfoLabel.frame = CGRectMake(52, infoY, w - 100, infoH);
    _toolbar.frame = CGRectMake(0, h - safeBot - botH, w, botH);
    // 全面屏底部手势条那一条“增高区”：单独铺一层底栏色，避免露出 view 的顶栏色
    UIView *safeFill = [self.view viewWithTag:9911];
    if (!safeFill) {
        safeFill = [[UIView alloc] initWithFrame:CGRectZero];
        safeFill.tag = 9911;
        safeFill.userInteractionEnabled = NO;
        [self.view insertSubview:safeFill belowSubview:_toolbar];
    }
    safeFill.frame = CGRectMake(0, h - safeBot, w, safeBot);
    // 和底栏实际颜色保持一致（底栏用的是 cell/玻璃色，不是固定的 bottomBarColor）
    UIColor *barBG = _toolbar.backgroundColor;
    safeFill.backgroundColor = (barBG && CGColorGetAlpha(barBG.CGColor) > 0.01) ? barBG : [MTTheme bottomBarColor];
    safeFill.hidden = safeBot <= 0;
    NSNumber *lw = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_bottombar_line_w"];
    CGFloat lineW = lw ? MAX(0, MIN(8, [lw floatValue])) : 0;
    _toolbarLine.hidden = lineW <= 0;
    CGFloat dw0 = [self dividerWidth];
    CGFloat half0 = (w - dw0) / 2.0;
    CGFloat lineX = (self.primaryPane == self.leftPane) ? 0 : half0 + dw0;   // 跟随主文件夹
    _toolbarLine.frame = CGRectMake(lineX, h - safeBot - botH - lineW, half0, lineW);   // 主文件夹底部（底栏之上）
    [self layoutToolbar];
    CGFloat paneH = h - safeBot - botH - topH;
    CGFloat dw = [self dividerWidth];
    CGFloat half = (w - dw) / 2.0;
    _leftPane.frame = CGRectMake(0, topH, half, paneH);
    _divider.frame = CGRectMake(half, topH, dw, paneH);
    _rightPane.frame = CGRectMake(half + dw, topH, half, paneH);
}

#pragma mark - Presentation helpers

- (UIViewController *)topVC {
    UIViewController *vc = self;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

- (void)presentEditor:(UIViewController *)vc {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    nav.navigationBar.barStyle = UIBarStyleBlack;
    nav.navigationBar.tintColor = [MTTheme accent];
    [[self topVC] presentViewController:nav animated:YES completion:^{
        // 崩溃守卫：扩展编辑器在前台时标记 active，正常关掉才清除；崩了就留在文件里，下次启动自动禁用
        NSString *eid = [MTExtV2Store lastEditorExtensionID];
        if (eid.length) MTExtSafetyWatchActiveController(nav, eid);
    }];
}

- (void)alert:(NSString *)title message:(NSString *)msg {
    [MTAlertCenter showWithTitle:title message:msg];
}

- (void)confirmDelete:(NSArray<MTFileItem *> *)items {
    NSString *msg = items.count == 1 ? [NSString stringWithFormat:@"确定删除「%@」？", items[0].name]
                                     : [NSString stringWithFormat:@"确定删除选中的 %lu 项？", (unsigned long)items.count];
    [MTAlertCenter confirmWithTitle:@"删除确认" message:msg
                         confirmTitle:@"删除" cancelTitle:@"取消"
                              handler:^(BOOL ok) {
        if (ok) [self doDeleteItems:items];
    }];
}

- (void)doDeleteItems:(NSArray<MTFileItem *> *)items {
    NSMutableArray<NSString *> *failed = [NSMutableArray array];
    NSString *lastWhy = nil;
    NSUInteger okCount = 0;
    for (MTFileItem *it in items) {
        if (it.virtualItem) { [failed addObject:it.name]; lastWhy = @"压缩包内文件为只读"; continue; }
        NSError *err = nil;
        if ([MTFileStore deleteItemAtPath:it.path error:&err]) okCount++;
        else { [failed addObject:it.name]; lastWhy = err.localizedDescription ?: @"未知错误"; }
    }
    [self.leftPane reloadData];
    [self.rightPane reloadData];
    if (!failed.count) return;
    NSString *msg;
    if (failed.count == 1) {
        msg = [NSString stringWithFormat:@"「%@」删除失败：%@", failed[0], lastWhy ?: @"未知错误"];
    } else {
        msg = [NSString stringWithFormat:@"成功 %lu 项，失败 %lu 项（如「%@」）。原因：%@",
               (unsigned long)okCount, (unsigned long)failed.count, failed[0], lastWhy ?: @"未知错误"];
    }
    // 延迟一点，避免被删除确认框的 dismiss 一起吞掉
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [MTAlertCenter showWithTitle:@"删除失败" message:msg];
    });
}

- (void)promptText:(NSString *)title initial:(NSString *)initial placeholder:(NSString *)placeholder
        onConfirm:(void(^)(NSString *text))onConfirm {
    UIViewController *host = [self topVC];
    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"mt_android_alert"]) {
        [MTMaterialAlert inputInViewController:host title:title initial:initial placeholder:placeholder handler:^(NSString *text) {
            if (text.length) onConfirm(text);
        }];
        return;
    }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = initial;
        tf.placeholder = placeholder;
        tf.textColor = [UIColor labelColor];
        tf.keyboardAppearance = UIKeyboardAppearanceDark;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *text = ac.textFields.firstObject.text;
        if (text.length) onConfirm(text);
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [[self topVC] presentViewController:ac animated:YES completion:nil];
}

#pragma mark - Cross-pane transfer

- (MTFilePaneView *)otherPane:(MTFilePaneView *)pane {
    return pane == self.leftPane ? self.rightPane : self.leftPane;
}

- (void)transferItems:(NSArray<MTFileItem *> *)items fromPane:(MTFilePaneView *)pane moving:(BOOL)moving {
    MTFilePaneView *dst = [self otherPane:pane];
    NSString *dstDir = dst.currentDirectory;
    // 目标是压缩包内：把本地文件写进压缩包（解出整包 → 放入 → 重打包）
    if ([dstDir hasPrefix:@"zipv://"]) {
        NSString *zip = [MTFilePaneView zipPathOfVirtual:dstDir];
        NSString *inner = [MTFilePaneView zipInnerOfVirtual:dstDir];
        NSMutableArray *srcs = [NSMutableArray array];
        for (MTFileItem *it in items) {
            if (it.virtualItem) continue;
            [srcs addObject:it.path];
        }
        if (!srcs.count) { [self alert:@"无法操作" message:@"包内条目不能直接搬进另一个压缩包，请先解压出来。"]; return; }
        __weak typeof(self) ws = self;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSError *err = nil;
            BOOL ok = MTZipEditImportItems(zip, srcs, inner, moving, &err);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (ok) {
                    [ws alert:@"完成" message:[NSString stringWithFormat:@"已%@ %lu 项进压缩包 %@", moving ? @"移动" : @"复制", (unsigned long)srcs.count, zip.lastPathComponent]];
                } else {
                    [ws alert:@"写入压缩包失败" message:err.localizedDescription ?: @"未知错误（加密包或只读文件系统）"];
                }
                [dst reloadData];
                [pane reloadData];
            });
        });
        return;
    }
    [self runTransferItems:items index:0 moving:moving dstDir:dstDir pane:pane dst:dst
                    policy:MTConflictAskOverwrite done:[NSMutableArray array] skipped:0];
}

// policy：-1 = 遇到冲突就问；其余为「对后面所有冲突都按下这个决策」
// skipped 用可变字典计数，合并递归时能一路累加
- (void)runTransferItems:(NSArray<MTFileItem *> *)items index:(NSUInteger)i moving:(BOOL)moving
                  dstDir:(NSString *)dstDir pane:(MTFilePaneView *)pane dst:(MTFilePaneView *)dst
                  policy:(NSInteger)policy done:(NSMutableArray *)done skipped:(NSUInteger)skipped {
    if (i >= items.count) {
        [pane reloadData];
        [dst reloadData];
        if (done.count || skipped) {
            NSMutableString *msg = [NSMutableString stringWithFormat:@"%@了 %lu 项 → %@",
                                    moving ? @"移动" : @"复制", (unsigned long)done.count, dstDir];
            if (skipped) [msg appendFormat:@"\n跳过 %lu 项同名文件", (unsigned long)skipped];
            [self alert:@"完成" message:msg];
        }
        return;
    }
    MTFileItem *it = items[i];
    // 只有「目标目录＝源文件夹本身」或「目标在源文件夹内部」才非法；
    // 同一父目录里复制自己（dstDir 等于源所在目录）是合法操作，靠冲突询问改名
    NSString *srcCanon = [it.path stringByStandardizingPath];
    NSString *dstCanon = [dstDir stringByStandardizingPath];
    BOOL intoSelf = [dstCanon isEqualToString:srcCanon] ||
        [[dstCanon stringByAppendingString:@"/"] hasPrefix:[srcCanon stringByAppendingString:@"/"]];
    if (intoSelf) {
        [self alert:@"无法操作" message:@"不能把文件夹复制/移动到它自己内部。"];
        [self runTransferItems:items index:i + 1 moving:moving dstDir:dstDir pane:pane dst:dst
                        policy:policy done:done skipped:skipped];
        return;
    }

    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *plain = [dstDir stringByAppendingPathComponent:it.name];
    BOOL dstIsDir = NO, srcIsDir = NO;
    BOOL clash = [fm fileExistsAtPath:plain isDirectory:&dstIsDir] && ![plain isEqualToString:it.path];
    [fm fileExistsAtPath:it.path isDirectory:&srcIsDir];
    BOOL canMerge = clash && dstIsDir && srcIsDir;

    NSInteger eff = policy;
    if (eff == MTConflictMerge && !canMerge) eff = MTConflictRename;   // 文件 vs 文件没得合并

    if (!clash || eff == MTConflictRename) {
        NSString *dstPath = clash ? [MTFileStore uniqueDestinationPathForSource:it.path inDirectory:dstDir] : plain;
        NSError *err = nil;
        BOOL ok = moving ? [MTFileStore moveItemAtPath:it.path toPath:dstPath error:&err]
                         : [MTFileStore copyItemAtPath:it.path toPath:dstPath error:&err];
        if (ok) [done addObject:it.name];
        else if (err) [self alert:moving ? @"移动失败" : @"复制失败" message:err.localizedDescription];
        [self runTransferItems:items index:i + 1 moving:moving dstDir:dstDir pane:pane dst:dst
                        policy:policy done:done skipped:skipped];
        return;
    }

    if (eff == MTConflictSkip) {
        [self runTransferItems:items index:i + 1 moving:moving dstDir:dstDir pane:pane dst:dst
                        policy:policy done:done skipped:skipped + 1];
        return;
    }

    if (eff == MTConflictReplace) {
        [fm removeItemAtPath:plain error:NULL];
        // 删掉后重跑当前项（此时不再冲突）；policy 保持，后面照样替换
        [self runTransferItems:items index:i moving:moving dstDir:dstDir pane:pane dst:dst
                        policy:policy done:done skipped:skipped];
        return;
    }

    if (eff == MTConflictMerge) {
        // 「对后面所有冲突都合并」：内层也直接合并到底，文件冲突自动改名
        [self mergeDirectory:it.path intoDirectory:plain moving:moving policy:MTConflictMerge
                        done:done skipped:skipped
                    finished:^{
            [self runTransferItems:items index:i + 1 moving:moving dstDir:dstDir pane:pane dst:dst
                            policy:policy done:done skipped:skipped];
        }];
        return;
    }

    __weak typeof(self) ws = self;
    [MTConflictSheet askForName:it.name inFolder:dstDir isDir:dstIsDir canMerge:canMerge
                 remainingCount:items.count - i
                       decision:^(MTConflictDecision decision, BOOL applyToAll) {
        typeof(self) sf = ws;
        if (!sf) return;
        if (decision == MTConflictCancel) {
            [sf alert:@"已取消" message:[NSString stringWithFormat:@"已%@ %lu 项，其余未处理。",
                                        moving ? @"移动" : @"复制", (unsigned long)done.count]];
            [pane reloadData];
            [dst reloadData];
            return;
        }
        if (decision == MTConflictMerge) {
            NSInteger next = applyToAll ? MTConflictMerge : MTConflictAskOverwrite;
            [sf mergeDirectory:it.path intoDirectory:plain moving:moving policy:MTConflictAskOverwrite
                          done:done skipped:skipped
                      finished:^{
                [sf runTransferItems:items index:i + 1 moving:moving dstDir:dstDir pane:pane dst:dst
                              policy:next done:done skipped:skipped];
            }];
            return;
        }
        if (decision == MTConflictReplace) {
            [[NSFileManager defaultManager] removeItemAtPath:plain error:NULL];
        }
        NSInteger next = applyToAll ? decision : MTConflictAskOverwrite;
        [sf runTransferItems:items index:i moving:moving dstDir:dstDir pane:pane dst:dst
                      policy:next done:done skipped:skipped];
    }];
}

#pragma mark - 文件夹合并

// 把 srcDir 的内容合并进已存在的 dstDir：同名文件夹递归合并，同名文件按 policy 处理（-1 逐项问）
- (void)mergeDirectory:(NSString *)srcDir intoDirectory:(NSString *)dstDir moving:(BOOL)moving
                policy:(NSInteger)policy done:(NSMutableArray *)done skipped:(NSUInteger)skipped
              finished:(void (^)(void))finished {
    NSArray<NSString *> *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:srcDir error:NULL];
    if (!names) names = @[];
    [self mergeNames:names index:0 srcDir:srcDir dstDir:dstDir moving:moving policy:policy
                done:done skipped:skipped finished:finished];
}

- (void)mergeNames:(NSArray<NSString *> *)names index:(NSUInteger)i srcDir:(NSString *)srcDir
            dstDir:(NSString *)dstDir moving:(BOOL)moving policy:(NSInteger)policy
              done:(NSMutableArray *)done skipped:(NSUInteger)skipped
          finished:(void (^)(void))finished {
    if (i >= names.count) {
        // 合并完，源文件夹若还在（move 且全合并了）删掉空壳
        if (moving) {
            NSArray *left = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:srcDir error:NULL];
            if (left.count == 0) [[NSFileManager defaultManager] removeItemAtPath:srcDir error:NULL];
        }
        if (finished) finished();
        return;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *name = names[i];
    NSString *src = [srcDir stringByAppendingPathComponent:name];
    NSString *dst = [dstDir stringByAppendingPathComponent:name];
    BOOL exists = [fm fileExistsAtPath:dst];
    BOOL dstIsDir = NO, srcIsDir = NO;
    [fm fileExistsAtPath:dst isDirectory:&dstIsDir];
    [fm fileExistsAtPath:src isDirectory:&srcIsDir];
    BOOL canMerge = exists && dstIsDir && srcIsDir;
    NSInteger eff = policy;
    if (eff == MTConflictMerge && !canMerge) eff = MTConflictRename;

    void (^next)(NSInteger) = ^(NSInteger nextPolicy) {
        [self mergeNames:names index:i + 1 srcDir:srcDir dstDir:dstDir moving:moving policy:nextPolicy
                    done:done skipped:skipped finished:finished];
    };

    if (!exists || eff == MTConflictRename) {
        NSString *target = exists ? [MTFileStore uniqueDestinationPathForSource:src inDirectory:dstDir] : dst;
        NSError *err = nil;
        BOOL ok = moving ? [MTFileStore moveItemAtPath:src toPath:target error:&err]
                         : [MTFileStore copyItemAtPath:src toPath:target error:&err];
        if (ok) [done addObject:name];
        next(policy);
        return;
    }
    if (eff == MTConflictSkip) {
        next(policy);
        return;
    }
    if (eff == MTConflictReplace) {
        [fm removeItemAtPath:dst error:NULL];
        NSError *err = nil;
        BOOL ok = moving ? [MTFileStore moveItemAtPath:src toPath:dst error:&err]
                         : [MTFileStore copyItemAtPath:src toPath:dst error:&err];
        if (ok) [done addObject:name];
        next(policy);
        return;
    }
    if (eff == MTConflictMerge) {
        [self mergeDirectory:src intoDirectory:dst moving:moving policy:MTConflictAskOverwrite
                        done:done skipped:skipped finished:^{ next(policy); }];
        return;
    }

    __weak typeof(self) ws = self;
    [MTConflictSheet askForName:name inFolder:dstDir isDir:dstIsDir canMerge:canMerge
                 remainingCount:names.count - i
                       decision:^(MTConflictDecision decision, BOOL applyToAll) {
        typeof(self) sf = ws;
        if (!sf) return;
        if (decision == MTConflictCancel) {
            if (finished) finished();
            return;
        }
        NSInteger p = applyToAll ? decision : MTConflictAskOverwrite;
        if (decision == MTConflictReplace) {
            [[NSFileManager defaultManager] removeItemAtPath:dst error:NULL];
        }
        if (decision == MTConflictMerge) {
            [sf mergeDirectory:src intoDirectory:dst moving:moving policy:MTConflictAskOverwrite
                          done:done skipped:skipped finished:^{ next(p); }];
        } else {
            [sf mergeNames:names index:i srcDir:srcDir dstDir:dstDir moving:moving policy:p
                      done:done skipped:skipped finished:finished];
        }
    }];
}

#pragma mark - MTFilePaneViewDelegate

- (void)pane:(MTFilePaneView *)pane didOpenDirectory:(NSString *)path {
    MTActivityLog(@"进入目录", path);
    [self recordRecentPath:path];
    [self paneDidRequestPrimary:pane];  // 操作哪个窗口，哪个就是主文件夹
    pane.currentDirectory = path;
    pane.enterAnimated = YES;           // 进入目录播放渐入动画
    [pane reloadData];
}

- (void)pane:(MTFilePaneView *)pane didOpenItem:(MTFileItem *)item {
    MTActivityLog(@"打开", item.path);
    [self paneDidRequestPrimary:pane];
    if ([MTExtV2Store isExtensionZip:item.path]) { [self promptInstallExtension:item.path]; return; }
    UIViewController *extEditor = [MTExtV2Store editorForPath:item.path];
    if (extEditor) { [self presentEditor:extEditor]; return; }
    if (MTIsIPAPath(item.path)) {   // ipa / tipa（TrollStore 生态的签名包）走同一套安装包入口
        [self showIPAInfo:item.path];
        return;
    }
    NSString *scriptExt = item.path.pathExtension.lowercaseString;
    if ([scriptExt isEqualToString:@"py"] || [scriptExt isEqualToString:@"sh"] || [scriptExt isEqualToString:@"bash"]) {
        [self promptScriptOpen:item];
        return;
    }
    if (MTArchiveIsArchive(item.path)) {
        [self openArchivePath:item.path inPane:pane];
        return;
    }
    if (item.type == MTFileTypeAudio) {
        MTAudioPlayerController *p = [[MTAudioPlayerController alloc] initWithPath:item.path];
        p.modalPresentationStyle = UIModalPresentationOverFullScreen;
        p.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
        [self presentViewController:p animated:YES completion:nil];
        return;
    }
    if (item.type == MTFileTypePlist) {
        [self presentEditor:[[MTPlistViewerController alloc] initWithPath:item.path]];
    } else if (item.type == MTFileTypeText) {
        [self presentEditor:[[MTTextViewerController alloc] initWithPath:item.path]];
    } else {
        [self pane:pane didPreviewItem:item];
    }
}

// IPA 安装包详情（截图 6 样式）：解压读 Info.plist，行式键值 + 功能/查看/安装
- (void)showIPAInfo:(NSString *)ipaPath {
    NSData *pd = MTZipReadEntry(ipaPath, @"Info.plist");
    NSDictionary *info = nil;
    if (pd) info = [NSPropertyListSerialization propertyListWithData:pd options:NSPropertyListImmutable format:NULL error:NULL];
    if (![info isKindOfClass:[NSDictionary class]]) {
        [MTAlertCenter showWithTitle:@"无法读取 IPA" message:@"这个 IPA 已损坏，或不是标准 zip 包（缺少 Payload/*.app/Info.plist）"];
        return;
    }
    NSString *bid = info[@"CFBundleIdentifier"] ?: @"-";
    NSString *name = info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"] ?: @"App";
    NSString *ver = info[@"CFBundleShortVersionString"] ?: @"-";
    NSString *build = info[@"CFBundleVersion"] ?: @"-";
    NSString *minOS = info[@"MinimumOSVersion"] ?: @"-";
    NSString *execName = info[@"CFBundleExecutable"] ?: @"-";
    NSString *dtsdk = info[@"DTSDKName"] ?: info[@"DTPlatformVersion"] ?: @"";
    NSString *platform = info[@"CFBundleSupportedPlatforms"] ? info[@"CFBundleSupportedPlatforms"][0] : @"iPhoneOS";
    unsigned long long sz = [[[NSFileManager defaultManager] attributesOfItemAtPath:ipaPath error:NULL][NSFileSize] unsignedLongLongValue];
    NSArray *entries = MTArchiveListEntries(ipaPath);
    NSUInteger appFiles = 0;
    for (NSDictionary *e in entries) {
        NSString *n = e[@"name"] ?: e[@"path"] ?: @"";
        if ([n hasPrefix:@"Payload/"] && [n.pathExtension.lowercaseString isEqualToString:@"app"]) appFiles++;
        else if ([n hasPrefix:@"Payload/"] && ![n hasSuffix:@"/"]) appFiles++;
    }
    // 内嵌描述文件：能读到就给出团队与到期
    NSString *signText = @"未签名 / 无描述文件";
    NSData *prov = MTZipReadEntry(ipaPath, @"embedded.mobileprovision");
    if (prov.length) {
        NSData *plistData = nil;
        NSRange r0 = [prov rangeOfData:[@"<?xml" dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(0, prov.length)];
        NSRange r1 = [prov rangeOfData:[@"</plist>" dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(0, prov.length)];
        if (r0.location != NSNotFound && r1.location != NSNotFound && NSMaxRange(r1) > r0.location) {
            plistData = [prov subdataWithRange:NSMakeRange(r0.location, NSMaxRange(r1) - r0.location)];
        }
        NSDictionary *pp = plistData ? [NSPropertyListSerialization propertyListWithData:plistData options:NSPropertyListImmutable format:NULL error:NULL] : nil;
        if ([pp isKindOfClass:[NSDictionary class]]) {
            NSString *team = pp[@"TeamName"] ?: @"";
            NSDate *exp = pp[@"ExpirationDate"];
            NSDateFormatter *df = [NSDateFormatter new];
            df.dateFormat = @"yyyy-MM-dd";
            if (!team.length) team = @"未知团队";
            signText = exp ? [NSString stringWithFormat:@"已签名 · %@ · %@ 到期", team, [df stringFromDate:exp]] : @"已签名（有描述文件）";
        }
    }

    UIWindow *win = self.view.window;
    UIView *mask = [[UIView alloc] initWithFrame:win.bounds];
    mask.tag = 9910;
    mask.backgroundColor = [UIColor colorWithWhite:0 alpha:0];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissFloatingPanel:)];
    [mask addGestureRecognizer:tap];

    CGFloat W = MIN(win.bounds.size.width * 0.9, 360);
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 0)];
    card.backgroundColor = ([MTTheme mode] == MTThemeModeMT ? [UIColor colorWithWhite:0.255 alpha:1.0] : [MTTheme panel]);
    card.layer.cornerRadius = 16; card.clipsToBounds = YES;

    UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(16, 16, 58, 58)];
    iv.layer.cornerRadius = 13; iv.clipsToBounds = YES; iv.backgroundColor = [MTTheme cell];
    iv.image = [MTFilePaneView ipaAppIcon:ipaPath] ?: [UIImage imageNamed:@"AppIcon60x60"];
    iv.transform = CGAffineTransformMakeScale(0.5, 0.5);
    iv.alpha = 0;
    [card addSubview:iv];
    UILabel *nm = [[UILabel alloc] initWithFrame:CGRectMake(86, 20, W - 102, 24)];
    nm.text = name; nm.font = [UIFont boldSystemFontOfSize:17]; nm.textColor = [MTTheme text];
    [card addSubview:nm];
    UILabel *vr = [[UILabel alloc] initWithFrame:CGRectMake(86, 45, W - 102, 18)];
    vr.text = [NSString stringWithFormat:@"%@ (%@)", ver, build];
    vr.font = [UIFont systemFontOfSize:13]; vr.textColor = [MTTheme textDim];
    [card addSubview:vr];
    UILabel *chip = [[UILabel alloc] initWithFrame:CGRectMake(86, 64, 0, 18)];
    chip.text = platform;
    chip.font = [UIFont systemFontOfSize:10 weight:UIFontWeightMedium];
    chip.textColor = [MTTheme accent];
    [chip sizeToFit];
    chip.frame = CGRectMake(86, 63, chip.bounds.size.width + 14, 16);
    chip.textAlignment = NSTextAlignmentCenter;
    chip.layer.cornerRadius = 8; chip.clipsToBounds = YES;
    chip.backgroundColor = [[MTTheme accent] colorWithAlphaComponent:0.14];
    [card addSubview:chip];

    NSArray *rows = @[@[@"包名", bid], @[@"版本号", [NSString stringWithFormat:@"%@ (build %@)", ver, build]],
                      @[@"可执行文件", execName],
                      @[@"安装包大小", MTFormatSize(sz)],
                      @[@"包内文件", [NSString stringWithFormat:@"%lu 个", (unsigned long)appFiles]],
                      @[@"签名状态", signText],
                      @[@"编译 SDK", dtsdk.length ? dtsdk : @"-"],
                      @[@"最低系统", [NSString stringWithFormat:@"iOS %@", minOS]]];
    CGFloat y = 84;
    NSMutableArray *rowViews = [NSMutableArray array];
    for (NSArray *r in rows) {
        UILabel *k = [[UILabel alloc] initWithFrame:CGRectMake(16, y, 88, 20)];
        k.text = r[0]; k.font = [UIFont systemFontOfSize:12.5]; k.textColor = [MTTheme textDim];
        [card addSubview:k];
        UILabel *v = [[UILabel alloc] initWithFrame:CGRectMake(108, y, W - 124, 20)];
        v.text = r[1]; v.font = [UIFont systemFontOfSize:12.5]; v.textColor = [MTTheme text];
        v.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [card addSubview:v];
        [rowViews addObject:@[k, v]];
        y += 25;
    }
    y += 8;
    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0, y, W, 0.5)];
    line.backgroundColor = [MTTheme listDividerColor]; [card addSubview:line];
    y += 1;

    NSArray *btns = @[@"功能", @"查看", @"安装"];
    CGFloat bw = W / btns.count;
    for (NSInteger i = 0; i < btns.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(i * bw, y, bw, 48);
        [b setTitle:btns[i] forState:UIControlStateNormal];
        [b setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
        b.tag = i;
        b.accessibilityIdentifier = ipaPath;
        [b addTarget:self action:@selector(ipaActionTap:) forControlEvents:UIControlEventTouchUpInside];
        [MTMaterialRipple enableOnButton:b style:2];
        [card addSubview:b];
    }
    y += 48;
    card.frame = CGRectMake((win.bounds.size.width - W)/2.0, (win.bounds.size.height - y)/2.0, W, y);
    [mask addSubview:card];
    [win addSubview:mask];

    // 入场：遮罩渐显 + 卡片缩放入位 + 图标弹簧 + 键值行逐条滑入
    card.transform = CGAffineTransformMakeScale(0.9, 0.9);
    [UIView animateWithDuration:0.22 animations:^{ mask.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55]; }];
    [UIView animateWithDuration:0.34 delay:0.02 usingSpringWithDamping:0.78 initialSpringVelocity:0.6
                        options:UIViewAnimationOptionCurveEaseOut animations:^{
        card.transform = CGAffineTransformIdentity;
    } completion:nil];
    [UIView animateWithDuration:0.42 delay:0.10 usingSpringWithDamping:0.55 initialSpringVelocity:0.9
                        options:UIViewAnimationOptionCurveEaseOut animations:^{
        iv.transform = CGAffineTransformIdentity; iv.alpha = 1;
    } completion:nil];
    for (NSInteger i = 0; i < (NSInteger)rowViews.count; i++) {
        for (UIView *v in rowViews[i]) {
            v.alpha = 0;
            v.transform = CGAffineTransformMakeTranslation(0, 6);
            [UIView animateWithDuration:0.22 delay:0.12 + 0.035 * i options:UIViewAnimationOptionCurveEaseOut animations:^{
                v.alpha = 1; v.transform = CGAffineTransformIdentity;
            } completion:nil];
        }
    }
}

- (void)dismissFloatingPanel:(UITapGestureRecognizer *)g {
    UIView *mask = g.view ?: [self.view.window viewWithTag:9910];
    [UIView animateWithDuration:0.18 animations:^{ mask.alpha = 0; } completion:^(BOOL f){ [mask removeFromSuperview]; }];
}

- (void)ipaActionTap:(UIButton *)b {
    NSString *ipa = b.accessibilityIdentifier;
    if (b.tag == 1) {   // 查看：把 IPA 当 zip 打开预览（与压缩包共用虚拟目录）
        [self dismissFloatingPanel:nil];
        [self openArchivePath:ipa inPane:self.primaryPane];
        return;
    }
    if (b.tag == 2) {   // 安装：解压 Payload 到应用目录并刷新图标缓存
        NSString *apps = MTJBPath(@"Applications");
        if (![[NSFileManager defaultManager] fileExistsAtPath:apps]) apps = @"/Applications";
        NSString *tmp = [@"/var/mobile/Documents/MTFile/.tmp" stringByAppendingPathComponent:@"ipa_install"];
        [[NSFileManager defaultManager] removeItemAtPath:tmp error:NULL];
        NSArray *entries = MTArchiveListEntries(ipa);
        NSUInteger total = entries.count;
        [[MTProgressHUD shared] showWithTitle:@"提取 IPA"];
        MTArchiveProgressEntryHook = ^(NSUInteger done, NSString *name) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [[MTProgressHUD shared] updateDone:done total:total
                                           detail:[NSString stringWithFormat:@"%@ · %lu/%lu", name ?: @"", (unsigned long)done, (unsigned long)total]];
            });
        };
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSError *err = nil;
            BOOL extracted = MTArchiveExtractAll(ipa, tmp, &err);
            dispatch_async(dispatch_get_main_queue(), ^{
                MTArchiveProgressEntryHook = nil;
                [[MTProgressHUD shared] hide];
                if (!extracted) {
                    [self dismissFloatingPanel:nil];
                    [MTAlertCenter showWithTitle:@"安装失败" message:err.localizedDescription ?: @"IPA 解压失败"];
                    return;
                }
                NSString *payload = [tmp stringByAppendingPathComponent:@"Payload"];
                NSArray *items = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:payload error:NULL];
                BOOL ok = NO;
                for (NSString *f in items) {
                    if (![f.pathExtension isEqualToString:@"app"]) continue;
                    NSString *dst = [apps stringByAppendingPathComponent:f];
                    [[NSFileManager defaultManager] removeItemAtPath:dst error:NULL];
                    NSError *cerr = nil;
                    if ([[NSFileManager defaultManager] copyItemAtPath:[payload stringByAppendingPathComponent:f] toPath:dst error:&cerr]) ok = YES;
                }
                MTRunShellIPA(@"uicache -a 2>/dev/null");
                [self dismissFloatingPanel:nil];
                [MTAlertCenter showWithTitle:(ok ? @"安装完成" : @"安装失败") message:(ok ? @"已复制到应用目录并刷新图标" : @"复制失败，请检查权限")];
            });
        });
        return;
    }
    if (b.tag == 0) {   // 更多 → IPA 工具
        [self showIPATools:ipa];
        return;
    }
}

- (void)promptScriptOpen:(MTFileItem *)item {
    NSString *ext = item.path.pathExtension.lowercaseString;
    NSString *kind = [ext isEqualToString:@"py"] ? @"Python" : @"Shell";
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:item.name
                                                                message:[NSString stringWithFormat:@"%@ 脚本：选择打开方式", kind]
                                                         preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"编辑" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self presentEditor:[[MTTextViewerController alloc] initWithPath:item.path]];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"在终端运行" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self runScriptItem:item];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    ac.popoverPresentationController.sourceView = self.view;
    UIViewController *host = [self topVC];
    [host presentViewController:ac animated:YES completion:nil];
}

- (NSString *)pythonExecutable {
    NSArray *cands = @[@"/usr/bin/python3", @"/usr/local/bin/python3", @"/var/jb/usr/bin/python3",
                       MTJBPath(@"usr/bin/python3"), MTJBPath(@"usr/local/bin/python3")];
    for (NSString *p in cands) {
        if (p.length && [[NSFileManager defaultManager] isExecutableFileAtPath:p]) return p;
    }
    return nil;
}

- (void)runScriptItem:(MTFileItem *)item {
    NSString *ext = item.path.pathExtension.lowercaseString;
    NSString *quoted = [NSString stringWithFormat:@"'%@'",
                        [item.path stringByReplacingOccurrencesOfString:@"'" withString:@"'\''"]];
    NSString *cmd = nil;
    if ([ext isEqualToString:@"py"]) {
        NSString *py = [self pythonExecutable];
        if (!py) {
            [MTAlertCenter showWithTitle:@"未找到 Python"
                                  message:@"当前环境没有可用的 python3，可先用 Sileo 安装 python3 后再运行。"];
            return;
        }
        cmd = [NSString stringWithFormat:@"'%@' %@", py, quoted];
    } else {
        cmd = [NSString stringWithFormat:@"sh %@", quoted];
    }
    MTTerminalController *t = [[MTTerminalController alloc] initWithDirectory:item.path.stringByDeletingLastPathComponent command:cmd];
    [self presentModalFeature:t];
}

- (void)pane:(MTFilePaneView *)pane didPreviewItem:(MTFileItem *)item {
    [self paneDidRequestPrimary:pane];
    switch (item.type) {
        case MTFileTypeImage: {
            [self presentEditor:[[MTImageViewerController alloc] initWithPath:item.path]];
            break;
        }
        case MTFileTypePlist:
            [self presentEditor:[[MTPlistViewerController alloc] initWithPath:item.path]];
            break;
        case MTFileTypeText:
            [self presentEditor:[[MTTextViewerController alloc] initWithPath:item.path]];
            break;
        default: {
            // 未知类型 → Quick Look 兜底预览（Filos 同款）
            [self presentQuickLook:item.path];
            break;
        }
    }
}

- (void)presentQuickLook:(NSString *)path {
    QLPreviewController *ql = [[QLPreviewController alloc] init];
    ql.dataSource = self;
    _quickLookURL = [NSURL fileURLWithPath:path];
    [self presentViewController:ql animated:YES completion:nil];
}

#pragma mark - QLPreviewControllerDataSource

- (NSInteger)numberOfPreviewItemsInPreviewController:(QLPreviewController *)controller { return _quickLookURL ? 1 : 0; }
- (id<QLPreviewItem>)previewController:(QLPreviewController *)controller previewItemAtIndex:(NSInteger)index { return _quickLookURL; }

#pragma mark - UIDocumentPickerDelegate（导入文件，Filos handleImport 同款）

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (!urls.count) return;
    NSString *dstDir = self.primaryPane.currentDirectory;
    NSMutableArray *imported = [NSMutableArray array];
    for (NSURL *url in urls) {
        BOOL access = [url startAccessingSecurityScopedResource];
        NSError *err = nil;
        NSData *data = [NSData dataWithContentsOfURL:url options:0 error:&err];
        if (data) {
            NSString *dest = [dstDir stringByAppendingPathComponent:url.lastPathComponent];
            NSError *werr = nil;
            if ([[NSFileManager defaultManager] fileExistsAtPath:dest]) {
                NSString *base = url.lastPathComponent.stringByDeletingPathExtension;
                NSString *ext = url.lastPathComponent.pathExtension;
                dest = [dstDir stringByAppendingPathComponent:
                        [NSString stringWithFormat:@"%@-%@.%@", base, [self importTimeStamp], ext.length ? ext : @"txt"]];
            }
            if ([data writeToFile:dest atomically:YES]) {
                [imported addObject:url.lastPathComponent];
                MTActivityLog(@"导入文件", dest);
            } else {
                [self alert:@"导入失败" message:[NSString stringWithFormat:@"%@：%@", url.lastPathComponent, werr.localizedDescription ?: @"写入失败"]];
            }
        } else {
            [self alert:@"导入失败" message:err.localizedDescription ?: @"无法读取所选文件"];
        }
        if (access) [url stopAccessingSecurityScopedResource];
    }
    [self.leftPane reloadData];
    [self.rightPane reloadData];
    if (imported.count) [self toast:[NSString stringWithFormat:@"已导入 %lu 个文件", (unsigned long)imported.count]];
}

- (NSString *)importTimeStamp {
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateFormat = @"yyyyMMdd-HHmmss";
    return [df stringFromDate:[NSDate date]];
}

// 属性 → 完整信息页（Filos InfoViewer）
- (void)showItemProps:(MTFileItem *)item {
    // 安卓 MT 风格属性弹窗（名称/目录/类型/大小/修改时间/权限/所有者/用户组/文件数/文件夹数）
    UIWindow *win = self.view.window ?: [UIApplication sharedApplication].keyWindow;
    __weak typeof(self) ws = self;
    [MTPropsPanel showForPath:item.path window:win onChanged:^(NSString *p) {
        (void)p;
        [ws.leftPane reloadData];
        [ws.rightPane reloadData];
    }];
}

- (void)pane:(MTFilePaneView *)pane requestRenameItem:(MTFileItem *)item {
    [self promptText:@"重命名" initial:item.name placeholder:@"新名称" onConfirm:^(NSString *text) {
        NSError *err = nil;
        if (![MTFileStore renameItemAtPath:item.path toName:text error:&err]) {
            [self alert:@"重命名失败" message:err.localizedDescription ?: @"目标已存在或无权限"];
        } else {
            MTActivityLog(@"重命名", item.path);
        }
        [self.leftPane clearNewFileMarks];
        [self.rightPane clearNewFileMarks];
        [self.leftPane reloadData];
        [self.rightPane reloadData];
    }];
}

- (void)pane:(MTFilePaneView *)pane requestDeleteItems:(NSArray<MTFileItem *> *)items {
    for (MTFileItem *it in items) MTActivityLog(@"删除", it.path);
    [self confirmDelete:items];
}

- (void)pane:(MTFilePaneView *)pane requestCopyItems:(NSArray<MTFileItem *> *)items toOtherPane:(BOOL)toOther {
    for (MTFileItem *it in items) MTActivityLog(@"复制", it.path);
    [self transferItems:items fromPane:pane moving:NO];
}

- (void)pane:(MTFilePaneView *)pane requestMoveItems:(NSArray<MTFileItem *> *)items toOtherPane:(BOOL)toOther {
    for (MTFileItem *it in items) MTActivityLog(@"移动", it.path);
    [self transferItems:items fromPane:pane moving:YES];
}

- (void)pane:(MTFilePaneView *)pane requestNewFolderInDirectory:(NSString *)dir {
    [self promptText:@"新建文件夹" initial:@"" placeholder:@"文件夹名称" onConfirm:^(NSString *text) {
        NSError *err = nil;
        NSString *path = [dir stringByAppendingPathComponent:text];
        if (![MTFileStore createDirectoryAtPath:path error:&err]) {
            [self alert:@"新建失败" message:err.localizedDescription ?: @"可能已存在"];
        } else {
            MTActivityLog(@"新建文件夹", path);
        }
        [self.leftPane reloadData];
        [self.rightPane reloadData];
    }];
}

- (void)pane:(MTFilePaneView *)pane requestGotoPath:(NSString *)dir {
    [self promptText:@"跳转路径" initial:dir placeholder:@"/var/mobile/Documents" onConfirm:^(NSString *text) {
        BOOL isDir = NO;
        if ([[NSFileManager defaultManager] fileExistsAtPath:text isDirectory:&isDir] && isDir) {
            pane.currentDirectory = text;
            [pane reloadData];
        } else {
            [self alert:@"路径无效" message:@"目录不存在或不可访问"];
        }
    }];
}

- (void)pane:(MTFilePaneView *)pane requestSearchInDirectory:(NSString *)dir {
    BOOL rec = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_search_recursive"]
                   ? [[NSUserDefaults standardUserDefaults] boolForKey:@"mt_search_recursive"] : YES;
    [MTMaterialAlert searchInViewController:[self topVC] title:@"搜索" toggle:@"包含子目录" toggleOn:rec
                                    handler:^(NSString *text, BOOL recursive) {
        [[NSUserDefaults standardUserDefaults] setBool:recursive forKey:@"mt_search_recursive"];
        [[NSUserDefaults standardUserDefaults] synchronize];
        [pane setSearchQuery:text recursive:recursive];
    }];
}

- (void)pane:(MTFilePaneView *)pane requestSortInDirectory:(NSString *)dir {
    MTSortPanelController *panel = [MTSortPanelController new];
    panel.pane = pane;
    [[self topVC] presentViewController:panel animated:YES completion:nil];
}

- (void)pane:(MTFilePaneView *)pane requestShowProperties:(MTFileItem *)item {
    // 修复：属性必须显示属性弹窗，之前错调 didPreviewItem 导致"点属性直接打开文件"
    [self showItemProps:item];
}

#pragma mark - 主文件夹 / 同步 / 交换窗口（MT 双窗口核心）

- (void)paneDidRequestPrimary:(MTFilePaneView *)pane {
    self.primaryPane = pane;
    self.leftPane.isPrimary = (pane == self.leftPane);
    self.rightPane.isPrimary = (pane == self.rightPane);
    [self updateTopBar];
    [self.view setNeedsLayout];   // 分割线跟随主栏位置
}

- (void)paneDidChangeMultiSelect:(MTFilePaneView *)pane {
    [self rebuildToolbar];
    [self updateTopBar];
}

- (void)paneDidRequestSync:(MTFilePaneView *)pane {
    // MT 同步：另一窗口立即跟随当前窗口的路径，无弹窗
    MTFilePaneView *other = [self otherPane:pane];
    if (![other.currentDirectory isEqualToString:pane.currentDirectory]) {
        other.currentDirectory = pane.currentDirectory;
        [other reloadData];
    }
    [self updateTopBar];
}

- (void)paneDidRequestSwap:(MTFilePaneView *)pane {
    NSString *leftDir = self.leftPane.currentDirectory;
    self.leftPane.currentDirectory = self.rightPane.currentDirectory;
    self.rightPane.currentDirectory = leftDir;
    [self.leftPane reloadData];
    [self.rightPane reloadData];
    [self updateTopBar];
}

- (void)paneDidNavigate:(MTFilePaneView *)pane {
    if (pane == self.primaryPane) [self updateTopBar];
    // 双栏互记对方目录：同目录时长按「移动」置灰
    _leftPane.peerDirectory = _rightPane.currentDirectory;
    _rightPane.peerDirectory = _leftPane.currentDirectory;
}

- (void)pane:(MTFilePaneView *)pane fallbackZipToTemp:(NSString *)zipPath {
    NSString *base = [zipPath.lastPathComponent stringByDeletingPathExtension] ?: @"zip";
    NSString *dest = [@"/var/mobile/Documents/MTFile/.tmp/MTZipPreview" stringByAppendingPathComponent:base];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:dest error:NULL];
    NSError *exErr = nil;
    if (MTArchiveExtractAll(zipPath, dest, &exErr)) {
        if (!pane.mtZipReturnPath.length) pane.mtZipReturnPath = [zipPath stringByDeletingLastPathComponent];
        pane.mtZipTempPath = dest;
        pane.currentDirectory = dest;
        pane.enterAnimated = YES;
        [pane reloadData];
        [self updateTopBar];
        [self toast:[NSString stringWithFormat:@"已解压到临时目录 %@", base]];
    }
}

#pragma mark - IPA 工具（改包名 / 改显示名 / 注入 dylib / 重签）

- (void)showIPATools:(NSString *)ipaPath {
    NSDictionary *meta = [MTIPATool inspect:ipaPath];
    if (!meta.count) {
        [MTAlertCenter showWithTitle:@"IPA 工具" message:@"读不到这个 IPA 的 Info.plist，可能已损坏或不是标准包。"];
        return;
    }
    UIWindow *win = self.view.window;
    [[win viewWithTag:9910] removeFromSuperview];
    UIView *mask = [[UIView alloc] initWithFrame:win.bounds];
    mask.tag = 9911;
    mask.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissIPATools:)];
    tap.delegate = (id<UIGestureRecognizerDelegate>)self;
    [mask addGestureRecognizer:tap];

    CGFloat W = MIN(win.bounds.size.width * 0.92, 460);
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 0)];
    card.backgroundColor = ([MTTheme mode] == MTThemeModeMT ? [UIColor colorWithWhite:0.255 alpha:1.0] : [MTTheme panel]);
    card.layer.cornerRadius = 14; card.clipsToBounds = YES;
    card.userInteractionEnabled = YES;
    card.tag = 99110;

    CGFloat x = 16;
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(x, 16, W - 32, 22)];
    title.text = @"IPA 工具";
    title.font = [UIFont boldSystemFontOfSize:17];
    title.textColor = [MTTheme text];
    [card addSubview:title];

    UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(x, 40, W - 32, 18)];
    sub.text = [NSString stringWithFormat:@"%@ · %@", meta[@"bundleID"] ?: @"-", meta[@"version"] ?: @"-"];
    sub.font = [UIFont systemFontOfSize:12];
    sub.textColor = [MTTheme textDim];
    [card addSubview:sub];

    CGFloat y = 68;
    NSArray *labels = @[@"包名", @"显示名", @"dylib 路径"];
    NSArray *tags = @[@7201, @7202, @7203];
    NSArray *phs = @[meta[@"bundleID"] ?: @"com.example.app", meta[@"name"] ?: @"App 名称", @"留空则不注入"];
    for (NSInteger i = 0; i < 3; i++) {
        UILabel *lab = [[UILabel alloc] initWithFrame:CGRectMake(x, y, 74, 34)];
        lab.text = labels[i];
        lab.font = [UIFont systemFontOfSize:13];
        lab.textColor = [MTTheme textDim];
        [card addSubview:lab];

        UITextField *tf = [[UITextField alloc] initWithFrame:CGRectMake(x + 78, y, W - x * 2 - 78, 34)];
        tf.tag = [tags[i] integerValue];
        tf.placeholder = phs[i];
        tf.font = [UIFont systemFontOfSize:13];
        tf.textColor = [MTTheme text];
        tf.backgroundColor = [MTTheme cell];
        tf.layer.cornerRadius = 8;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 34)];
        tf.leftViewMode = UITextFieldViewModeAlways;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
        [card addSubview:tf];
        y += 42;
    }

    UILabel *rsLab = [[UILabel alloc] initWithFrame:CGRectMake(x, y, 74, 30)];
    rsLab.text = @"重签";
    rsLab.font = [UIFont systemFontOfSize:13];
    rsLab.textColor = [MTTheme textDim];
    [card addSubview:rsLab];
    UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(x + 78, y - 2, 52, 30)];
    sw.tag = 7204;
    sw.on = YES;
    sw.onTintColor = [MTTheme accent];
    [card addSubview:sw];
    y += 44;

    UILabel *note = [[UILabel alloc] initWithFrame:CGRectMake(x, y, W - 32, 34)];
    note.text = @"dylib 会拷到 .app 根目录，加载路径 @executable_path/<文件名>；注入需要二进制头部有余量。产物保存在原 IPA 同目录。";
    note.numberOfLines = 0;
    note.font = [UIFont systemFontOfSize:11];
    note.textColor = [MTTheme textDim];
    [card addSubview:note];
    y += 42;

    // 快捷操作：2×2
    NSArray *quicks = @[@[@"复制包名", @"copy.bid", @"copybid"],
                        @[@"复制版本", @"number", @"copyver"],
                        @[@"导出 Info.plist", @"doc.text", @"plist"],
                        @[@"解包 .app", @"shippingbox", @"unzip"]];
    CGFloat colW = (W - 32 - 8) / 2.0;
    for (NSInteger i = 0; i < (NSInteger)quicks.count; i++) {
        NSArray *q = quicks[i];
        CGFloat bx = x + (i % 2) * (colW + 8);
        CGFloat by = y + (i / 2) * 44;
        UIButton *qb = [UIButton buttonWithType:UIButtonTypeSystem];
        qb.frame = CGRectMake(bx, by, colW, 38);
        qb.backgroundColor = [MTTheme cell];
        qb.layer.cornerRadius = 9;
        [qb setTitle:q[0] forState:UIControlStateNormal];
        [qb setTitleColor:[MTTheme text] forState:UIControlStateNormal];
        qb.titleLabel.font = [UIFont systemFontOfSize:13];
        [qb setImage:[UIImage systemImageNamed:q[1]] forState:UIControlStateNormal];
        qb.tintColor = [MTTheme accent];
        qb.imageEdgeInsets = UIEdgeInsetsMake(0, -4, 0, 4);
        qb.tag = 7210 + i;
        qb.accessibilityIdentifier = q[2];
        [qb addTarget:self action:@selector(ipaQuickTap:) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:qb];
    }
    y += 44 * 2 + 2;

    UIButton *go = [UIButton buttonWithType:UIButtonTypeSystem];
    go.frame = CGRectMake(x, y, W - 32, 44);
    go.backgroundColor = [MTTheme cell];
    go.layer.cornerRadius = 10;
    [go setTitle:@"生成新 IPA" forState:UIControlStateNormal];
    [go setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    go.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    go.tag = 7205;
    go.accessibilityIdentifier = ipaPath;
    [go addTarget:self action:@selector(ipaPatchTap:) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:go];
    y += 58;

    card.frame = CGRectMake((win.bounds.size.width - W) / 2.0,
                            MAX(70, (win.bounds.size.height - y) / 2.0 - 40), W, y);
    [mask addSubview:card];
    // 入场：背景淡入 + 卡片缩放回弹（与其它面板统一手感）
    mask.alpha = 0.0;
    card.alpha = 0.0;
    card.transform = CGAffineTransformMakeScale(0.88, 0.88);
    [win addSubview:mask];
    [UIView animateWithDuration:0.16 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        mask.alpha = 1.0;
    } completion:nil];
    [UIView animateWithDuration:0.36 delay:0.03 usingSpringWithDamping:0.80 initialSpringVelocity:0.4
                         options:UIViewAnimationOptionCurveEaseOut animations:^{
        card.alpha = 1.0;
        card.transform = CGAffineTransformIdentity;
    } completion:nil];
}

// IPA 快捷操作：复制包名 / 复制版本 / 导出 Info.plist / 解包 .app
- (void)ipaQuickTap:(UIButton *)b {
    UIView *card = b.superview;
    UIButton *go = (UIButton *)[card viewWithTag:7205];
    NSString *ipa = go.accessibilityIdentifier;
    NSDictionary *meta = [MTIPATool inspect:ipa];
    NSString *key = b.accessibilityIdentifier ?: @"";
    if (!meta.count) { [self showIPAToast:@"读不到这个 IPA 的信息"]; return; }

    if ([key isEqualToString:@"copybid"] || [key isEqualToString:@"copyver"]) {
        NSString *v = [key isEqualToString:@"copybid"] ? meta[@"bundleID"] : meta[@"version"];
        if (![v isKindOfClass:[NSString class]] || !v.length) { [self showIPAToast:@"这一项是空的"]; return; }
        [UIPasteboard generalPasteboard].string = v;
        [self showIPAToast:[NSString stringWithFormat:@"已复制：%@", v]];
        return;
    }

    NSString *dir = ipa.stringByDeletingLastPathComponent;
    NSString *appPath = meta[@"appPath"] ?: @"";      // Payload/X.app
    NSString *base = appPath.lastPathComponent.stringByDeletingPathExtension;
    if (!base.length) base = ipa.lastPathComponent.stringByDeletingPathExtension;
    b.enabled = NO;
    NSString *title = b.titleLabel.text;
    [b setTitle:@"处理中…" forState:UIControlStateNormal];

    if ([key isEqualToString:@"plist"]) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSString *inner = appPath.length ? [appPath stringByAppendingPathComponent:@"Info.plist"] : @"Info.plist";
            NSData *d = MTArchiveReadEntryAt(ipa, inner);
            NSString *out = nil;
            if (d.length) {
                out = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-Info.plist", base]];
                if ([[NSFileManager defaultManager] fileExistsAtPath:out]) {
                    out = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-Info-%ld.plist", base, (long)[[NSDate date] timeIntervalSince1970]]];
                }
                if (![d writeToFile:out atomically:YES]) out = nil;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                b.enabled = YES;
                [b setTitle:title forState:UIControlStateNormal];
                [self showIPAToast:out.length ? [@"已导出：" stringByAppendingString:out.lastPathComponent] : @"导出失败"];
            });
        });
        return;
    }

    if ([key isEqualToString:@"unzip"]) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSFileManager *fm = [NSFileManager defaultManager];
            NSString *tmp = [@"/var/mobile/Documents/MTFile/.tmp/ipaunpack" stringByAppendingPathComponent:
                             [NSString stringWithFormat:@"%08x", (unsigned)arc4random()]];
            NSError *exErr = nil;
            BOOL ok = MTArchiveExtractAll(ipa, tmp, &exErr);
            NSString *moved = nil;
            if (ok) {
                NSString *src = [tmp stringByAppendingPathComponent:appPath];
                if (appPath.length && [fm fileExistsAtPath:src]) {
                    NSString *dst = [dir stringByAppendingPathComponent:[base stringByAppendingString:@".app"]];
                    if ([fm fileExistsAtPath:dst]) {
                        dst = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%ld.app", base, (long)[[NSDate date] timeIntervalSince1970]]];
                    }
                    if ([fm copyItemAtPath:src toPath:dst error:NULL]) moved = dst;
                }
            }
            [fm removeItemAtPath:tmp error:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                b.enabled = YES;
                [b setTitle:title forState:UIControlStateNormal];
                [self showIPAToast:moved.length ? [@"已解出：" stringByAppendingString:moved.lastPathComponent]
                                             : (exErr.localizedDescription.length ? exErr.localizedDescription : @"解包失败（可能是加密包）")];
                if (moved.length) {
                    [self.leftPane reloadData];
                    [self.rightPane reloadData];
                }
            });
        });
        return;
    }
    b.enabled = YES;
    [b setTitle:title forState:UIControlStateNormal];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)t {
    if (g.view.tag == 9911 && [t.view isDescendantOfView:[g.view viewWithTag:99110]]) return NO;
    return YES;
}

- (void)dismissIPATools:(UITapGestureRecognizer *)g {
    UIView *mask = g.view;
    UIView *card = [mask viewWithTag:99110];
    [UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        mask.alpha = 0.0;
        card.alpha = 0.0;
        card.transform = CGAffineTransformMakeScale(0.92, 0.92);
    } completion:^(BOOL f) {
        card.transform = CGAffineTransformIdentity;
        [mask removeFromSuperview];
    }];
}

- (void)ipaPatchTap:(UIButton *)b {
    UIView *card = b.superview;
    NSString *ipa = b.accessibilityIdentifier;
    UITextField *bidTF = (UITextField *)[card viewWithTag:7201];
    UITextField *nameTF = (UITextField *)[card viewWithTag:7202];
    UITextField *dylibTF = (UITextField *)[card viewWithTag:7203];
    UISwitch *sw = (UISwitch *)[card viewWithTag:7204];
    NSString *bid = [bidTF.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSString *nm = [nameTF.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSString *dy = [dylibTF.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    [card endEditing:YES];
    if (!bid.length && !nm.length && !dy.length) {
        [self showIPAToast:@"没有要改的内容"];
        return;
    }
    b.enabled = NO;
    [b setTitle:@"处理中…（大包可能较慢）" forState:UIControlStateNormal];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSString *err = nil;
        NSString *out = [MTIPATool patch:ipa bundleID:bid displayName:nm dylib:dy resign:sw.on error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            b.enabled = YES;
            [b setTitle:@"生成新 IPA" forState:UIControlStateNormal];
            if (out.length) [self showIPAToast:[@"已生成：" stringByAppendingString:out.lastPathComponent]];
            else [self showIPAToast:err.length ? err : @"处理失败"];
        });
    });
}

- (void)showIPAToast:(NSString *)msg {
    UIWindow *win = self.view.window;
    [[win viewWithTag:9912] removeFromSuperview];
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectZero];
    l.tag = 9912;
    l.text = msg;
    l.numberOfLines = 0;
    l.textAlignment = NSTextAlignmentCenter;
    l.font = [UIFont systemFontOfSize:13];
    l.textColor = [UIColor whiteColor];
    l.backgroundColor = [UIColor colorWithWhite:0 alpha:0.82];
    l.layer.cornerRadius = 10;
    l.clipsToBounds = YES;
    CGFloat W = MIN(win.bounds.size.width - 60, 380);
    CGSize sz = [msg boundingRectWithSize:CGSizeMake(W - 28, 200)
                                   options:NSStringDrawingUsesLineFragmentOrigin
                                attributes:@{NSFontAttributeName: l.font}
                                   context:nil].size;
    l.frame = CGRectMake((win.bounds.size.width - W) / 2.0, (win.bounds.size.height - (sz.height + 24)) / 2.0, W, sz.height + 24);
    [win addSubview:l];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.2 animations:^{ l.alpha = 0; } completion:^(BOOL f){ [l removeFromSuperview]; }];
    });
}

@end



@implementation MTSortPanelController

- (instancetype)init {
    if ((self = [super init])) {
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
        self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    UIWindow *win = self.view.window ?: UIApplication.sharedApplication.keyWindow;
    CGFloat sw = win.bounds.size.width, sh = win.bounds.size.height;

    UIView *scrim = [[UIView alloc] initWithFrame:self.view.bounds];
    scrim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.5];
    scrim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [scrim addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(close)]];
    [self.view addSubview:scrim];

    CGFloat cw = MIN(320, sw - 48);
    CGFloat pad = 24, rowH = 52;
    CGFloat h = pad + 28 + 18 + 8 + rowH * 3 + 20 + 1 + rowH * 2 + 8 + 48 + 8;
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, cw, h)];
    card.center = CGPointMake(sw / 2.0, sh / 2.0);
    card.backgroundColor = [MTTheme panel];
    card.layer.cornerRadius = 28;
    card.clipsToBounds = YES;
    [self.view addSubview:card];

    CGFloat y = pad;
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(pad, y, cw - pad * 2, 28)];
    title.text = @"排序方式";
    title.font = [UIFont systemFontOfSize:22 weight:UIFontWeightMedium];
    title.textColor = [MTTheme text];
    [card addSubview:title];
    y += 28 + 4;

    UILabel *path = [[UILabel alloc] initWithFrame:CGRectMake(pad, y, cw - pad * 2, 16)];
    path.text = self.pane.currentDirectory;
    path.font = [UIFont systemFontOfSize:12];
    path.textColor = [MTTheme textDim];
    path.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [card addSubview:path];
    y += 18 + 8;

    self.optionButtons = [NSMutableArray array];
    NSArray *names = @[@"按名称", @"按大小", @"按日期"];
    for (NSInteger i = 0; i < 3; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(0, y, cw, rowH);
        [b setTitle:names[i] forState:UIControlStateNormal];
        b.tag = i;
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        b.contentEdgeInsets = UIEdgeInsetsMake(0, pad, 0, pad);
        b.titleLabel.font = [UIFont systemFontOfSize:16];
        [b setTitleColor:[MTTheme text] forState:UIControlStateNormal];
        [b addTarget:self action:@selector(optionTapped:) forControlEvents:UIControlEventTouchUpInside];
        [MTMaterialRipple enableOnButton:b style:2];
        [card addSubview:b];
        [self.optionButtons addObject:b];
        y += rowH;
    }
    y += 4;
    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(pad, y, cw - pad * 2, 1)];
    line.backgroundColor = [[MTTheme textDim] colorWithAlphaComponent:0.25];
    [card addSubview:line];
    y += 1 + 8;

    // 仅适用于这个文件夹
    UILabel *scopeL = [[UILabel alloc] initWithFrame:CGRectMake(pad, y, cw - pad * 2 - 60, rowH)];
    scopeL.text = @"排序仅适用于这个文件夹";
    scopeL.font = [UIFont systemFontOfSize:15];
    scopeL.textColor = [MTTheme text];
    scopeL.adjustsFontSizeToFitWidth = YES;
    scopeL.minimumScaleFactor = 0.8;
    [card addSubview:scopeL];
    self.scopeSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(cw - pad - 51, y + (rowH - 31) / 2.0, 51, 31)];
    self.scopeSwitch.on = [self.pane sortScopeFolder];
    [self.scopeSwitch addTarget:self action:@selector(scopeChanged:) forControlEvents:UIControlEventValueChanged];
    [card addSubview:self.scopeSwitch];
    y += rowH;

    // 倒序（状态跟随上面那个开关：关了看全局，开了看本文件夹）
    UILabel *descL = [[UILabel alloc] initWithFrame:CGRectMake(pad, y, cw - pad * 2 - 60, rowH)];
    descL.text = @"倒序";
    descL.font = [UIFont systemFontOfSize:15];
    descL.textColor = [MTTheme text];
    [card addSubview:descL];
    self.descSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(cw - pad - 51, y + (rowH - 31) / 2.0, 51, 31)];
    self.descSwitch.on = [self.pane sortDesc];
    [self.descSwitch addTarget:self action:@selector(descChanged:) forControlEvents:UIControlEventValueChanged];
    [card addSubview:self.descSwitch];
    y += rowH + 8;

    UIButton *done = [UIButton buttonWithType:UIButtonTypeSystem];
    done.frame = CGRectMake(cw - pad - 96, y, 96, 48);
    [done setTitle:@"完成" forState:UIControlStateNormal];
    done.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    [done setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    [done addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [MTMaterialRipple enableOnButton:done style:2];
    [card addSubview:done];

    // 排序模式：0=名称 1=大小 2=修改时间
    [self refreshOptions];
}

- (void)refreshOptions {
    NSInteger mode = self.pane.sortMode;
    for (UIButton *b in self.optionButtons) {
        BOOL on = (b.tag == mode);
        [b setTitleColor:on ? [MTTheme accent] : [MTTheme text] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:16 weight:(on ? UIFontWeightMedium : UIFontWeightRegular)];
        NSString *name = @[@"按名称", @"按大小", @"按日期"][b.tag];
        [b setTitle:(on ? [NSString stringWithFormat:@"✓  %@", name] : [NSString stringWithFormat:@"      %@", name])
           forState:UIControlStateNormal];
    }
    self.descSwitch.on = [self.pane sortDesc];
}

- (void)optionTapped:(UIButton *)b {
    [self.pane setSortMode:b.tag];
    [self refreshOptions];
}

- (void)scopeChanged:(UISwitch *)sw {
    // 切换作用域后，倒序开关显示新作用域下的值（这就是「倒序状态受它影响」）
    [self.pane setSortScopeFolder:sw.isOn];
    [self refreshOptions];
}

- (void)descChanged:(UISwitch *)sw {
    [self.pane setSortDesc:sw.isOn];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
