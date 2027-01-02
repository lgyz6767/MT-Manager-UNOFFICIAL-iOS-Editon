#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import "MTSideFeatures.h"
#import "MTFileItem.h"
#import "MTTheme.h"
#import "MTJBPath.h"
#import <sys/wait.h>
#import <unistd.h>
#import "MTFileVectorIcon.h"
#import "MTAlertCenter.h"
#import "MTExtV2.h"
#import "MTTerminalController.h"
#import "MTWQAccess.h"
#import "MTHotd0g.h"

// 一个朴素的可选中文本查看页（hotd0g 诊断输出用）
@interface MTDiagTextSheet : UIViewController
@property (nonatomic, copy) NSString *bodyText;
@end


// ---------- Activity 记录（跨页面共享） ----------
void MTActivityLog(NSString *action, NSString *path) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSMutableArray *log = [[ud arrayForKey:@"mt_activity_log"] mutableCopy] ?: [NSMutableArray array];
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.dateFormat = @"HH:mm:ss";
    NSString *line = [NSString stringWithFormat:@"%@  %@  %@", [f stringFromDate:[NSDate date]], action, path ?: @""];
    [log insertObject:line atIndex:0];
    while (log.count > 30) [log removeLastObject];
    [ud setObject:log forKey:@"mt_activity_log"];
    [ud synchronize];
}



#pragma mark - 极简 ZIP（store 模式，不依赖外部 zip 命令）
static NSString *MTSizeText(unsigned long long b) {
    if (b >= 1073741824ULL) return [NSString stringWithFormat:@"%.2fG", b / 1073741824.0];
    if (b >= 1048576ULL)    return [NSString stringWithFormat:@"%.2fM", b / 1048576.0];
    if (b >= 1024ULL)       return [NSString stringWithFormat:@"%.1fK", b / 1024.0];
    return [NSString stringWithFormat:@"%lluB", b];
}
static unsigned long long MTDirSize(NSString *path) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSDirectoryEnumerator *e = [fm enumeratorAtPath:path];
    unsigned long long total = 0; NSString *f;
    while ((f = [e nextObject])) {
        NSDictionary *at = [fm attributesOfItemAtPath:[path stringByAppendingPathComponent:f] error:NULL];
        total += [at[NSFileSize] unsignedLongLongValue];
    }
    return total;
}

#import <sys/sysctl.h>
#import <signal.h>
extern int proc_pidpath(int pid, void *buffer, uint32_t buffersize);   // iOS 无 libproc.h，符号在 libSystem

static pid_t MTPidForAppPath(NSString *appPath) {
    if (!appPath.length) return -1;
    int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0};
    size_t size = 0;
    if (sysctl(mib, 4, NULL, &size, NULL, 0) != 0 || size == 0) return -1;
    struct kinfo_proc *ps = malloc(size);
    if (!ps) return -1;
    if (sysctl(mib, 4, ps, &size, NULL, 0) != 0) { free(ps); return -1; }
    int n = (int)(size / sizeof(struct kinfo_proc));
    pid_t found = -1;
    for (int i = 0; i < n; i++) {
        char path[4096];
        if (proc_pidpath(ps[i].kp_proc.p_pid, path, sizeof(path)) <= 0) continue;
        NSString *p = [NSString stringWithUTF8String:path];
        if (p.length && ([p hasPrefix:appPath] || [p containsString:appPath.lastPathComponent])) {
            found = ps[i].kp_proc.p_pid;
            break;
        }
    }
    free(ps);
    return found;
}

static void MTWriteU16(FILE *f, uint16_t v) { fwrite(&v, 2, 1, f); }
static void MTWriteU32(FILE *f, uint32_t v) { fwrite(&v, 4, 1, f); }

static unsigned int MTCRC32Update(unsigned int crc, const unsigned char *buf, size_t len) {
    static unsigned int table[256]; static int once = 0;
    if (!once) { for (int i = 0; i < 256; i++) { unsigned int c = (unsigned int)i; for (int k = 0; k < 8; k++) c = (c & 1) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1); table[i] = c; } once = 1; }
    for (size_t i = 0; i < len; i++) crc = table[(crc ^ buf[i]) & 0xFF] ^ (crc >> 8);
    return crc;
}
// 把 app 目录打成 IPA（Payload/<name>.app/...），流式 store，不依赖外部 zip
static BOOL MTWriteIPAArchive(NSString *appDir, NSString *zipPath) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *rootName = [@"Payload" stringByAppendingPathComponent:appDir.lastPathComponent];
    NSMutableArray *rel = [NSMutableArray array];
    NSDirectoryEnumerator *e = [fm enumeratorAtPath:appDir];
    NSString *f; BOOL isDir = NO;
    while ((f = [e nextObject])) {
        if ([fm fileExistsAtPath:[appDir stringByAppendingPathComponent:f] isDirectory:&isDir] && isDir) continue;
        [rel addObject:f];
    }
    FILE *out = fopen(zipPath.UTF8String, "wb");
    if (!out) return NO;
    NSMutableArray *entries = [NSMutableArray array];
    uint32_t offset = 0;
    unsigned char buf[65536];
    for (NSString *r in rel) {
        NSString *full = [appDir stringByAppendingPathComponent:r];
        FILE *in = fopen(full.UTF8String, "rb");
        if (!in) continue;
        unsigned int crc = 0xFFFFFFFFu; uint32_t size = 0;
        size_t n;
        while ((n = fread(buf, 1, sizeof buf, in)) > 0) { crc = MTCRC32Update(crc, buf, n); size += (uint32_t)n; }
        fclose(in);
        uint32_t fcrc = crc ^ 0xFFFFFFFFu;
        NSString *name = [rootName stringByAppendingPathComponent:r];
        NSData *nameData = [name dataUsingEncoding:NSUTF8StringEncoding];
        MTWriteU32(out, 0x04034b50); MTWriteU16(out, 20); MTWriteU16(out, 0x0800);
        MTWriteU16(out, 0); MTWriteU16(out, 0); MTWriteU16(out, 0x21);
        MTWriteU32(out, fcrc); MTWriteU32(out, size); MTWriteU32(out, size);
        MTWriteU16(out, (uint16_t)nameData.length); MTWriteU16(out, 0);
        fwrite(nameData.bytes, 1, nameData.length, out);
        in = fopen(full.UTF8String, "rb");
        if (!in) { fclose(out); return NO; }
        while ((n = fread(buf, 1, sizeof buf, in)) > 0) fwrite(buf, 1, n, out);
        fclose(in);
        [entries addObject:@[nameData, @(fcrc), @(size), @(offset)]];
        offset += 30 + (uint32_t)nameData.length + size;
    }
    uint32_t cdStart = offset, cdSize = 0;
    for (NSArray *en in entries) {
        NSData *nameData = en[0];
        MTWriteU32(out, 0x02014b50); MTWriteU16(out, 0x031E); MTWriteU16(out, 20);
        MTWriteU16(out, 0x0800); MTWriteU16(out, 0);
        MTWriteU16(out, 0); MTWriteU16(out, 0x21);
        MTWriteU32(out, [en[1] unsignedIntValue]);
        MTWriteU32(out, [en[2] unsignedIntValue]); MTWriteU32(out, [en[2] unsignedIntValue]);
        MTWriteU16(out, (uint16_t)nameData.length); MTWriteU16(out, 0); MTWriteU16(out, 0);
        MTWriteU16(out, 0); MTWriteU16(out, 0); MTWriteU32(out, 0);
        MTWriteU32(out, [en[3] unsignedIntValue]);
        fwrite(nameData.bytes, 1, nameData.length, out);
        cdSize += 46 + (uint32_t)nameData.length;
    }
    MTWriteU32(out, 0x06054b50); MTWriteU16(out, 0); MTWriteU16(out, 0);
    MTWriteU16(out, (uint16_t)entries.count); MTWriteU16(out, (uint16_t)entries.count);
    MTWriteU32(out, cdSize); MTWriteU32(out, cdStart); MTWriteU16(out, 0);
    fclose(out);
    return YES;
}

@interface MTInstalledAppsVC () <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate, UIDocumentPickerDelegate>
@end
@implementation MTInstalledAppsVC {
    NSInteger _tab;
    BOOL _searchShown;
    UIView *_topBar;
    UIView *_tabBar;
    UIView *_tabIndicator;
    UIButton *_tabUserBtn;
    UIButton *_tabSysBtn;
    UITableView *_tv;
    UISearchBar *_search;
    NSArray *_userApps;
    NSArray *_systemApps;
    NSArray *_apps;
}

#pragma mark - 界面
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"已安装应用";
    self.view.backgroundColor = [MTTheme bg];
    [self layoutChrome];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{ [self reloadApps]; });
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // 本页自带顶栏，隐藏导航控制器的默认导航栏，避免两排顶栏
    self.navigationController.navigationBarHidden = YES;
}

- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    [self layoutChrome];
}

- (void)layoutChrome {
    CGFloat w = self.view.bounds.size.width, h = self.view.bounds.size.height;
    CGFloat safeTop = 0;
    if (@available(iOS 11.0, *)) safeTop = self.view.safeAreaInsets.top;
    if (safeTop <= 0) safeTop = 20;

    if (!_topBar) {
        _topBar = [[UIView alloc] initWithFrame:CGRectZero];
        _topBar.backgroundColor = [MTTheme topBarColor];
        [self.view addSubview:_topBar];

        UIButton *exit = [UIButton buttonWithType:UIButtonTypeSystem];
        exit.tag = 7001;
        exit.backgroundColor = [MTTheme cell];
        exit.layer.cornerRadius = 18;
        exit.clipsToBounds = YES;
        [exit setTitle:@"退出" forState:UIControlStateNormal];
        [exit setTitleColor:[MTTheme text] forState:UIControlStateNormal];
        exit.titleLabel.font = [UIFont systemFontOfSize:15];
        [exit addTarget:self action:@selector(exitTapped) forControlEvents:UIControlEventTouchUpInside];
        [_topBar addSubview:exit];

        UILabel *title = [[UILabel alloc] initWithFrame:CGRectZero];
        title.tag = 7002;
        title.text = @"已安装应用";
        title.textAlignment = NSTextAlignmentCenter;
        title.font = [UIFont boldSystemFontOfSize:17];
        title.textColor = [MTTheme text];
        [_topBar addSubview:title];

        UIButton *searchBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        searchBtn.tag = 7003;
        [searchBtn setImage:[UIImage systemImageNamed:@"magnifyingglass"] forState:UIControlStateNormal];
        searchBtn.tintColor = [MTTheme text];
        [searchBtn addTarget:self action:@selector(toggleSearch) forControlEvents:UIControlEventTouchUpInside];
        [_topBar addSubview:searchBtn];

        UIButton *moreBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        moreBtn.tag = 7004;
        [moreBtn setImage:[UIImage systemImageNamed:@"ellipsis"] forState:UIControlStateNormal];
        moreBtn.tintColor = [MTTheme text];
        [moreBtn addTarget:self action:@selector(topMoreTapped) forControlEvents:UIControlEventTouchUpInside];
        [_topBar addSubview:moreBtn];

        _tabBar = [[UIView alloc] initWithFrame:CGRectZero];
        _tabBar.backgroundColor = [MTTheme bg];
        [self.view addSubview:_tabBar];

        _tabUserBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [_tabUserBtn setTitle:@"用户应用" forState:UIControlStateNormal];
        [_tabUserBtn addTarget:self action:@selector(tabTapped:) forControlEvents:UIControlEventTouchUpInside];
        _tabUserBtn.tag = 7101;
        [_tabBar addSubview:_tabUserBtn];

        _tabSysBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [_tabSysBtn setTitle:@"系统应用" forState:UIControlStateNormal];
        [_tabSysBtn addTarget:self action:@selector(tabTapped:) forControlEvents:UIControlEventTouchUpInside];
        _tabSysBtn.tag = 7102;
        [_tabBar addSubview:_tabSysBtn];

        _tabIndicator = [[UIView alloc] initWithFrame:CGRectZero];
        _tabIndicator.backgroundColor = [UIColor colorWithRed:0.30 green:0.60 blue:1.0 alpha:1.0];
        [_tabBar addSubview:_tabIndicator];

        UIView *tabLine = [[UIView alloc] initWithFrame:CGRectZero];
        tabLine.tag = 7103;
        tabLine.backgroundColor = [MTTheme listDividerColor];
        [_tabBar addSubview:tabLine];

        _search = [[UISearchBar alloc] initWithFrame:CGRectZero];
        _search.searchBarStyle = UISearchBarStyleMinimal;
        _search.placeholder = @"搜索名称或 Bundle ID";
        _search.delegate = self;
        _search.tintColor = [MTTheme accent];
        _search.hidden = YES;
        [self.view addSubview:_search];

        _tv = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _tv.backgroundColor = [MTTheme bg];
        _tv.separatorStyle = UITableViewCellSeparatorStyleNone;
        _tv.rowHeight = 92;
        _tv.dataSource = self;
        _tv.delegate = self;
        [self.view addSubview:_tv];

        UILabel *hint = [[UILabel alloc] initWithFrame:CGRectZero];
        hint.tag = 7711;
        hint.text = @"正在扫描已安装应用…";
        hint.textAlignment = NSTextAlignmentCenter;
        hint.font = [UIFont systemFontOfSize:13];
        hint.textColor = [MTTheme textDim];
        [self.view addSubview:hint];
    }

    CGFloat barH = safeTop + 48;
    _topBar.frame = CGRectMake(0, 0, w, barH);
    [_topBar viewWithTag:7001].frame = CGRectMake(16, safeTop + 6, 76, 36);
    [_topBar viewWithTag:7002].frame = CGRectMake(100, safeTop, w - 200, 48);
    [_topBar viewWithTag:7003].frame = CGRectMake(w - 84, safeTop + 6, 40, 36);
    [_topBar viewWithTag:7004].frame = CGRectMake(w - 44, safeTop + 6, 40, 36);

    CGFloat tabY = barH;
    _tabBar.frame = CGRectMake(0, tabY, w, 44);
    _tabUserBtn.frame = CGRectMake(0, 0, w / 2.0, 44);
    _tabSysBtn.frame = CGRectMake(w / 2.0, 0, w / 2.0, 44);
    [_tabBar viewWithTag:7103].frame = CGRectMake(0, 43.5, w, 0.5);
    for (UIButton *b in @[_tabUserBtn, _tabSysBtn]) {
        BOOL on = (b.tag == 7101) ? (_tab == 0) : (_tab == 1);
        [b setTitleColor:(on ? [MTTheme text] : [MTTheme textDim]) forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:15 weight:(on ? UIFontWeightSemibold : UIFontWeightRegular)];
    }
    UIButton *sel = (_tab == 0) ? _tabUserBtn : _tabSysBtn;
    CGFloat textW = [sel.titleLabel sizeThatFits:CGSizeMake(200, 40)].width;
    _tabIndicator.frame = CGRectMake(CGRectGetMidX(sel.frame) - (textW + 16) / 2.0, 40, textW + 16, 2.5);

    CGFloat y = CGRectGetMaxY(_tabBar.frame);
    if (_searchShown) {
        _search.frame = CGRectMake(0, y, w, 44);
        y += 44;
    }
    _search.hidden = !_searchShown;
    _tv.frame = CGRectMake(0, y, w, h - y);
    UILabel *hint = [self.view viewWithTag:7711];
    hint.frame = CGRectMake(0, y + 50, w, 24);
}

- (void)exitTapped {
    if (self.navigationController && self.navigationController.viewControllers.count > 1) {
        [self.navigationController popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

- (void)toggleSearch {
    _searchShown = !_searchShown;
    [self layoutChrome];
    if (_searchShown) [_search becomeFirstResponder]; else [_search resignFirstResponder];
}

- (void)topMoreTapped {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"已安装应用" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"hotd0g 诊断" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self showHotd0gDiag]; }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"选择 hotd0g 授权文件夹" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self pickHotd0gCarrier]; }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"刷新列表" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self reloadApps]; }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"用户应用" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { _tab = 0; [self tabChanged]; }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"系统应用" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { _tab = 1; [self tabChanged]; }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    ac.popoverPresentationController.sourceView = _topBar;
    ac.popoverPresentationController.sourceRect = [_topBar viewWithTag:7004].frame;
    [self presentViewController:ac animated:YES completion:nil];
}

// iOS 18+ 起 hotter 的 Photos/LocalStorage 路线需要 FileProvider carrier：
// 自动只能找到 iCloud Drive，没有的话就让用户挑一个「我的 iPhone」下的文件夹当 carrier
- (void)pickHotd0gCarrier {
    UIDocumentPickerViewController *p =
        [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.folder"]
                                                               inMode:UIDocumentPickerModeOpen];
    p.delegate = self;
    p.allowsMultipleSelection = NO;
    [self presentViewController:p animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) return;
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSError *err = nil;
    NSData *bm = [url bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:&err];
    if (scoped) [url stopAccessingSecurityScopedResource];
    if (!bm.length) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"授权失败"
                                                                    message:err.localizedDescription ?: @"这个文件夹拿不到书签"
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
        return;
    }
    [[NSUserDefaults standardUserDefaults] setObject:bm forKey:@"mt_hd_carrier"];
    MTHotdSetCarrierBookmark(bm);
    UIAlertController *ok = [UIAlertController alertControllerWithTitle:@"已设置授权文件夹"
                                                                 message:[NSString stringWithFormat:@"%@\n\n已作为 hotd0g 的 carrier 保存，重新进一次目录就会用上。", url.lastPathComponent]
                                                          preferredStyle:UIAlertControllerStyleAlert];
    [ok addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ok animated:YES completion:nil];
}

- (void)showHotd0gDiag {
    // XPC 可能卡住，别在主线程序列上跑
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *txt = MTHotdSelftest();
        // 同时落一份到沙盒，方便用文件共享/爱思取
        NSString *p = [NSTemporaryDirectory() stringByAppendingPathComponent:@"hotd0g-diag.txt"];
        [txt writeToFile:p atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        dispatch_async(dispatch_get_main_queue(), ^{
            MTDiagTextSheet *vc = [MTDiagTextSheet new];
            vc.bodyText = txt;
            vc.modalPresentationStyle = UIModalPresentationFullScreen;
            [self presentViewController:vc animated:YES completion:nil];
        });
    });
}

- (void)tabTapped:(UIButton *)b {
    _tab = (b.tag == 7101) ? 0 : 1;
    [self tabChanged];
}

- (void)tabChanged {
    [self reloadApps];
    [self layoutChrome];
}

#pragma mark - 扫描
- (NSDictionary *)appInfoAtPath:(NSString *)appDir {
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[appDir stringByAppendingPathComponent:@"Info.plist"]];
    if (!info) return nil;
    NSString *bid = info[@"CFBundleIdentifier"] ?: appDir.lastPathComponent;
    NSString *name = info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"] ?: appDir.lastPathComponent.stringByDeletingPathExtension;
    NSString *ver = info[@"CFBundleShortVersionString"] ?: @"";
    NSString *build = info[@"CFBundleVersion"] ?: @"";
    NSString *minOS = info[@"MinimumOSVersion"] ?: @"-";
    NSString *dtsdk = info[@"DTSDKName"] ?: info[@"DTPlatformVersion"] ?: @"-";
    NSString *exec = info[@"CFBundleExecutable"] ?: appDir.lastPathComponent.stringByDeletingPathExtension;
    NSString *execPath = [appDir stringByAppendingPathComponent:exec];
    unsigned long long esz = [[NSFileManager.defaultManager attributesOfItemAtPath:execPath error:NULL][NSFileSize] unsignedLongLongValue];
    NSDictionary *at = [NSFileManager.defaultManager attributesOfItemAtPath:appDir error:NULL];
    NSDate *created = at[NSFileCreationDate] ?: at[NSFileModificationDate];
    NSDate *modified = at[NSFileModificationDate];
    BOOL signedOK = [[NSFileManager defaultManager] fileExistsAtPath:[appDir stringByAppendingPathComponent:@"_CodeSignature/CodeResources"]];
    NSString *verText = build.length ? [NSString stringWithFormat:@"%@.%@", ver, build] : ver;
    return @{@"name": name, @"id": bid, @"path": appDir, @"version": verText ?: @"-",
             @"minOS": minOS, @"sdk": dtsdk, @"size": @(esz), @"created": created ?: [NSDate date],
             @"modified": modified ?: [NSDate date], @"signed": signedOK ? @"ad-hoc (已签名)" : @"未签名",
             @"data": @"", @"system": @([appDir hasPrefix:@"/Applications/"]),
             @"exec": exec};
}
- (void)collectInto:(NSMutableArray *)arr seen:(NSMutableSet *)seen root:(NSString *)root nested:(BOOL)nested {
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *d in [fm contentsOfDirectoryAtPath:root error:NULL] ?: @[]) {
        NSString *p = [root stringByAppendingPathComponent:d];
        if (nested) {
            for (NSString *s in [fm contentsOfDirectoryAtPath:p error:NULL] ?: @[]) {
                if (![s.pathExtension isEqualToString:@"app"]) continue;
                NSString *ap = [p stringByAppendingPathComponent:s];
                NSDictionary *a = [self appInfoAtPath:ap];
                if (a && ![seen containsObject:a[@"id"]]) { [seen addObject:a[@"id"]]; [arr addObject:a]; }
            }
        } else if ([d.pathExtension isEqualToString:@"app"]) {
            NSDictionary *a = [self appInfoAtPath:p];
            if (a && ![seen containsObject:a[@"id"]]) { [seen addObject:a[@"id"]]; [arr addObject:a]; }
        }
    }
}
- (void)reloadApps {
    // worse_query 下必须先把这几个根目录的沙盒扩展拿到手，否则 readdir 一律返回空，
    // 列表就会是「已安装应用为空」。越狱 / 无漏洞构建里 MTWQAvailable 为 NO，这里直接跳过。
    MTWQGrantRoots();   // 含 App Group 容器，越狱构建里是空实现

    NSMutableArray *user = [NSMutableArray array], *sys = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    [self collectInto:user seen:seen root:@"/var/containers/Bundle/Application" nested:YES];   // App Store / TrollStore
    [self collectInto:user seen:seen root:MTJBPath(@"Applications") nested:NO];                 // 越狱应用
    [self collectInto:sys seen:seen root:@"/Applications" nested:NO];                          // 系统应用

    // 目录扫不到（hotd0g 只覆盖 /var/mobile/Containers，够不到 Bundle 目录）时，
    // 改走 LaunchServices 的元数据，至少把列表补齐
    if (user.count == 0) {
        user = [[self appsFromLaunchServices] mutableCopy] ?: [NSMutableArray array];
    }

    // 用数据容器目录里的元数据补上每个 App 的沙盒路径（原来恒为空）
    NSDictionary *dataMap = [self dataContainerMap];
    if (dataMap.count) {
        NSArray *(^fill)(NSArray *) = ^NSArray *(NSArray *arr) {
            NSMutableArray *out = [NSMutableArray arrayWithCapacity:arr.count];
            for (NSDictionary *a in arr) {
                NSMutableDictionary *m = [a mutableCopy];
                if (![m[@"data"] length]) {
                    NSString *d = dataMap[m[@"id"]];
                    if (d.length) m[@"data"] = d;
                }
                [out addObject:m];
            }
            return out;
        };
        user = [fill(user) mutableCopy];
        sys = [fill(sys) mutableCopy];
    }
    NSComparator cmp = ^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"name"] localizedStandardCompare:b[@"name"]];
    };
    _userApps = [user sortedArrayUsingComparator:cmp];
    _systemApps = [sys sortedArrayUsingComparator:cmp];
    NSString *q = _search.text;
    if (q.length) {
        NSPredicate *p = [NSPredicate predicateWithFormat:@"name CONTAINS[cd] %@ OR id CONTAINS[cd] %@", q, q];
        _userApps = [_userApps filteredArrayUsingPredicate:p];
        _systemApps = [_systemApps filteredArrayUsingPredicate:p];
    }
    _apps = (_tab == 0) ? _userApps : _systemApps;
    dispatch_async(dispatch_get_main_queue(), ^{
        UILabel *hint = (UILabel *)[self.view viewWithTag:7711];
        if (_apps.count == 0 && hint) {
            hint.text = MTWQStatusText();      // 扫不到就把原因写清楚，别留空白页
            hint.numberOfLines = 0;
            hint.hidden = NO;
            // 状态可能是两三行，固定 24pt 高度会把后面的原因裁掉
            CGFloat w = self.view.bounds.size.width - 48;
            CGSize fit = [hint sizeThatFits:CGSizeMake(w, CGRectGetHeight(self.view.bounds))];
            hint.frame = CGRectMake(24, CGRectGetMinY(hint.frame), w, MAX(fit.height, 24));
        } else {
            [hint removeFromSuperview];
        }
        [_tv reloadData];
    });
}

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
// 兜底枚举：只看元数据，不碰文件系统
- (NSArray<NSDictionary *> *)appsFromLaunchServices {
    Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
    if (!wsCls) return @[];
    id ws = [wsCls performSelector:NSSelectorFromString(@"defaultWorkspace")];
    SEL allSel = NSSelectorFromString(@"allInstalledApplications");
    if (![ws respondsToSelector:allSel]) return @[];
    NSArray *proxies = [ws performSelector:allSel];
    if (![proxies isKindOfClass:NSArray.class]) return @[];

    NSMutableArray *out = [NSMutableArray array];
    for (id p in proxies) {
        @try {
            NSString *bid = nil;
            SEL idSel = NSSelectorFromString(@"applicationIdentifier");
            if ([p respondsToSelector:idSel]) bid = [p performSelector:idSel];
            if (!bid.length) {
                SEL bSel = NSSelectorFromString(@"bundleIdentifier");
                if ([p respondsToSelector:bSel]) bid = [p performSelector:bSel];
            }
            if (!bid.length) continue;

            NSString *name = nil;
            SEL nSel = NSSelectorFromString(@"localizedName");
            if ([p respondsToSelector:nSel]) name = [p performSelector:nSel];
            if (!name.length) name = bid;

            NSString *ver = @"-";
            SEL vSel = NSSelectorFromString(@"shortVersionString");
            if ([p respondsToSelector:vSel]) ver = [p performSelector:vSel] ?: @"-";

            NSString *bundlePath = @"";
            SEL uSel = NSSelectorFromString(@"bundleURL");
            id u = [p respondsToSelector:uSel] ? [p performSelector:uSel] : nil;
            if ([u isKindOfClass:[NSURL class]]) bundlePath = ((NSURL *)u).path ?: @"";

            NSString *dataPath = @"";
            SEL dSel = NSSelectorFromString(@"dataContainerURL");
            id d = [p respondsToSelector:dSel] ? [p performSelector:dSel] : nil;
            if ([d isKindOfClass:[NSURL class]]) dataPath = ((NSURL *)d).path ?: @"";

            [out addObject:@{@"name": name, @"id": bid, @"path": bundlePath,
                             @"version": ver, @"minOS": @"-", @"sdk": @"-",
                             @"size": @0, @"created": [NSDate date], @"modified": [NSDate date],
                             @"signed": @"-", @"data": dataPath,
                             @"system": @([bundlePath hasPrefix:@"/Applications/"]),
                             @"exec": @""}];
        } @catch (NSException *ex) {
            continue;
        }
    }
    return out;
}
#pragma clang diagnostic pop

// /var/mobile/Containers/Data/Application/<uuid>/.com.apple.mobile_container_manager.metadata.plist
// 里的 MCMMetadataIdentifier 就是 Bundle ID，比 LSApplicationWorkspace 可靠
- (NSDictionary *)dataContainerMap {
    NSString *root = @"/var/mobile/Containers/Data/Application";
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableDictionary *map = [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *dirs = [NSMutableArray array];
    for (NSString *uuid in [fm contentsOfDirectoryAtPath:root error:NULL] ?: @[])
        [dirs addObject:[root stringByAppendingPathComponent:uuid]];
    // iOS 26/27 worse_query 列不出容器父目录 → 用 LaunchServices 给出的具体容器路径
    if (!dirs.count) [dirs addObjectsFromArray:MTWQContainerChildren(root) ?: @[]];
    for (NSString *dir in dirs) {
        NSString *meta = [dir stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"];
        NSDictionary *m = [NSDictionary dictionaryWithContentsOfFile:meta];
        if (!m && MTWQGrant(dir)) m = [NSDictionary dictionaryWithContentsOfFile:meta];
        NSString *bid = m[@"MCMMetadataIdentifier"];
        if ([bid isKindOfClass:NSString.class] && bid.length) map[bid] = dir;
    }
    return map;
}
- (void)searchBar:(UISearchBar *)s textDidChange:(NSString *)t { [self reloadApps]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)s { [s resignFirstResponder]; }

#pragma mark - 列表
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return _apps.count; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"app.cell"];
    if (!c) c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"app.cell"];
    c.backgroundColor = [MTTheme cell];
    c.selectionStyle = UITableViewCellSelectionStyleNone;
    for (UIView *v in c.contentView.subviews) [v removeFromSuperview];

    NSDictionary *a = _apps[ip.row];
    c.backgroundColor = [MTTheme bg];
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(12, 6, t.bounds.size.width - 24, 80)];
    card.backgroundColor = [MTTheme cell];
    card.layer.cornerRadius = 10;
    card.clipsToBounds = YES;
    [c.contentView addSubview:card];

    UIImageView *icon = [[UIImageView alloc] initWithFrame:CGRectMake(12, 12, 44, 44)];
    icon.layer.cornerRadius = 9; icon.clipsToBounds = YES;
    icon.backgroundColor = [MTTheme panel];
    UIImage *im = [MTInstalledAppsVC iconForApp:a[@"path"]];
    icon.image = im;
    if (!im) { icon.image = [UIImage systemImageNamed:@"app"]; icon.tintColor = [MTTheme textDim]; }
    [card addSubview:icon];

    UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(68, 11, card.bounds.size.width - 80, 22)];
    name.text = a[@"name"]; name.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    name.textColor = [MTTheme text]; [card addSubview:name];

    UILabel *meta = [[UILabel alloc] initWithFrame:CGRectMake(68, 33, card.bounds.size.width - 80, 18)];
    meta.text = [NSString stringWithFormat:@"%@   %@", a[@"version"], MTSizeText([a[@"size"] unsignedLongLongValue])];
    meta.font = [UIFont systemFontOfSize:12.5]; meta.textColor = [MTTheme textDim];
    [card addSubview:meta];

    UILabel *bid = [[UILabel alloc] initWithFrame:CGRectMake(68, 52, card.bounds.size.width - 80, 18)];
    bid.text = a[@"id"]; bid.font = [UIFont systemFontOfSize:12]; bid.textColor = [MTTheme textDim];
    bid.alpha = 0.75; [card addSubview:bid];
    return c;
}
+ (UIImage *)iconForApp:(NSString *)appDir {
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[appDir stringByAppendingPathComponent:@"Info.plist"]];
    NSArray *files = nil;
    NSDictionary *icons = info[@"CFBundleIcons"];
    if ([icons isKindOfClass:[NSDictionary class]]) {
        NSDictionary *prim = icons[@"CFBundlePrimaryIcon"];
        if ([prim isKindOfClass:[NSDictionary class]]) files = prim[@"CFBundleIconFiles"];
    }
    if (![files isKindOfClass:[NSArray class]]) {
        NSString *n = info[@"CFBundleIconFile"];
        files = n ? @[n] : @[@"AppIcon60x60", @"Icon60x60", @"Icon"];
    }
    for (NSString *f in [files reverseObjectEnumerator]) {
        NSString *base = [appDir stringByAppendingPathComponent:f];
        for (NSString *q in @[[base stringByAppendingString:@"@3x.png"], [base stringByAppendingString:@"@2x.png"],
                              [base stringByAppendingString:@".png"], base]) {
            if ([[NSFileManager defaultManager] fileExistsAtPath:q]) {
                UIImage *i = [UIImage imageWithContentsOfFile:q];
                if (i) return i;
            }
        }
    }
    return nil;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [self showAppDetail:_apps[ip.row]];
}

#pragma mark - 详情面板
- (void)showAppDetail:(NSDictionary *)a {
    UIWindow *win = self.view.window;
    UIView *mask = [[UIView alloc] initWithFrame:win.bounds];
    mask.tag = 9908;
    mask.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissDetail:)];
    [mask addGestureRecognizer:tap];

    CGFloat W = win.bounds.size.width * 0.9;
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 0)];
    card.backgroundColor = ([MTTheme mode] == MTThemeModeMT ? [UIColor colorWithWhite:0.255 alpha:1.0] : [MTTheme panel]);
    card.layer.cornerRadius = [MTTheme panelRadius]; card.clipsToBounds = YES;
    card.tag = 8801;

    UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(16, 16, 56, 56)];
    iv.layer.cornerRadius = 12; iv.clipsToBounds = YES;
    iv.image = [MTInstalledAppsVC iconForApp:a[@"path"]];
    iv.backgroundColor = [MTTheme cell];
    [card addSubview:iv];

    UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(84, 22, W - 100, 22)];
    name.text = a[@"name"]; name.font = [UIFont boldSystemFontOfSize:17]; name.textColor = [MTTheme text];
    [card addSubview:name];
    UILabel *ver = [[UILabel alloc] initWithFrame:CGRectMake(84, 46, W - 100, 18)];
    ver.text = a[@"version"]; ver.font = [UIFont systemFontOfSize:13]; ver.textColor = [MTTheme textDim];
    [card addSubview:ver];

    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    NSArray *rows = @[
        @[@"包名", a[@"id"] ?: @"-"],
        @[@"版本号", a[@"version"] ?: @"-"],
        @[@"安装包大小", MTSizeText(MTDirSize(a[@"path"]))],
        @[@"签名状态", a[@"signed"] ?: @"-"],
        @[@"加固状态", @"未检测到加固"],
        @[@"编译 SDK", a[@"sdk"] ?: @"-"],
        @[@"最低系统", [NSString stringWithFormat:@"iOS %@", a[@"minOS"] ?: @"-"]],
        @[@"数据目录 1", [MTInstalledAppsVC dataContainerForBundleID:a[@"id"]] ?: @"-"],
        @[@"应用路径", a[@"path"] ?: @"-"],
        @[@"首次安装", [df stringFromDate:(a[@"created"] ?: [NSDate date])]],
        @[@"最后更新", [df stringFromDate:(a[@"modified"] ?: [NSDate date])]],
        @[@"UID", @"-"],
    ];
    CGFloat y = 84;
    for (NSArray *r in rows) {
        UILabel *k = [[UILabel alloc] initWithFrame:CGRectMake(16, y, 96, 20)];
        k.text = r[0]; k.font = [UIFont systemFontOfSize:13]; k.textColor = [MTTheme textDim];
        [card addSubview:k];
        BOOL pathRow = [r[0] hasPrefix:@"数据目录"] || [r[0] isEqualToString:@"应用路径"];
        UIButton *v = [UIButton buttonWithType:UIButtonTypeSystem];
        v.frame = CGRectMake(112, y - 2, W - 128, 24);
        v.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        v.titleLabel.font = [UIFont systemFontOfSize:13];
        v.titleLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [v setTitle:r[1] forState:UIControlStateNormal];
        [v setTitleColor:[MTTheme text] forState:UIControlStateNormal];   // 所有值同色，不再深浅不一
        if (pathRow && [r[1] hasPrefix:@"/"]) {
            v.accessibilityIdentifier = r[1];
            [v addTarget:self action:@selector(pathRowTapped:) forControlEvents:UIControlEventTouchUpInside];
        } else {
            v.accessibilityLabel = r[1];
            [v addTarget:self action:@selector(copyValue:) forControlEvents:UIControlEventTouchUpInside];
        }
        [card addSubview:v];
        y += 26;
    }
    y += 8;
    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0, y, W, 0.5)];
    line.backgroundColor = [MTTheme listDividerColor]; [card addSubview:line];
    y += 1;

    UIButton *more = [UIButton buttonWithType:UIButtonTypeSystem];
    more.frame = CGRectMake(10, y + 4, W/2 - 16, 40);
    more.backgroundColor = [UIColor clearColor];
    [more setTitle:@"更多" forState:UIControlStateNormal];
    [more setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    [more addTarget:self action:@selector(detailMore:) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:more];
    UIButton *extract = [UIButton buttonWithType:UIButtonTypeSystem];
    extract.frame = CGRectMake(W/2 + 6, y + 4, W/2 - 16, 40);
    extract.backgroundColor = [UIColor clearColor];
    [extract setTitle:@"提取安装包" forState:UIControlStateNormal];
    [extract setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    extract.accessibilityIdentifier = a[@"path"];
    [extract addTarget:self action:@selector(detailExtract:) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:extract];
    y += 48;

    card.frame = CGRectMake((win.bounds.size.width - W)/2.0, (win.bounds.size.height - y)/2.0, W, y);
    [mask addSubview:card];
    [win addSubview:mask];
}

- (void)dismissDetail:(UITapGestureRecognizer *)g {
    UIView *mask = g.view;
    [UIView animateWithDuration:0.18 animations:^{ mask.alpha = 0; } completion:^(BOOL f){ [mask removeFromSuperview]; }];
}
- (void)pathRowTapped:(UIButton *)b {
    NSString *p = b.accessibilityIdentifier;
    [self openPathInMT:p];
}
- (void)copyValue:(UIButton *)b {
    NSString *v = b.accessibilityLabel;
    if (!v.length || [v isEqualToString:@"-"]) return;
    UIPasteboard.generalPasteboard.string = v;
    [self toast:@"已复制"];
}

- (void)toast:(NSString *)msg {
    UIWindow *win = self.view.window;
    if (!win) return;
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 0, 34)];
    l.text = msg;
    l.font = [UIFont systemFontOfSize:13];
    l.textColor = [UIColor whiteColor];
    l.backgroundColor = [UIColor colorWithWhite:0 alpha:0.82];
    l.textAlignment = NSTextAlignmentCenter;
    l.layer.cornerRadius = 17; l.clipsToBounds = YES;
    CGSize ts = [msg sizeWithAttributes:@{NSFontAttributeName: l.font}];
    l.frame = CGRectMake(0, 0, ts.width + 40, 34);
    l.center = CGPointMake(CGRectGetMidX(win.bounds), CGRectGetMidY(win.bounds) + 80);
    l.alpha = 0;
    [win addSubview:l];
    [UIView animateWithDuration:0.18 animations:^{ l.alpha = 1; } completion:^(BOOL f) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [UIView animateWithDuration:0.3 animations:^{ l.alpha = 0; } completion:^(BOOL f2){ [l removeFromSuperview]; }];
        });
    }];
}

- (void)detailMore:(UIButton *)b {
    UIView *card = b.superview;
    NSString *bid = nil;
    for (UIButton *v in card.subviews) {
        if ([v isKindOfClass:[UIButton class]] && [v.accessibilityLabel containsString:@"."] && [v.accessibilityLabel rangeOfString:@"com."].location != NSNotFound) {
            bid = v.accessibilityLabel; break;
        }
    }
    NSString *appPath = nil;
    for (UIButton *v in card.subviews) {
        if ([v isKindOfClass:[UIButton class]] && [v.accessibilityIdentifier hasPrefix:@"/"]) { appPath = v.accessibilityIdentifier; break; }
    }
    if (!bid.length) { [self toast:@"读不到包名"]; return; }

    UIAlertController *ac = [UIAlertController alertControllerWithTitle:bid message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"启动" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self launchAppByID:bid]; }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"终止" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [self terminateAppAtPath:appPath]; }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [self uninstallAppByID:bid]; }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    ac.popoverPresentationController.sourceView = b;
    ac.popoverPresentationController.sourceRect = b.bounds;
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"

- (id)lsWorkspace {
    void *h = dlopen("/System/Library/Frameworks/MobileCoreServices.framework/MobileCoreServices", RTLD_LAZY);
    if (!h) h = dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_LAZY);
    Class wsClass = NSClassFromString(@"LSApplicationWorkspace");
    if (!wsClass) return nil;
    return [wsClass performSelector:NSSelectorFromString(@"defaultWorkspace")];
}

- (void)launchAppByID:(NSString *)bid {
    id ws = [self lsWorkspace];
    if ([ws respondsToSelector:NSSelectorFromString(@"openApplicationWithBundleID:")]) {
        [ws performSelector:NSSelectorFromString(@"openApplicationWithBundleID:") withObject:bid];
        [self toast:@"已启动"];
    } else {
        [self toast:@"无法启动"];
    }
}

- (void)terminateAppAtPath:(NSString *)appPath {
    if (!appPath.length) { [self toast:@"读不到应用路径"]; return; }
    pid_t pid = MTPidForAppPath(appPath);
    if (pid <= 0) { [self toast:@"应用未在运行"]; return; }
    if (kill(pid, SIGKILL) == 0) [self toast:@"已终止"];
    else [self toast:@"终止失败（权限不足）"];
}

- (void)uninstallAppByID:(NSString *)bid {
    id ws = [self lsWorkspace];
    SEL sel = NSSelectorFromString(@"uninstallApplication:withOptions:");
    if ([ws respondsToSelector:sel]) {
        [ws performSelector:sel withObject:bid withObject:nil];
        [self toast:@"已请求卸载"];
    } else {
        [self toast:@"当前环境不支持卸载"];
    }
}

#pragma clang diagnostic pop
- (void)detailExtract:(UIButton *)b {
    NSString *appPath = b.accessibilityIdentifier;
    if (!appPath.length) return;
    NSString *name = appPath.lastPathComponent.stringByDeletingPathExtension;
    NSString *docs = @"/var/mobile/Documents";
    [[NSFileManager defaultManager] createDirectoryAtPath:docs withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *ipa = [docs stringByAppendingPathComponent:[name stringByAppendingString:@".ipa"]];
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        [[NSFileManager defaultManager] removeItemAtPath:ipa error:NULL];
        BOOL ok = MTWriteIPAArchive(appPath, ipa);
        dispatch_async(dispatch_get_main_queue(), ^{
            [MTAlertCenter showWithTitle:(ok ? @"已提取安装包" : @"提取失败")
                                 message:(ok ? ipa : @"无法写入目标文件，请检查 Documents 目录权限")];
        });
    });
}

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
+ (NSString *)dataContainerForBundleID:(NSString *)bid {
    if (!bid.length) return nil;
    void *h = dlopen("/System/Library/Frameworks/MobileCoreServices.framework/MobileCoreServices", RTLD_LAZY);
    if (!h) h = dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_LAZY);
    if (!h) return nil;
    Class proxyClass = NSClassFromString(@"LSApplicationProxy");
    Class wsClass = NSClassFromString(@"LSApplicationWorkspace");
    if (!proxyClass || !wsClass) return nil;
    id ws = [wsClass performSelector:NSSelectorFromString(@"defaultWorkspace")];
    for (id app in [ws performSelector:NSSelectorFromString(@"allApplications")] ?: @[]) {
        NSString *appBid = [app performSelector:NSSelectorFromString(@"applicationIdentifier")];
        if (![appBid isEqualToString:bid]) continue;
        NSURL *u = [app performSelector:NSSelectorFromString(@"dataContainerURL")];
        return u.path;
    }
    return nil;
}

- (void)openPathInMT:(NSString *)path {
    if (!path.length) return;
    [[self.view.window viewWithTag:9908] removeFromSuperview];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"MTNavigateToPath" object:nil userInfo:@{@"path": path}];
    [self dismissViewControllerAnimated:YES completion:nil];
}
@end

// ---------- 文本编辑器 ----------
@interface MTTextEditorVC ()
@end
@implementation MTTextEditorVC {
    UITextView *_tv;
    NSString *_path;        // 已有文件路径
    NSString *_dir;         // 新文件目录
}
- (instancetype)initWithPath:(NSString *)path {
    if ((self = [super init])) { _path = path; }
    return self;
}
- (instancetype)initWithDirectory:(NSString *)dir {
    if ((self = [super init])) { _dir = dir; }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = _path ? [_path lastPathComponent] : @"新建文本";
    self.view.backgroundColor = [UIColor whiteColor];
    _tv = [[UITextView alloc] initWithFrame:self.view.bounds];
    _tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tv.font = [UIFont systemFontOfSize:15];
    [self.view addSubview:_tv];
    if (_path) {
        _tv.text = [NSString stringWithContentsOfFile:_path encoding:NSUTF8StringEncoding error:NULL];
    } else {
        _tv.text = @"";
    }
    UIBarButtonItem *save = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(saveTapped)];
    self.navigationItem.rightBarButtonItem = save;
    UIBarButtonItem *cancel = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancelTapped)];
    self.navigationItem.leftBarButtonItem = cancel;
}
- (void)saveTapped {
    void (^writeBlock)(NSString *) = ^(NSString *full) {
        NSError *err = nil;
        if (![_tv.text writeToFile:full atomically:YES encoding:NSUTF8StringEncoding error:&err]) {
            [MTAlertCenter showWithTitle:@"保存失败" message:err.localizedDescription ?: @"无权限"];
            return;
        }
        MTActivityLog(@"保存文本", full);
        [self dismissViewControllerAnimated:YES completion:nil];
    };
    if (_path) { writeBlock(_path); return; }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"文件名" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *f) { f.placeholder = @"例如 note.txt"; }];
    [ac addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *name = ac.textFields.firstObject.text;
        if (!name.length) name = @"新建文本.txt";
        writeBlock([_dir stringByAppendingPathComponent:name]);
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}
- (void)cancelTapped { [self dismissViewControllerAnimated:YES completion:nil]; }
@end

// ---------- 远程管理 / MCP（前置说明页） ----------


// ---------- Activity 记录 ----------
@interface MTActivityVC () <UITableViewDataSource, UITableViewDelegate>
@end
@implementation MTActivityVC {
    UITableView *_tv;
    NSArray *_log;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Activity 记录";
    self.view.backgroundColor = [UIColor whiteColor];
    _log = [[NSUserDefaults standardUserDefaults] arrayForKey:@"mt_activity_log"] ?: @[];
    _tv = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    _tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tv.dataSource = self;
    _tv.delegate = self;
    [self.view addSubview:_tv];
    UIBarButtonItem *clear = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemTrash target:self action:@selector(clearTapped)];
    self.navigationItem.rightBarButtonItem = clear;
}
- (void)clearTapped {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"mt_activity_log"];
    _log = @[];
    [_tv reloadData];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return _log.count; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"l"];
    if (!c) c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"l"];
    c.textLabel.text = _log[ip.row];
    c.textLabel.font = [UIFont systemFontOfSize:12];
    c.textLabel.numberOfLines = 2;
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
}
@end

// ---------- 更多工具 ----------
@interface MTMoreToolsVC () <UITableViewDataSource, UITableViewDelegate>
@end
@implementation MTMoreToolsVC {
    NSArray *_tools;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"更多工具";
    self.view.backgroundColor = [UIColor whiteColor];
    _tools = @[
        @[@"文本查看器", @"打开 UTF-8 文本文件（长按文件 → 预览）"],
        @[@"属性查看", @"长按文件 → 属性（名称/大小/修改时间/权限）"],
        @[@"JSON / Plist 查看", @"长按 .plist/.json → 结构化查看"],
        @[@"图片查看器", @"长按图片 → 全屏查看"],
        @[@"音频播放", @"长按音频 → 内置播放器"],
        @[@"压缩包", @"长按 .zip → 查看/解压"],
    ];
    UITableView *tv = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleGrouped];
    tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    tv.dataSource = self;
    tv.delegate = self;
    [self.view addSubview:tv];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return _tools.count; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"t"];
    if (!c) c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"t"];
    NSArray *row = _tools[ip.row];
    c.textLabel.text = row[0];
    c.textLabel.font = [UIFont systemFontOfSize:15];
    c.detailTextLabel.text = row[1];
    c.detailTextLabel.font = [UIFont systemFontOfSize:12];
    c.detailTextLabel.numberOfLines = 0;
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:_tools[ip.row][0]
        message:_tools[ip.row][1] preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}
@end

// ---------- 扩展面板（v2）：列出已装 dylib 扩展注入的页面 ----------
@interface MTExtensionPanelVC () <UITableViewDataSource, UITableViewDelegate>
@end
@implementation MTExtensionPanelVC {
    UITableView *_tv;
    NSArray *_exts;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"扩展面板";
    self.view.backgroundColor = [MTTheme bg];
    _exts = [MTExtV2Store installed];

    _tv = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    _tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tv.dataSource = self;
    _tv.delegate = self;
    _tv.backgroundColor = [MTTheme bg];
    [self.view addSubview:_tv];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return _exts.count; }

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    NSDictionary *e = _exts[s];
    NSDictionary *sb = e[@"sidebar"];
    NSArray *items = [sb isKindOfClass:[NSDictionary class]] ? sb[@"items"] : nil;
    return items.count ? items.count : 1;
}

- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    NSDictionary *e = _exts[s];
    NSString *name = e[@"name"] ?: e[@"id"];
    NSString *ver = e[@"version"] ?: @"";
    return [NSString stringWithFormat:@"%@ %@", name, ver];
}

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"ex"];
    if (!c) c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"ex"];
    c.backgroundColor = [MTTheme cell];
    c.textLabel.textColor = [MTTheme text];
    c.detailTextLabel.textColor = [MTTheme textDim];
    c.imageView.tintColor = [MTTheme accent];
    c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;

    NSDictionary *e = _exts[ip.section];
    NSDictionary *sb = e[@"sidebar"];
    NSArray *items = [sb isKindOfClass:[NSDictionary class]] ? sb[@"items"] : nil;
    if (!items.count) {
        c.textLabel.text = @"没有注入侧栏条目";
        c.detailTextLabel.text = e[@"id"];
        c.imageView.image = [UIImage systemImageNamed:@"puzzlepiece.extension"];
        c.accessoryType = UITableViewCellAccessoryNone;
        return c;
    }
    NSDictionary *it = items[ip.row];
    c.textLabel.text = it[@"title"] ?: @"未命名";
    c.detailTextLabel.text = [NSString stringWithFormat:@"id：%@", it[@"id"]];
    NSMutableDictionary *it2 = [it mutableCopy];
    it2[@"extID"] = e[@"id"] ?: @"";
    c.imageView.image = [MTExtV2Store iconForItem:it2] ?: [UIImage systemImageNamed:@"puzzlepiece.extension"];
    return c;
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.section >= (NSInteger)_exts.count) return;
    NSDictionary *e = _exts[ip.section];
    NSDictionary *sb = e[@"sidebar"];
    NSArray *items = [sb isKindOfClass:[NSDictionary class]] ? sb[@"items"] : nil;
    if (!items.count) return;
    NSDictionary *it = items[ip.row];
    NSString *ctxPath = NSHomeDirectory();
    UIViewController *vc = [MTExtV2Store pageForExtension:e[@"id"] item:it[@"id"]
                                                  context:@{@"path": ctxPath,
                                                            @"extensionDir": e[@"dir"] ?: @""}];
    if (!vc) {
        NSString *why = [MTExtV2Store diagnoseExtension:e[@"id"]] ?: @"扩展返回了空页面";
        [MTAlertCenter showWithTitle:@"扩展未加载" message:why];
        return;
    }
    vc.title = vc.title.length ? vc.title : (it[@"title"] ?: @"扩展");
    // 扩展页按 view.bounds 排版：让内容从导航栏下沿开始，导航栏不透明，避免顶栏压住正文
    vc.edgesForExtendedLayout = UIRectEdgeNone;
    vc.extendedLayoutIncludesOpaqueBars = NO;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    nav.navigationBar.translucent = NO;
    nav.navigationBar.barTintColor = [MTTheme bg];
    nav.navigationBar.tintColor = [MTTheme accent];
    vc.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"退出" style:UIBarButtonItemStylePlain target:self action:@selector(closeSelf)];
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)closeSelf { [self dismissViewControllerAnimated:YES completion:nil]; }
@end

// ---------- 插件联动（-60）：MTAlertBridge 系统级弹窗桥 ----------
@interface MTAIertLinkVC () <UITableViewDataSource, UITableViewDelegate, UIDocumentInteractionControllerDelegate>
@end
@implementation MTAIertLinkVC {
    NSArray *_rows;
    UISwitch *_sw;
    UIDocumentInteractionController *_docCtl;   // 保活：打开方式菜单
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"插件联动";
    self.view.backgroundColor = [UIColor whiteColor];
    _rows = @[
        @[@"安装 MTAlertBridge", @"把内置 deb 交给包管理器（Sileo/Zebra）安装，装完 Respring"],
        @[@"测试弹窗", @"点按向 SpringBoard 发送一条测试 alert"],
        @[@"确认测试", @"确认类系统级弹窗，验证结果回传"],
    ];
    UITableView *tv = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleGrouped];
    tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    tv.dataSource = self;
    tv.delegate = self;
    [self.view addSubview:tv];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(bridgeChanged:) name:@"MTAlertBridgeChanged" object:nil];
}
- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}
- (void)bridgeChanged:(NSNotification *)n {
    [self.view setNeedsLayout];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return [MTAlertCenter bridgeAvailable] ? 2 : 3; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    if (s == 0) return [MTAlertCenter bridgeAvailable] ? 1 : 2;
    if (s == 1) return 1;
    return 2;
}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    if (s == 0) return @"桥状态";
    if (s == 1) return @"联动设置";
    return @"测试";
}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 0) {
        return [MTAlertCenter bridgeAvailable]
            ? @"MTAlertBridge 已安装（/var/jb/Library/MobileSubstrate/DynamicLibraries/MTAlertBridge.dylib）"
            : @"未检测到 MTAlertBridge。点「安装 MTAlertBridge」把内置 deb 交给包管理器安装，装完 Respring 即可启用系统级弹窗。";
    }
    return nil;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"c"];
    if (!c) c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"c"];
    if (ip.section == 0 && ip.row == 0) {
        c.textLabel.text = [MTAlertCenter bridgeAvailable] ? @"桥已就绪" : @"桥未安装";
        c.textLabel.textColor = [MTAlertCenter bridgeAvailable] ? [UIColor systemGreenColor] : [UIColor systemRedColor];
        c.detailTextLabel.text = @"";
    } else if (ip.section == 0 && ip.row == 1) {
        c.textLabel.text = @"安装 MTAlertBridge";
        c.detailTextLabel.text = @"打开 deb 交给包管理器安装";
        c.detailTextLabel.font = [UIFont systemFontOfSize:12];
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (ip.section == 1) {
        c.textLabel.text = @"Alerts 系统级弹窗联动";
        c.detailTextLabel.text = @"MT 的弹窗显示在 SpringBoard 上";
        c.detailTextLabel.font = [UIFont systemFontOfSize:12];
        UISwitch *sw = [[UISwitch alloc] init];
        sw.on = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_alert_bridge"] == nil ||
                [[NSUserDefaults standardUserDefaults] boolForKey:@"mt_alert_bridge"];
        [sw addTarget:self action:@selector(swChanged:) forControlEvents:UIControlEventValueChanged];
        c.accessoryView = sw;
        _sw = sw;
    } else {
        NSArray *row = _rows[ip.row];
        c.textLabel.text = row[0];
        c.detailTextLabel.text = row[1];
        c.detailTextLabel.font = [UIFont systemFontOfSize:12];
        c.detailTextLabel.numberOfLines = 0;
    }
    return c;
}
// 内置 deb → 复制到可见目录 → 唤起系统打开方式（Sileo/Zebra）
- (void)installBridgeDeb {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = @"/var/mobile/Documents/MTFile";
    if (![fm fileExistsAtPath:dir]) {
        [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    }
    NSString *src = [[NSBundle mainBundle].bundlePath stringByAppendingPathComponent:@"Bridge/MTAlertBridge.deb"];
    NSString *dst = [dir stringByAppendingPathComponent:@"MTAlertBridge.deb"];
    if (![fm fileExistsAtPath:src]) {
        [MTAlertCenter showWithTitle:@"内置 deb 缺失" message:@"bundle 内未找到 Bridge/MTAlertBridge.deb"];
        return;
    }
    NSError *err = nil;
    if ([fm fileExistsAtPath:dst]) [fm removeItemAtPath:dst error:nil];
    if (![fm copyItemAtPath:src toPath:dst error:&err]) {
        [MTAlertCenter showWithTitle:@"复制失败" message:err.localizedDescription ?: @"无权限"];
        return;
    }
    // 用 UIDocumentInteractionController 弹「打开方式」菜单（openURL 打开 .deb 在 iOS 15 常不触发）
    _docCtl = [UIDocumentInteractionController interactionControllerWithURL:[NSURL fileURLWithPath:dst]];
    _docCtl.delegate = self;
    _docCtl.name = @"MTAlertBridge.deb";
    // presentOpenInMenu 专门弹「打开方式」应用列表（Sileo/Zebra 等），presentOptionsMenu 可能因 deb 无注册 UTI 不显示
    UITableView *tv = (UITableView *)self.view.subviews.firstObject;
    CGRect rect = tv ? [tv rectForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]] : CGRectMake(0, 120, 320, 40);
    if (rect.size.height < 1) rect = CGRectMake(0, 120, 320, 40);
    BOOL shown = [_docCtl presentOpenInMenuFromRect:rect inView:self.view animated:YES];
    if (!shown) {
        [MTAlertCenter showWithTitle:@"无法弹出打开方式"
                             message:@"系统里没有能打开 .deb 的应用。请到 /var/mobile/Documents/MTFile/ 用文件管理器打开 MTAlertBridge.deb，选择 Sileo 或 Zebra 安装"];
    }
}

- (UIViewController *)documentInteractionControllerViewControllerForPreview:(UIDocumentInteractionController *)controller {
    return self;
}

- (void)swChanged:(UISwitch *)sw {
    [[NSUserDefaults standardUserDefaults] setBool:sw.on forKey:@"mt_alert_bridge"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == 0 && ip.row == 1) {
        [self installBridgeDeb];
    } else if (ip.section == 2 && ip.row == 0) {
        [MTAlertCenter showWithTitle:@"MT 管理器 · 测试弹窗" message:@"这条弹窗由 MTAlertBridge 显示在 SpringBoard（LiquidAss 同款注入机制）"];
    } else if (ip.section == 2 && ip.row == 1) {
        [MTAlertCenter confirmWithTitle:@"确认测试" message:@"这是确认类系统级弹窗" confirmTitle:@"确定" cancelTitle:@"取消" handler:^(BOOL ok) {
            [MTAlertCenter showWithTitle:@"结果回传" message:ok ? @"你点了确定" : @"你点了取消"];
        }];
    }
}
@end

@implementation MTDiagTextSheet
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [MTTheme bg];
    CGFloat safeTop = 20;
    if (@available(iOS 11.0, *)) safeTop = self.view.safeAreaInsets.top;
    CGFloat w = self.view.bounds.size.width, h = self.view.bounds.size.height;

    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(16, safeTop, w - 120, 44)];
    t.text = @"hotd0g 诊断";
    t.font = [UIFont boldSystemFontOfSize:17];
    t.textColor = [MTTheme text];
    [self.view addSubview:t];

    UIButton *copy = [UIButton buttonWithType:UIButtonTypeSystem];
    copy.frame = CGRectMake(w - 104, safeTop, 44, 44);
    [copy setTitle:@"复制" forState:UIControlStateNormal];
    [copy addTarget:self action:@selector(copyTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:copy];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.frame = CGRectMake(w - 60, safeTop, 44, 44);
    [close setTitle:@"关闭" forState:UIControlStateNormal];
    [close addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:close];

    UITextView *tv = [[UITextView alloc] initWithFrame:CGRectMake(8, safeTop + 48, w - 16, h - safeTop - 60)];
    tv.backgroundColor = [MTTheme bg];
    tv.textColor = [MTTheme text];
    tv.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    tv.editable = NO;
    tv.selectable = YES;
    tv.text = self.bodyText;
    tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:tv];
}
- (void)copyTapped {
    UIPasteboard.generalPasteboard.string = self.bodyText ?: @"";
    [self closeTapped];
}
- (void)closeTapped {
    [self.presentingViewController dismissViewControllerAnimated:YES completion:nil];
    if (self.navigationController) [self.navigationController popViewControllerAnimated:YES];
}
@end
