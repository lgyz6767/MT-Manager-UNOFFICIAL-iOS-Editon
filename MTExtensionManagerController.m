#import "MTExtensionManagerController.h"
#import "MTAlertCenter.h"
#import "MTExtV2.h"
#import "MTExtensionMarketController.h"
#import "MTTheme.h"
#import "MTExtSafety.h"
#if __has_include(<UniformTypeIdentifiers/UniformTypeIdentifiers.h>)
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#endif

// v2 扩展管理：只认 manifest framework = v2.x 的 dylib 扩展（旧的脚本/二进制扩展框架已移除）
@interface MTExtDetailVC : UIViewController
@property (nonatomic, strong) NSDictionary *ext;
@property (nonatomic, copy) void (^onChange)(void);
@end

@interface MTExtensionManagerController () <UITableViewDataSource, UITableViewDelegate, UIDocumentPickerDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray<NSDictionary *> *exts;
@property (nonatomic, copy) NSString *loadReport;
@end

@implementation MTExtensionManagerController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"扩展管理";
    self.view.backgroundColor = [MTTheme bg];
    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                      target:self action:@selector(closeTapped)];
    UIBarButtonItem *install = [[UIBarButtonItem alloc] initWithTitle:@"安装"
                                        style:UIBarButtonItemStylePlain
                                       target:self action:@selector(installTapped)];
    UIBarButtonItem *market = [[UIBarButtonItem alloc] initWithTitle:@"市场"
                                        style:UIBarButtonItemStylePlain
                                       target:self action:@selector(marketTapped)];
    self.navigationItem.rightBarButtonItems = @[install, market];
    _tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.backgroundColor = [MTTheme bg];
    [self.view addSubview:_tableView];
    [self reloadExts];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadExts];
}

- (void)reloadExts {
    [MTExtV2Store invalidate];
    self.exts = [MTExtV2Store installed];
    // 列表先出，诊断（每个 dylib 都要 dlopen 一次）放到后台，扩展多了也不会卡住入口
    self.loadReport = self.exts.count ? @"诊断中…" : @"还没有安装任何 v2 扩展";
    [_tableView reloadData];
    if (!self.exts.count) return;
    NSArray *exts = self.exts;
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSMutableArray *bits = [NSMutableArray array];
        for (NSDictionary *e in exts) {
            NSString *why = [MTExtV2Store diagnoseExtension:e[@"id"]];
            [bits addObject:[NSString stringWithFormat:@"%@：%@", e[@"name"] ?: e[@"id"], why ?: @"可加载"]];
        }
        NSString *report = [bits componentsJoinedByString:@"\n"];
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) ss = ws; if (!ss) return;
            ss.loadReport = report;
            [ss.tableView reloadData];
        });
    });
}

- (void)marketTapped {
    MTExtensionMarketController *vc = [MTExtensionMarketController new];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)closeTapped { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)installTapped {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"安装扩展"
                                                                message:@"选择扩展包 zip（内含 manifest.json + dylib）"
                                                         preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"从文件选择 zip" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        UIDocumentPickerViewController *picker =
            [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeZIP, UTTypeItem, UTTypeData] asCopy:YES];
        picker.delegate = self;
        picker.allowsMultipleSelection = NO;
        [self presentViewController:picker animated:YES completion:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"扫描 Extensions2 目录里的 zip" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self scanBundledZips];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"重新扫描（刷新缓存）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self reloadExts];
        [MTAlertCenter showWithTitle:@"已刷新" message:self.loadReport];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    if (ac.popoverPresentationController) ac.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)scanBundledZips {
    NSString *root = [MTExtV2Store rootPath];
    NSMutableArray *zips = [NSMutableArray array];
    for (NSString *dir in @[root, [root stringByDeletingLastPathComponent]]) {
        for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL]) {
            NSString *ext = [f pathExtension].lowercaseString;
            if ([ext isEqualToString:@"zip"] || [ext isEqualToString:@"mtextra"])
                [zips addObject:[dir stringByAppendingPathComponent:f]];
        }
    }
    if (!zips.count) {
        [MTAlertCenter showWithTitle:@"没有找到扩展包" message:[NSString stringWithFormat:@"把 .zip / .mtextra 放进 %@ 再试。", root]];
        return;
    }
    [self installZip:zips.firstObject];
}

- (void)installZip:(NSString *)path {
    NSError *err = nil;
    NSArray *done = [MTExtV2Store installArchiveAtPath:path error:&err];
    [self reloadExts];
    if (done.count) {
        NSString *names = [[done valueForKey:@"name"] componentsJoinedByString:@"、"];
        NSString *firstID = [done firstObject][@"id"];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            MTExtAskTrust(firstID, names, nil);
        });
        [MTAlertCenter showWithTitle:(done.count > 1 ? @"已安装多个扩展" : @"扩展已安装")
                              message:[NSString stringWithFormat:@"%@\n%@\n\n%@\n\n侧栏会出现该扩展的分类；没出现就退出并重开侧栏。",
                                       path.lastPathComponent, names, self.loadReport ?: @""]];
    } else {
        [MTAlertCenter showWithTitle:@"安装失败" message:err.localizedDescription ?: @"未知错误"];
    }
}

#pragma mark - UIDocumentPickerDelegate

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *u = urls.firstObject;
    if (!u) return;
    NSString *dst = [NSTemporaryDirectory() stringByAppendingPathComponent:u.lastPathComponent];
    [[NSFileManager defaultManager] removeItemAtPath:dst error:NULL];
    NSError *e = nil;
    if (![[NSFileManager defaultManager] copyItemAtURL:u toURL:[NSURL fileURLWithPath:dst] error:&e]) {
        [MTAlertCenter showWithTitle:@"读取失败" message:e.localizedDescription];
        return;
    }
    [self installZip:dst];
}

#pragma mark - 表格

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 3; }

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    if (s == 0) return self.exts.count ? self.exts.count : 1;
    if (s == 1) return MTExtSafetySafeMode() ? 3 : 2;
    return 1;
}

- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    if (s == 0) return MTExtSafetySafeMode() ? @"已安装（安全模式：全部禁用）" : @"已安装（v2 扩展）";
    if (s == 1) return @"安装";
    return @"加载状态";
}

- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 0) {
        if (MTExtSafetySafeMode())
            return @"连续两次因扩展崩溃，已进入安全模式：所有扩展暂停加载。排查后点下面的「解除安全模式」可全部恢复。";
        return self.exts.count ? @"点扩展查看 manifest、注入的侧栏页面，可卸载。有扩展因崩溃被禁用时，点它可手动恢复。" : @"没有检测到 v2 扩展。";
    }
    if (s == 1) return @"扩展包 = manifest.json（framework 必须以 v2 开头）+ dylib，宿主用 dlopen 加载并调用 MTCreateExtension()。";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"c"];
    if (!c) c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"c"];
    c.backgroundColor = [MTTheme cell];
    c.textLabel.textColor = [MTTheme text];
    c.detailTextLabel.textColor = [MTTheme textDim];
    c.detailTextLabel.numberOfLines = 0;
    c.imageView.tintColor = [MTTheme accent];
    c.accessoryType = UITableViewCellAccessoryNone;

    if (ip.section == 0) {
        if (!self.exts.count) {
            c.textLabel.text = @"没有已安装的扩展";
            c.detailTextLabel.text = @"点右上角「安装」选择 zip";
            c.imageView.image = [UIImage systemImageNamed:@"puzzlepiece.extension"];
            return c;
        }
        NSDictionary *e = self.exts[ip.row];
        if (MTExtSafetyIsDisabled(e[@"id"])) {
            c.textLabel.text = e[@"name"] ?: e[@"id"];
            c.detailTextLabel.text = [NSString stringWithFormat:@"已禁用（崩溃保护）· 累计 %ld 次 · 点一下手动恢复",
                                      (long)MTExtSafetyStrikes(e[@"id"])];
            c.imageView.image = [UIImage systemImageNamed:@"xmark.octagon.fill"];
            c.imageView.tintColor = [UIColor systemRedColor];
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            return c;
        }
        NSDictionary *sb = e[@"sidebar"];
        NSArray *items = [sb isKindOfClass:[NSDictionary class]] ? sb[@"items"] : nil;
        NSString *why = [MTExtV2Store diagnoseExtension:e[@"id"]];
        NSString *used = [MTExtV2Store loadedPathForExtension:e[@"id"]];
        BOOL fallback = used.length && ![used isEqualToString:e[@"dylibPath"]];
        NSString *note = why ? [NSString stringWithFormat:@" · %@", why]
                             : (fallback ? @" · 已加载（备用位置）" : @"");
        c.textLabel.text = e[@"name"] ?: e[@"id"];
        c.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@ · %lu 个侧栏条目%@",
                                  e[@"version"] ?: @"-", e[@"id"], (unsigned long)items.count, note];
        c.imageView.image = [UIImage systemImageNamed:(why ? @"exclamationmark.triangle" : @"checkmark.seal")];
        c.imageView.tintColor = why ? [UIColor systemOrangeColor] : [MTTheme accent];
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return c;
    }
    if (ip.section == 1) {
        if (ip.row == 2) {
            c.textLabel.text = @"解除安全模式（启用全部扩展）";
            c.detailTextLabel.text = @"清除崩溃计数与禁用名单；确认闪退不是扩展引起的再点";
            c.imageView.image = [UIImage systemImageNamed:@"arrow.counterclockwise.circle"];
            c.textLabel.textColor = [UIColor systemOrangeColor];
            return c;
        }
        c.textLabel.text = ip.row == 0 ? @"从文件选择 .mtextra / zip" : @"扫描 Extensions2 目录里的扩展包";
        c.detailTextLabel.text = ip.row == 0 ? @"系统文件选择器，支持 iCloud 里的包" : [MTExtV2Store rootPath];
        c.imageView.image = [UIImage systemImageNamed:ip.row == 0 ? @"doc.badge.plus" : @"arrow.clockwise"];
        return c;
    }
    c.textLabel.text = self.loadReport;
    c.textLabel.numberOfLines = 0;
    c.textLabel.font = [UIFont systemFontOfSize:12];
    c.selectionStyle = UITableViewCellSelectionStyleNone;
    return c;
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == 1 && ip.row == 2) {
        [MTAlertCenter confirmWithTitle:@"解除安全模式" message:@"会启用全部扩展并清空崩溃计数。如果继续闪退，说明是宿主本身的问题，不是扩展。" confirmTitle:@"解除" cancelTitle:@"取消" handler:^(BOOL ok) {
            if (!ok) return;
            MTExtSafetyExitSafeMode();
            [MTExtV2Store invalidate];
            [self reloadExts];
        }];
        return;
    }
    if (ip.section == 1) { [self installTapped]; return; }
    if (ip.section != 0 || !self.exts.count) return;
    NSDictionary *e0 = self.exts[ip.row];
    if (MTExtSafetyIsDisabled(e0[@"id"])) {
        __weak typeof(self) ws = self;
        [MTAlertCenter confirmWithTitle:@"恢复这个扩展？"
                                 message:[NSString stringWithFormat:@"%@ 上次在%@阶段崩过 %ld 次。恢复后会重新加载；如果再次闪退，它会再次被禁用，连续两次就进安全模式。",
                                          e0[@"name"] ?: e0[@"id"], @"运行", (long)MTExtSafetyStrikes(e0[@"id"])]
                            confirmTitle:@"恢复" cancelTitle:@"取消" handler:^(BOOL ok) {
            if (!ok) return;
            MTExtSafetySetDisabled(e0[@"id"], NO);
            [MTExtV2Store invalidate];
            [ws reloadExts];
            // 重新诊断这个扩展，确认现在能加载
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                [MTExtV2Store diagnoseExtension:e0[@"id"]];
                dispatch_async(dispatch_get_main_queue(), ^{ [ws reloadExts]; });
            });
        }];
        return;
    }
    MTExtDetailVC *d = [[MTExtDetailVC alloc] init];
    d.ext = self.exts[ip.row];
    __weak typeof(self) ws = self;
    d.onChange = ^{ [ws reloadExts]; };
    [self.navigationController pushViewController:d animated:YES];
}
@end

#pragma mark - 扩展详情

@interface MTExtDetailVC () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) NSDictionary *manifest;
@property (nonatomic, strong) NSArray<NSString *> *keys;
@property (nonatomic, strong) NSArray *sidebarItems;
@property (nonatomic, copy) NSString *diagnose;   // 只有真失败时才有值
@property (nonatomic, copy) NSString *loadNote;   // 备用位置加载的说明（成功）
@property (nonatomic, strong) UITableView *table;
@end

@implementation MTExtDetailVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.ext[@"name"] ?: self.ext[@"id"] ?: @"扩展";
    self.view.backgroundColor = [MTTheme bg];
    self.manifest = self.ext ?: @{};
    NSDictionary *sb = self.manifest[@"sidebar"];
    self.sidebarItems = [sb isKindOfClass:[NSDictionary class]] ? sb[@"items"] : @[];
    NSString *why = self.ext ? [MTExtV2Store diagnoseExtension:self.ext[@"id"]] : @"扩展不存在";
    NSString *used = self.ext ? [MTExtV2Store loadedPathForExtension:self.ext[@"id"]] : nil;
    if (!why && used.length && ![used isEqualToString:self.ext[@"dylibPath"]]) {
        self.loadNote = [NSString stringWithFormat:@"已从备用位置加载：%@（原路径被沙盒拒绝）", used];
    }
    self.diagnose = why;
    self.keys = @[@"name", @"version", @"id", @"author", @"description", @"dylib", @"framework", @"editorExtensions"];

    self.table = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    self.table.dataSource = self;
    self.table.delegate = self;
    self.table.backgroundColor = [MTTheme bg];
    [self.view addSubview:self.table];
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"卸载" style:UIBarButtonItemStylePlain target:self action:@selector(uninstall)];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 6; }

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    if (s == 0) return self.keys.count;
    if (s == 1) return MAX(self.sidebarItems.count, 1);
    if (s == 2) return MAX([MTExtV2Store editorFormatsForExtension:self.ext[@"id"]].count, 1);
    return 1;
}

- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    if (s == 0) return @"manifest";
    if (s == 1) return @"注入的侧栏页面";
    if (s == 2) return @"编辑器接管（按格式开关）";
    if (s == 3) return @"加载";
    if (s == 4) return @"目录";
    return @"信任与文件权限";
}

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    // 每段独立 reuseIdentifier：共用一个 id 时，带 switch 的 cell 会被回收给别的段，
    // 就出现「非开关行变成开关」和「开关状态串位」
    NSString *rid = [NSString stringWithFormat:@"d%ld", (long)ip.section];
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:rid];
    if (!c) c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:rid];
    c.backgroundColor = [MTTheme cell];
    c.textLabel.textColor = [MTTheme text];
    c.detailTextLabel.textColor = [MTTheme textDim];
    c.detailTextLabel.numberOfLines = 0;
    c.textLabel.font = [UIFont systemFontOfSize:15];
    c.textLabel.numberOfLines = 1;
    c.imageView.tintColor = [MTTheme accent];
    // 复位所有会被复用的状态
    c.accessoryView = nil;
    c.accessoryType = UITableViewCellAccessoryNone;
    c.selectionStyle = UITableViewCellSelectionStyleDefault;

    if (ip.section == 0) {
        NSString *k = self.keys[ip.row];
        id v = self.manifest[k];
        c.textLabel.text = k;
        c.textLabel.font = [UIFont systemFontOfSize:13];
        c.detailTextLabel.text = [v isKindOfClass:[NSString class]] ? v :
                                 ([v isKindOfClass:[NSArray class]] ? [(NSArray *)v componentsJoinedByString:@", "] : @"-");
        c.detailTextLabel.numberOfLines = 0;
        return c;
    }
    if (ip.section == 1) {
        if (!self.sidebarItems.count) {
            c.textLabel.text = @"没有声明 sidebar.items";
            c.detailTextLabel.text = @"扩展仍可被编辑器接管使用";
            return c;
        }
        NSDictionary *it = self.sidebarItems[ip.row];
        c.textLabel.text = it[@"title"] ?: @"未命名";
        c.detailTextLabel.text = [NSString stringWithFormat:@"id：%@ · 图标 %@", it[@"id"], it[@"icon"]];
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return c;
    }
    if (ip.section == 2) {
        NSArray *fmts = [MTExtV2Store editorFormatsForExtension:self.ext[@"id"]];
        if (!fmts.count) {
            c.textLabel.text = @"这个扩展没有注册编辑器";
            c.detailTextLabel.text = @"manifest 里加 editorExtensions 才会接管打开";
            c.textLabel.font = [UIFont systemFontOfSize:13];
            return c;
        }
        NSString *fmt = fmts[ip.row];
        c.textLabel.text = [NSString stringWithFormat:@".%@ 文件", fmt];
        c.detailTextLabel.text = [MTExtV2Store isEditorEnabledForExtension:self.ext[@"id"] format:fmt]
            ? @"由该扩展打开；关掉则用内置编辑器"
            : @"已禁用，改用内置编辑器";
        UISwitch *sw = [[UISwitch alloc] init];
        sw.on = [MTExtV2Store isEditorEnabledForExtension:self.ext[@"id"] format:fmt];
        sw.tag = 200 + ip.row;
        sw.onTintColor = [MTTheme accent];
        [sw addTarget:self action:@selector(editorSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        c.accessoryView = sw;
        c.selectionStyle = UITableViewCellSelectionStyleNone;
        return c;
    }
    if (ip.section == 3) {
        if (self.diagnose) {
            c.textLabel.text = @"加载失败";
            c.detailTextLabel.text = self.diagnose;
            c.textLabel.textColor = [UIColor colorWithRed:0.95 green:0.65 blue:0.20 alpha:1];
        } else {
            c.textLabel.text = self.loadNote ? @"已加载（备用位置）" : @"可正常加载（dlopen + MTCreateExtension 均通过）";
            c.detailTextLabel.text = self.loadNote ?: @"";
            c.textLabel.textColor = self.loadNote ? [MTTheme text] : [UIColor colorWithRed:0.25 green:0.75 blue:0.42 alpha:1];
        }
        c.detailTextLabel.numberOfLines = 0;
        return c;
    }
    if (ip.section == 4) {
        c.textLabel.text = self.ext[@"dir"] ?: @"-";
        c.textLabel.font = [UIFont systemFontOfSize:11];
        c.textLabel.numberOfLines = 0;
        c.textLabel.textColor = [MTTheme textDim];
        return c;
    }
    // 信任
    c.textLabel.text = MTExtSafetyTrusted(self.ext[@"id"]) ? @"已信任" : @"未信任（每次改文件都会询问）";
    c.detailTextLabel.text = @"信任后扩展可直接新建/删除文件；不信任也能用，只是每次确认";
    UISwitch *tsw = [[UISwitch alloc] init];
    tsw.on = MTExtSafetyTrusted(self.ext[@"id"]);
    tsw.tag = 300;
    tsw.onTintColor = [MTTheme accent];
    [tsw addTarget:self action:@selector(trustChanged:) forControlEvents:UIControlEventValueChanged];
    c.accessoryView = tsw;
    c.selectionStyle = UITableViewCellSelectionStyleNone;
    return c;
}

- (void)trustChanged:(UISwitch *)sw {
    MTExtSafetySetTrusted(self.ext[@"id"], sw.on);
    if (sw.on) [MTAlertCenter showWithTitle:@"已信任" message:@"这个扩展以后可以直接新建、删除文件。随时可以在这里关掉。"];
    [self.table reloadData];
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.section != 1 || !self.sidebarItems.count) return;
    NSDictionary *it = self.sidebarItems[ip.row];
    UIViewController *vc = [MTExtV2Store pageForExtension:self.ext[@"id"] item:it[@"id"]
                                                  context:@{@"path": NSHomeDirectory(), @"extensionDir": self.ext[@"dir"] ?: @""}];
    if (!vc) {
        [MTAlertCenter showWithTitle:@"打不开页面" message:self.diagnose ?: @"扩展没有返回页面"];
        return;
    }
    vc.title = it[@"title"] ?: @"扩展";
    vc.edgesForExtendedLayout = UIRectEdgeNone;
    vc.extendedLayoutIncludesOpaqueBars = NO;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    nav.navigationBar.translucent = NO;
    nav.navigationBar.barTintColor = [MTTheme bg];
    nav.navigationBar.tintColor = [MTTheme accent];
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)editorSwitchChanged:(UISwitch *)sw {
    NSArray *fmts = [MTExtV2Store editorFormatsForExtension:self.ext[@"id"]];
    NSInteger idx = sw.tag - 200;
    if (idx < 0 || idx >= (NSInteger)fmts.count) return;
    [MTExtV2Store setEditorEnabled:sw.on forExtension:self.ext[@"id"] format:fmts[idx]];
    [self.table reloadData];
}

- (void)uninstall {
    NSString *eid = self.ext[@"id"];
    __weak typeof(self) ws = self;
    [MTAlertCenter confirmWithTitle:@"卸载扩展"
                             message:[NSString stringWithFormat:@"删除 %@ 及其目录，侧栏入口一并消失。", eid]
                        confirmTitle:@"卸载" cancelTitle:@"取消"
                             handler:^(BOOL ok) {
        if (!ok) return;
        NSError *err = nil;
        if (![MTExtV2Store removeExtension:eid error:&err]) {
            [MTAlertCenter showWithTitle:@"卸载失败" message:err.localizedDescription ?: @"目录不可写"];
            return;
        }
        if (ws.onChange) ws.onChange();
        [ws.navigationController popViewControllerAnimated:YES];
    }];
}
@end
