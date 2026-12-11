#import "MTExtensionMarketController.h"
#import "MTNet.h"
#import "MTExtV2.h"
#import "MTTheme.h"
#import "MTAlertCenter.h"
#import "MTProgressHUD.h"

// 市场索引默认地址：raw 优先（更新即时），jsDelivr 兜底（国内快但缓存久）
// 扩展市场跟着 Cydia 源走，同一个仓库 lgyz6767/lgyz6767.github.io，目录 repo/ext/
// 顺序按国内网络可用性排：GitHub Pages 最稳，其次镜像，raw.githubusercontent 在国内大多被墙放最后，
// jsDelivr 因为仓库里有几十 MB 的扩展包会返回 403（超 50MB 限制），只当兜底。
static NSString *const kMTMarketPages = @"https://lgyz6767.github.io/repo/ext/index.json";
// jsDelivr 对超 50MB 的仓库直接 403，所以索引单独放了一个只含 index.json 的小仓库，
// 扩展包本身仍从 GitHub Pages 下载。
static NSString *const kMTMarketJsD = @"https://cdn.jsdelivr.net/gh/lgyz6767/mtfile-ext-index@main/index.json";
// jsDelivr 的多 CDN 域名，国内网络对其中某一条常常不通，逐条试
static NSString *const kMTMarketJsD2 = @"https://fastly.jsdelivr.net/gh/lgyz6767/mtfile-ext-index@main/index.json";
static NSString *const kMTMarketJsD3 = @"https://gcore.jsdelivr.net/gh/lgyz6767/mtfile-ext-index@main/index.json";
static NSString *const kMTMarketCF = @"https://testingcf.jsdelivr.net/gh/lgyz6767/mtfile-ext-index@main/index.json";
// 更新检查里已经在用、实测国内可达的镜像；市场索引/安装包也走同一套
static NSString *const kMTMarketMirror = @"https://raw.gitmirror.com/lgyz6767/lgyz6767.github.io/main/repo/ext/index.json";
static NSString *const kMTMarketRepoJsD = @"https://cdn.jsdelivr.net/gh/lgyz6767/lgyz6767.github.io@main/repo/ext/index.json";
static NSString *const kMTMarketRepoCF = @"https://testingcf.jsdelivr.net/gh/lgyz6767/lgyz6767.github.io@main/repo/ext/index.json";
static NSString *const kMTMarketRaw = @"https://raw.githubusercontent.com/lgyz6767/lgyz6767.github.io/main/repo/ext/index.json";

@interface MTMarketCell : UITableViewCell
@property (nonatomic, strong) UILabel *nameL;
@property (nonatomic, strong) UILabel *metaL;
@property (nonatomic, strong) UILabel *descL;
@property (nonatomic, strong) UIButton *action;
@property (nonatomic, copy) void (^onAction)(void);
@end

@implementation MTMarketCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = [MTTheme cell];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _nameL = [UILabel new];
        _nameL.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        _nameL.textColor = [MTTheme text];
        _metaL = [UILabel new];
        _metaL.font = [UIFont systemFontOfSize:11];
        _metaL.textColor = [MTTheme textDim];
        _descL = [UILabel new];
        _descL.font = [UIFont systemFontOfSize:12];
        _descL.textColor = [MTTheme textDim];
        _descL.numberOfLines = 2;
        _action = [UIButton buttonWithType:UIButtonTypeSystem];
        _action.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
        [_action addTarget:self action:@selector(tap) forControlEvents:UIControlEventTouchUpInside];
        _action.layer.cornerRadius = 6;
        _action.clipsToBounds = YES;
        for (UIView *v in @[_nameL, _metaL, _descL, _action]) [self.contentView addSubview:v];
    }
    return self;
}
- (void)tap { if (self.onAction) self.onAction(); }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.contentView.bounds.size.width;
    CGFloat x = 16, y = 10;
    _nameL.frame = CGRectMake(x, y, W - 16 - 92, 20);
    _action.frame = CGRectMake(W - 16 - 76, 12, 76, 30);
    _metaL.frame = CGRectMake(x, y + 22, W - 32 - 80, 16);
    _descL.frame = CGRectMake(x, y + 40, W - 32, 34);
}
@end

@interface MTExtensionMarketController () <UITableViewDataSource, UITableViewDelegate, NSURLSessionDownloadDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray<NSDictionary *> *items;
@property (nonatomic, copy) NSString *baseURL;          // 实际使用的索引根（用于拼 download 相对路径）
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *progress;   // id -> 0~1
@property (nonatomic, copy) NSString *installingID;
@property (nonatomic, strong) NSMutableArray<NSString *> *fetchErrors;
@property (nonatomic, copy) NSString *loadReport;
@end

@implementation MTExtensionMarketController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"扩展市场";
    self.view.backgroundColor = [MTTheme bg];
    _items = @[];
    _progress = [NSMutableDictionary dictionary];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"刷新" style:UIBarButtonItemStylePlain target:self action:@selector(loadIndex)];
    _tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.backgroundColor = [MTTheme bg];
    [self.view addSubview:_tableView];
    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
    cfg.timeoutIntervalForRequest = 14;     // 8s 在 iOS16 上对 Pages 常常偏短，直接判超时
    cfg.timeoutIntervalForResource = 30;
    cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    cfg.HTTPAdditionalHeaders = @{@"Cache-Control": @"no-cache"};
    _session = [NSURLSession sessionWithConfiguration:cfg delegate:self delegateQueue:[NSOperationQueue mainQueue]];
    [self loadIndex];
}

#pragma mark 索引

- (void)loadIndex {
    NSString *custom = [[NSUserDefaults standardUserDefaults] stringForKey:@"mt_ext_market_url"];
    NSArray *urls = custom.length ? @[custom]
        : @[kMTMarketPages, kMTMarketJsD, kMTMarketJsD2, kMTMarketJsD3, kMTMarketCF, kMTMarketRepoJsD, kMTMarketRepoCF, kMTMarketMirror, kMTMarketRaw];
    self.fetchErrors = [NSMutableArray array];
    self.loadReport = @"正在加载索引…";
    [self.tableView reloadData];
    [self fetchIndexFrom:urls index:0];
}

- (void)fetchIndexFrom:(NSArray<NSString *> *)urls index:(NSInteger)i {
    if (i >= (NSInteger)urls.count) {
        [self loadOfflineIndex];
        return;
    }
    NSURL *u = [NSURL URLWithString:urls[i]];
    NSString *host = u.host ?: urls[i];
    // 走 MTNet：本进程先试，失败交给内置 mtnethelper / curl 子进程。
    // iOS 16 上宿主进程的网络被越狱签名限制时，子进程仍能联网，这是那边“所有源都断网”的根因。
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSString *netErr = nil;
        NSData *d = MTNetFetchData(u, 14, &netErr);
        NSArray *list = nil;
        if (d.length) {
            id obj = [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL];
            if ([obj isKindOfClass:[NSDictionary class]]) list = obj[@"extensions"];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([list isKindOfClass:[NSArray class]]) {
                NSString *str = u.absoluteString;
                if ([str containsString:@"mtfile-ext-index"]) {
                    self.baseURL = @"https://lgyz6767.github.io/repo/ext";
                } else {
                    self.baseURL = [str stringByDeletingLastPathComponent];
                }
                self.items = list;
                self.loadReport = [NSString stringWithFormat:@"%lu 个扩展 · 来源 %@", (unsigned long)list.count, host];
                [self cacheIndexData:d];
                [self.tableView reloadData];
                return;
            }
            NSString *why = netErr.length ? netErr : (d.length ? @"返回不是有效索引（内容可能是错误文本）" : @"空响应");
            [self.fetchErrors addObject:[NSString stringWithFormat:@"%@：%@", host, why]];
            [self fetchIndexFrom:urls index:i + 1];
        });
    });
}

// 索引缓存：网络拉不到时至少还能看到上次的列表
static NSString *MTMarketCachePath(void) {
    NSString *dir = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/MTFile"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    return [dir stringByAppendingPathComponent:@"market_cache.json"];
}

- (void)cacheIndexData:(NSData *)d {
    if (d.length) [d writeToFile:MTMarketCachePath() atomically:YES];
}

- (void)loadOfflineIndex {
    NSData *d = [NSData dataWithContentsOfFile:MTMarketCachePath()];
    if (!d.length) {
        NSString *seed = [[NSBundle mainBundle] pathForResource:@"market_seed" ofType:@"json"];
        d = seed.length ? [NSData dataWithContentsOfFile:seed] : nil;
    }
    id obj = d.length ? [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL] : nil;
    NSArray *list = [obj isKindOfClass:[NSDictionary class]] ? obj[@"extensions"] : nil;
    if ([list isKindOfClass:[NSArray class]] && list.count) {
        self.items = list;
        self.loadReport = [NSString stringWithFormat:@"离线列表 · %lu 个扩展", (unsigned long)list.count];
        // 离线：下载地址回退到 Pages 根（装的时候仍需要网络）
        self.baseURL = @"https://lgyz6767.github.io/repo/ext";
        [self.tableView reloadData];
        if (self.fetchErrors.count) [self.fetchErrors addObject:MTNetDiagnose(@"lgyz6767.github.io")];
        NSString *etail = self.fetchErrors.count
            ? [NSString stringWithFormat:@"\n\n各源结果：\n%@", [self.fetchErrors componentsJoinedByString:@"\n"]] : @"";
        [MTAlertCenter showWithTitle:@"当前是离线列表"
                              message:[NSString stringWithFormat:@"网络没拉到最新索引，先显示上次缓存。装扩展仍需联网，可点右上角刷新重试。%@", etail]];
        return;
    }
    NSString *detail = self.fetchErrors.count
        ? [NSString stringWithFormat:@"index.json 拉不到：\n%@\n\n检查网络，或到 GitHub 确认仓库还在。", [self.fetchErrors componentsJoinedByString:@"\n"]]
        : @"index.json 拉不到，检查网络或稍后刷新。";
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"市场加载失败"
                                                               message:detail
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"重试" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self loadIndex]; }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"打开索引网页" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [[UIApplication sharedApplication] openURL:[NSURL URLWithString:kMTMarketPages] options:@{} completionHandler:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark 安装

- (NSDictionary *)installedForID:(NSString *)eid {
    for (NSDictionary *e in [MTExtV2Store installed]) if ([e[@"id"] isEqualToString:eid]) return e;
    return nil;
}

// 简单版本比较：按 - . 切段、逐段数字比，数字相同再看字符串
static NSComparisonResult MTVersionCompare(NSString *a, NSString *b) {
    NSArray *x = [a componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"-._"]];
    NSArray *y = [b componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"-._"]];
    NSUInteger n = MAX(x.count, y.count);
    for (NSUInteger i = 0; i < n; i++) {
        NSString *p = i < x.count ? x[i] : @"0";
        NSString *q = i < y.count ? y[i] : @"0";
        NSInteger pi = p.integerValue, qi = q.integerValue;
        if (pi != qi) return pi < qi ? NSOrderedAscending : NSOrderedDescending;
        NSComparisonResult r = [p compare:q];
        if (r != NSOrderedSame) return r;
    }
    return NSOrderedSame;
}

- (void)installItem:(NSDictionary *)item {
    NSString *eid = item[@"id"];
    NSString *dl = item[@"download"];
    if (!eid.length || !dl.length) return;
    NSString *rel = dl;
    // 兼容旧索引里带 "ext/" 前缀的写法
    if ([self.baseURL hasSuffix:@"/ext"] && [rel hasPrefix:@"ext/"]) rel = [rel substringFromIndex:4];
    NSMutableArray *cands = [NSMutableArray array];
    if ([rel hasPrefix:@"http"]) {
        [cands addObject:rel];
    } else {
        if (self.baseURL.length) [cands addObject:[self.baseURL stringByAppendingPathComponent:rel]];
        // Pages 被卡住时换镜像：扩展包是静态文件，路径完全相同
        for (NSString *base in @[@"https://cdn.jsdelivr.net/gh/lgyz6767/lgyz6767.github.io@main/repo/ext",
                                 @"https://testingcf.jsdelivr.net/gh/lgyz6767/lgyz6767.github.io@main/repo/ext",
                                 @"https://raw.gitmirror.com/lgyz6767/lgyz6767.github.io/main/repo/ext",
                                 @"https://fastly.jsdelivr.net/gh/lgyz6767/lgyz6767.github.io@main/repo/ext"]) {
            NSString *u2 = [base stringByAppendingPathComponent:rel];
            if (![cands containsObject:u2]) [cands addObject:u2];
        }
    }
    if (!cands.count) return;
    if (self.installingID.length) { [MTAlertCenter showWithTitle:@"正在安装" message:@"等当前这个装完再点下一个。"]; return; }
    self.installingID = eid;
    _progress[eid] = @0;
    [self.tableView reloadData];
    [self startDownload:cands index:0 eid:eid];
}

- (void)startDownload:(NSArray<NSString *> *)cands index:(NSInteger)i eid:(NSString *)eid {
    if (i >= (NSInteger)cands.count) {
        [self finishInstall:eid ok:NO];
        [MTAlertCenter showWithTitle:@"下载失败" message:@"所有下载源都失败了。可换网络（或挂代理）后再点安装；索引能加载不代表扩展包服务器可达。"];
        return;
    }
    NSURL *u = [NSURL URLWithString:cands[i]];
    if (!u) { [self startDownload:cands index:i + 1 eid:eid]; return; }
    _progress[eid] = @(-1);          // -1：无进度，显示“安装中”
    NSIndexPath *ip = [self indexPathForID:eid];
    if (ip) [self.tableView reloadRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationNone];

    NSString *dst = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"mkt_%@.zip", eid]];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSString *netErr = nil;
        NSData *d = MTNetFetchData(u, 60, &netErr);
        BOOL wrote = d.length ? [d writeToFile:dst atomically:YES] : NO;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![self.installingID isEqualToString:eid]) return;    // 已被别的安装/取消顶掉
            if (!wrote) {
                [self startDownload:cands index:i + 1 eid:eid];
                return;
            }
            NSError *err = nil;
            NSArray *done = [MTExtV2Store installArchiveAtPath:dst error:&err];
            BOOL ok = done.count > 0;
            [[NSFileManager defaultManager] removeItemAtPath:dst error:NULL];
            [self finishInstall:eid ok:ok];
            if (!ok) [MTAlertCenter showWithTitle:@"安装失败" message:err.localizedDescription ?: @"未知错误"];
            else if (done.count > 1) [MTAlertCenter showWithTitle:@"已安装多个扩展" message:[[done valueForKey:@"name"] componentsJoinedByString:@"、"]];
        });
    });
}

- (void)finishInstall:(NSString *)eid ok:(BOOL)ok {
    self.installingID = nil;
    [_progress removeObjectForKey:eid];
    [MTExtV2Store invalidate];
    [self.tableView reloadData];
}

// 当前列表里某个扩展的下载相对路径
- (NSString *)relForEID:(NSString *)eid {
    for (NSDictionary *it in self.items) if ([it[@"id"] isEqualToString:eid]) {
        NSString *rel = it[@"download"];
        if ([self.baseURL hasSuffix:@"/ext"] && [rel hasPrefix:@"ext/"]) rel = [rel substringFromIndex:4];
        return rel;
    }
    return nil;
}

- (NSIndexPath *)indexPathForID:(NSString *)eid {
    for (NSUInteger i = 0; i < self.items.count; i++) if ([self.items[i][@"id"] isEqualToString:eid]) return [NSIndexPath indexPathForRow:(NSInteger)i inSection:0];
    return nil;
}

#pragma mark 表格

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 1; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return self.items.count ?: 1; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    return self.loadReport;
}

- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return self.items.count ? [NSString stringWithFormat:@"全部扩展（lgyz6767.github.io 共 %lu 个）", (unsigned long)self.items.count] : nil; }
- (CGFloat)tableView:(UITableView *)t heightForRowAtIndexPath:(NSIndexPath *)ip { return self.items.count ? 86 : 64; }

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    if (!self.items.count) {
        UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"empty"];
        if (!c) c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"empty"];
        c.textLabel.text = @"还没有加载到扩展";
        c.textLabel.textColor = [MTTheme text];
        c.detailTextLabel.text = @"点右上角刷新，或检查网络。";
        c.backgroundColor = [MTTheme cell];
        return c;
    }
    MTMarketCell *c = [t dequeueReusableCellWithIdentifier:@"m"];
    if (!c) c = [[MTMarketCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"m"];
    NSDictionary *it = self.items[ip.row];
    NSString *eid = it[@"id"] ?: @"";
    NSDictionary *inst = [self installedForID:eid];

    c.nameL.text = it[@"name"] ?: eid;
    NSString *author = it[@"author"] ?: @"";
    NSString *cat = it[@"category"] ?: @"扩展";
    NSNumber *size = [it[@"size"] isKindOfClass:[NSNumber class]] ? it[@"size"] : nil;
    NSString *sz = size ? [NSByteCountFormatter stringFromByteCount:size.longLongValue countStyle:NSByteCountFormatterCountStyleFile] : @"";
    c.metaL.text = [NSString stringWithFormat:@"%@ %@ · %@ · %@", it[@"version"] ?: @"", author, cat, sz];
    c.descL.text = it[@"description"] ?: @"";

    BOOL installing = [self.installingID isEqualToString:eid];
    if (installing) {
        double p = [_progress[eid] doubleValue];
        NSString *pt = p < 0 ? @"安装中" : [NSString stringWithFormat:@"%.0f%%", p * 100];
        [c.action setTitle:pt forState:UIControlStateNormal];
        c.action.backgroundColor = [UIColor colorWithWhite:0.30 alpha:1];
        c.action.enabled = NO;
    } else if (inst) {
        NSString *iv = inst[@"version"] ?: @"";
        if (MTVersionCompare(it[@"version"] ?: @"0", iv) == NSOrderedDescending) {
            [c.action setTitle:@"更新" forState:UIControlStateNormal];
            c.action.backgroundColor = [UIColor colorWithRed:0.24 green:0.51 blue:0.96 alpha:1.0];
        } else {
            [c.action setTitle:@"已安装" forState:UIControlStateNormal];
            c.action.backgroundColor = [UIColor colorWithWhite:0.26 alpha:1];
        }
        c.action.enabled = YES;
    } else {
        [c.action setTitle:@"安装" forState:UIControlStateNormal];
        c.action.backgroundColor = [UIColor colorWithRed:0.24 green:0.51 blue:0.96 alpha:1.0];
        c.action.enabled = YES;
    }
    [c.action setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    __weak typeof(self) ws = self;
    c.onAction = ^{ typeof(self) ss = ws; if (!ss) return; [ss installItem:it]; };
    return c;
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    if (!self.items.count) return;
    NSDictionary *it = self.items[ip.row];
    NSMutableString *s = [NSMutableString string];
    [s appendFormat:@"%@\n\n%@\n\n作者：%@\n版本：%@\n分类：%@\nID：%@\n", it[@"name"] ?: @"", it[@"description"] ?: @"",
     it[@"author"] ?: @"-", it[@"version"] ?: @"-", it[@"category"] ?: @"-", it[@"id"] ?: @"-"];
    NSDictionary *inst = [self installedForID:it[@"id"] ?: @""];
    [s appendFormat:@"\n已安装：%@", inst ? (inst[@"version"] ?: @"是") : @"否"];
    [MTAlertCenter showWithTitle:it[@"name"] ?: @"扩展" message:s];
}
@end
