#import "MTCloudTask.h"

#pragma mark - 徽标视图

#pragma mark - iCloud 本地副本驱逐（上传到 iCloud 并删除本地文件）

NSString *MTICloudRootDir(void) {
    static NSString *cached; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *p = @"/var/mobile/Library/Mobile Documents/com~apple~CloudDocs";
        NSString *real = [p stringByResolvingSymlinksInPath];
        for (NSString *cand in @[real ?: @"", p]) {
            if (!cand.length) continue;
            NSArray *c = [fm contentsOfDirectoryAtPath:cand error:NULL];
            if (c.count) { cached = cand; return; }
        }
        NSString *groupRoot = @"/var/mobile/Containers/Shared/AppGroup";
        NSMutableArray *empties = [NSMutableArray array];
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
            if (c.count) { cached = storage; return; }
            if ([fm fileExistsAtPath:storage]) [empties addObject:storage];
        }
        if ([fm fileExistsAtPath:real]) { cached = real; return; }
        if (empties.count) { cached = empties.firstObject; return; }
        cached = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Mobile Documents/com~apple~CloudDocs"];
    });
    return cached;
}

BOOL MTICloudItemCanEvict(NSString *path) {
    if (!path.length) return NO;
    NSString *root = MTICloudRootDir();
    if (!root.length) return NO;
    NSString *rp = [root stringByResolvingSymlinksInPath];
    NSString *pp = [path stringByResolvingSymlinksInPath];
    if (![pp hasPrefix:rp] && ![path hasPrefix:root]) return NO;
    if ([pp hasSuffix:@".icloud"]) return NO;                 // 占位符，本来就没本地副本

    NSURL *u = [NSURL fileURLWithPath:path];
    NSNumber *isDir = nil, *ubiq = nil;
    [u getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:NULL];
    if (isDir.boolValue) return NO;
    [u getResourceValue:&ubiq forKey:NSURLIsUbiquitousItemKey error:NULL];
    if (!ubiq.boolValue) return NO;

    NSString *status = nil;
    [u getResourceValue:&status forKey:NSURLUbiquitousItemDownloadingStatusKey error:NULL];
    // Current = 已完整下载；其余（NotDownloaded / Downloaded 旧值）都不给这一项
    return [status isEqualToString:NSURLUbiquitousItemDownloadingStatusCurrent];
}

BOOL MTICloudEvictLocalCopy(NSString *path, NSError **err) {
    if (!MTICloudItemCanEvict(path)) {
        if (err) *err = [NSError errorWithDomain:@"MTICloud" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"这个文件不在 iCloud 目录里，或还没下载到本地"}];
        return NO;
    }
    return [[NSFileManager defaultManager] evictUbiquitousItemAtURL:[NSURL fileURLWithPath:path] error:err];
}

@implementation MTCloudBadgeView {
    CAShapeLayer *_ring;
    CAShapeLayer *_play;
    UILabel *_pct;
    UIImageView *_cloud;
    CAShapeLayer *_bgRing;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.bounds = CGRectMake(0, 0, 34, 30);
        _cloud = [[UIImageView alloc] initWithFrame:CGRectMake((34 - 24) / 2.0, (30 - 24) / 2.0, 24, 24)];
        _cloud.image = [UIImage systemImageNamed:@"icloud.and.arrow.down"];
        _cloud.tintColor = [UIColor colorWithWhite:0.48 alpha:1.0];
        _cloud.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:_cloud];

        _bgRing = [CAShapeLayer layer];
        _bgRing.frame = CGRectMake(4, 2, 26, 26);
        _bgRing.path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, 26, 26)].CGPath;
        _bgRing.fillColor = [UIColor clearColor].CGColor;
        _bgRing.strokeColor = [UIColor colorWithWhite:1 alpha:0.18].CGColor;
        _bgRing.lineWidth = 2;
        _bgRing.hidden = YES;
        [self.layer addSublayer:_bgRing];

        _ring = [CAShapeLayer layer];
        _ring.frame = _bgRing.frame;
        _ring.path = _bgRing.path;
        _ring.fillColor = [UIColor clearColor].CGColor;
        _ring.strokeColor = [UIColor colorWithRed:0.24 green:0.51 blue:0.96 alpha:1.0].CGColor;
        _ring.lineWidth = 2;
        _ring.strokeStart = 0;
        _ring.strokeEnd = 0;
        _ring.hidden = YES;
        [self.layer addSublayer:_ring];

        _pct = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 34, 30)];
        _pct.textAlignment = NSTextAlignmentCenter;
        _pct.font = [UIFont monospacedDigitSystemFontOfSize:9 weight:UIFontWeightBold];
        _pct.textColor = [UIColor colorWithRed:0.30 green:0.58 blue:0.98 alpha:1.0];
        _pct.hidden = YES;
        [self addSubview:_pct];

        // ▶（SVG 风格实心三角）
        _play = [CAShapeLayer layer];
        _play.frame = CGRectMake(0, 0, 34, 30);
        UIBezierPath *tri = [UIBezierPath new];
        [tri moveToPoint:CGPointMake(13, 9)];
        [tri addLineToPoint:CGPointMake(22, 15)];
        [tri addLineToPoint:CGPointMake(13, 21)];
        [tri closePath];
        _play.path = tri.CGPath;
        _play.fillColor = [UIColor colorWithWhite:0.72 alpha:1.0].CGColor;
        _play.hidden = YES;
        [self.layer addSublayer:_play];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped)];
        [self addGestureRecognizer:tap];
        self.userInteractionEnabled = YES;
    }
    return self;
}

- (void)tapped {
    if (self.onTap && self.path.length) self.onTap(self.path);
}

- (void)applyState:(NSInteger)state progress:(double)p {
    BOOL ring = (state == 1 || state == 2);
    _cloud.hidden = ring;
    _bgRing.hidden = !ring;
    _ring.hidden = !ring;
    _pct.hidden = !(state == 1);
    _play.hidden = !(state == 2);
    if (state == 1) {
        _ring.strokeColor = [UIColor colorWithRed:0.24 green:0.51 blue:0.96 alpha:1.0].CGColor;
        _ring.strokeEnd = MAX(0.02, MIN(1.0, p));
        _pct.text = [NSString stringWithFormat:@"%.0f%%", p * 100];
    } else if (state == 2) {
        _ring.strokeColor = [UIColor colorWithWhite:0.55 alpha:1.0].CGColor;
        _ring.strokeEnd = MAX(0.02, MIN(1.0, p));
    }
}

@end

#pragma mark - 任务表

@interface MTCloudTask ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMutableDictionary *> *tasks;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, strong) NSMapTable *observers;   // key: weak observer, value: block
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMetadataQuery *> *metaQueries;
@property (nonatomic, assign) NSInteger activeMetaQueries;   // 同时最多 3 个查询，避免大目录里几百个查询把进程打崩
@end

@implementation MTCloudTask {
    NSMutableDictionary *_sizeCacheDict;
    BOOL _cacheFlushScheduled;
}

+ (instancetype)shared {
    static MTCloudTask *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [MTCloudTask new]; });
    return s;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _tasks = [NSMutableDictionary dictionary];
        _metaQueries = [NSMutableDictionary dictionary];
        _observers = [NSMapTable weakToStrongObjectsMapTable];
        [self cleanupInterruptedDownloads];
    }
    return self;
}

#pragma mark - 中断下载清理

// 下载中的文件列表落盘：启动时把"下载了一半但没下完"的临时文件删掉。
// 不删的话，iOS 会留下一个字节数不对的半成品，列表里看着像文件还在、打开就报错，
// 甚至把占位也顶掉，看起来就是文件永久消失。
static NSString *MTCloudActivePlist(void) {
    NSString *dir = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject
                     stringByAppendingPathComponent:@"MTFile"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    return [dir stringByAppendingPathComponent:@"cloud_active.plist"];
}

- (void)rememberActive:(NSString *)path total:(long long)total {
    NSString *plist = MTCloudActivePlist();
    NSMutableDictionary *d = [[NSDictionary dictionaryWithContentsOfFile:plist] mutableCopy] ?: [NSMutableDictionary dictionary];
    d[path] = @{@"total": @(total), @"ts": @([[NSDate date] timeIntervalSince1970])};
    [d writeToFile:plist atomically:YES];
}

- (void)forgetActive:(NSString *)path {
    NSString *plist = MTCloudActivePlist();
    NSMutableDictionary *d = [[NSDictionary dictionaryWithContentsOfFile:plist] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (!d[path]) return;
    [d removeObjectForKey:path];
    [d writeToFile:plist atomically:YES];
}

- (void)cleanupInterruptedDownloads {
    NSString *plist = MTCloudActivePlist();
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:plist];
    if (![d isKindOfClass:[NSDictionary class]] || !d.count) return;
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *path in d.allKeys) {
        @try {
            NSDictionary *info = d[path];
            NSURL *url = [NSURL fileURLWithPath:path];
            NSDictionary *vals = [url resourceValuesForKeys:@[NSURLUbiquitousItemIsDownloadedKey, NSURLUbiquitousItemDownloadingStatusKey] error:NULL];
            BOOL downloaded = [vals[NSURLUbiquitousItemIsDownloadedKey] boolValue];
            NSString *status = [vals[NSURLUbiquitousItemDownloadingStatusKey] description];
            long long total = [info[@"total"] longLongValue];
            NSDictionary *fa = [fm attributesOfItemAtPath:path error:NULL];
            long long size = [fa[NSFileSize] longLongValue];
            if (!fa) continue;                       // 已经没有本地文件，交给系统
            if ([path.pathExtension isEqualToString:@"icloud"]) continue;   // 占位不要动
            if (downloaded) continue;                // 已下完，正常文件
            // 未下载 + 本地有实体文件 = 上次没下完留下的半成品，删掉本地副本，
            // iCloud 服务端仍有原文件，系统会重新生成占位。
            if (size > 0 && (!total || size < total)) {
                [fm removeItemAtPath:path error:NULL];
                NSLog(@"[MTCloudTask] 清理中断下载的半成品：%@（%@/%@，status=%@）", path.lastPathComponent, @(size), @(total), status ?: @"-");
            }
        } @catch (NSException *e) {
            NSLog(@"[MTCloudTask] cleanup exception: %@", e.reason);
        }
    }
    [fm removeItemAtPath:plist error:NULL];
}

- (NSMutableDictionary *)taskFor:(NSString *)path create:(BOOL)create {
    if (!path.length) return nil;
    NSMutableDictionary *t = self.tasks[path];
    if (!t && create) {
        t = [@{@"state": @0, @"progress": @0.0} mutableCopy];
        self.tasks[path] = t;
    }
    return t;
}

- (NSInteger)stateForPath:(NSString *)path { return [[self taskFor:path create:NO][@"state"] integerValue]; }
- (double)progressForPath:(NSString *)path { return [[self taskFor:path create:NO][@"progress"] doubleValue]; }

// .name.ext.icloud 本质是个 plist，历史上里面就带 NSFileSize / 已下载百分比，
// 这是未下载时唯一能离线拿到的“真实大小”（resourceValues 对占位常常返回空）
- (NSDictionary *)placeholderInfo:(NSString *)path {
    if (![path.pathExtension.lowercaseString isEqualToString:@"icloud"]) return nil;
    NSData *d = [NSData dataWithContentsOfFile:path options:0 error:NULL];
    if (!d.length) return nil;
    id obj = [NSPropertyListSerialization propertyListWithData:d options:NSPropertyListImmutable format:NULL error:NULL];
    return [obj isKindOfClass:[NSDictionary class]] ? obj : nil;
}

- (NSNumber *)totalBytesForPath:(NSString *)path { return [self taskFor:path create:NO][@"total"] ?: @0; }

- (NSString *)sizeTextForPath:(NSString *)path {
    NSNumber *n = [self taskFor:path create:NO][@"total"];
    if (!n || [n longLongValue] <= 0) return nil;
    return [NSByteCountFormatter stringFromByteCount:[n longLongValue] countStyle:NSByteCountFormatterCountStyleFile];
}

#pragma mark - NSMetadataQuery 总开关

// iCloud 目录里一个个 NSMetadataQuery 曾经把进程直接撑崩（SIGABRT，
// 异常从 dispatch block 里抛出、libdispatch 直接 terminate）。查询对未授权
// ubiquity 容器也可能抛 NSException，所以默认整条关掉：大小只读占位 plist
// 的 NSURLFileSizeKey，读不到就显示「大小未知」，绝不拿假数字凑。
static BOOL gMTMetaQueryEnabled = NO;
// 一旦抛过一次异常就永久关掉，避免反复崩
static BOOL gMTMetaQueryBroken = NO;

#pragma mark - 大小缓存（进 iCloud 目录先显缓存，后台再校准）

- (NSString *)sizeCachePath {
    NSString *dir = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject
                     stringByAppendingPathComponent:@"MTFile"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    return [dir stringByAppendingPathComponent:@"cloud_sizes.plist"];
}

- (NSMutableDictionary *)sizeCache {
    if (_sizeCacheDict) return _sizeCacheDict;
    _sizeCacheDict = [NSMutableDictionary dictionary];
    // 缓存文件不存在时 dataWithContentsOfFile 返回 nil，直接丢给
    // propertyListWithData: 会抛 NSInvalidArgumentException（"data parameter is nil"），
    // 进 iCloud 目录每个未下载文件都会走这里，于是整个 App 被 abort。
    NSData *d = [NSData dataWithContentsOfFile:[self sizeCachePath]];
    if (d.length) {
        id obj = nil;
        @try {
            obj = [NSPropertyListSerialization propertyListWithData:d options:NSPropertyListMutableContainers format:NULL error:NULL];
        } @catch (NSException *ex) {
            obj = nil;
        }
        if ([obj isKindOfClass:[NSMutableDictionary class]]) _sizeCacheDict = obj;
    }
    return _sizeCacheDict;
}

- (void)storeCachedSize:(NSNumber *)size forPath:(NSString *)path {
    if (!path.length || !size || size.longLongValue <= 0) return;
    NSMutableDictionary *c = [self sizeCache];
    NSNumber *old = c[path];
    if (old && old.longLongValue == size.longLongValue) return;   // 没变就不写盘
    c[path] = @(size.longLongValue);
    [self sizeCacheDirty];
}

- (void)sizeCacheDirty {
    if (_cacheFlushScheduled) return;
    _cacheFlushScheduled = YES;
    __weak typeof(self) ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        typeof(self) ss = ws; if (!ss) return;
        ss->_cacheFlushScheduled = NO;
        NSData *d = [NSPropertyListSerialization dataWithPropertyList:ss->_sizeCacheDict format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
        [d writeToFile:[ss sizeCachePath] atomically:YES];
    });
}

- (void)notify:(NSString *)path {
    NSArray *keys = self.observers.keyEnumerator.allObjects;
    for (id k in keys) {
        void (^b)(NSString *) = [self.observers objectForKey:k];
        if (b) b(path);
    }
}

- (void)addObserver:(id)observer block:(void (^)(NSString *))block {
    if (!observer || !block) return;
    [self.observers setObject:[block copy] forKey:observer];
    if (!self.timer) {
        self.timer = [NSTimer scheduledTimerWithTimeInterval:0.4 target:self selector:@selector(tick) userInfo:nil repeats:YES];
        self.timer.tolerance = 0.1;
    }
}

- (void)forgetPath:(NSString *)path {
    if (!path.length) return;
    [self.tasks removeObjectForKey:path];
    [self notify:path];
}

// 联网取真实文件大小（未下载时系统仍能给出元数据大小）
- (void)fetchSizeForPath:(NSString *)path name:(NSString *)name {
    @try {
    NSMutableDictionary *t = [self taskFor:path create:YES];
    if (t[@"querying"]) return;
    // 有缓存先拿缓存顶上，界面立刻显示上次的真实大小；查询回来后若变化再覆盖
    NSNumber *cached = [self sizeCache][path];
    if (!t[@"total"] && cached) t[@"total"] = cached;
    if (t[@"total"] && t[@"sizeChecked"]) return;
    if (!gMTMetaQueryEnabled || gMTMetaQueryBroken) {
        t[@"sizeChecked"] = @YES;
        if (!t[@"total"]) [self fallbackSizeFromPlaceholder:path];
        [self notify:path];
        return;
    }
    t[@"querying"] = @YES;
    if (name.length) t[@"name"] = name;
    dispatch_async(dispatch_get_main_queue(), ^{ [self startMetaQueryForPath:path name:name]; });
    } @catch (NSException *ex) {
        NSLog(@"[MTCloudTask] fetchSize exception: %@ %@", ex.name, ex.reason);
    }
}
// 未下载文件的大小只能从 SPI 元数据拿：NSMetadataQuery 会给出 NSMetadataItemFSSizeKey，
// resourceValues 对占位返回的往往是占位文件自身的大小（几百字节），这就是之前“大小是错数据”的来源。
- (void)startMetaQueryForPath:(NSString *)path name:(NSString *)name {
    if (!path.length) return;
    if (!gMTMetaQueryEnabled || gMTMetaQueryBroken) return;
    // 没登录 iCloud / 没 ubiquity 权限时，startQuery 会直接抛异常
    if (![NSFileManager defaultManager].ubiquityIdentityToken) return;
    if (self.metaQueries[path]) return;
    NSString *n = name.length ? name : path.lastPathComponent;
    if (n.length == 0) return;
    // 大目录一次会触发成百上千个 NSMetadataQuery，每个都带线程和 runloop 源，
    // iOS 上直接把进程撑爆（进 iCloud 目录必闪退）。超限就只用占位信息。
    if (self.activeMetaQueries >= 3 || self.metaQueries.count >= 4) {
        NSMutableDictionary *t = [self taskFor:path create:YES];
        t[@"sizeChecked"] = @YES;
        [t removeObjectForKey:@"querying"];
        [self fallbackSizeFromPlaceholder:path];
        [self notify:path];
        return;
    }
    self.activeMetaQueries++;
    NSMetadataQuery *q = [NSMetadataQuery new];
    q.searchScopes = @[NSMetadataQueryUbiquitousDocumentsScope, NSMetadataQueryUbiquitousDataScope];
    q.predicate = [NSPredicate predicateWithFormat:@"%K == %@", NSMetadataItemFSNameKey, n];
    q.notificationBatchingInterval = 0.4;
    self.metaQueries[path] = q;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(metaQueryNotify:)
                                                 name:NSMetadataQueryDidFinishGatheringNotification object:q];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(metaQueryNotify:)
                                                 name:NSMetadataQueryDidUpdateNotification object:q];
    @try {
        [q startQuery];
    } @catch (NSException *ex) {
        gMTMetaQueryBroken = YES;
        NSLog(@"[MTCloudTask] startQuery exception: %@ %@", ex.name, ex.reason);
        [[NSNotificationCenter defaultCenter] removeObserver:self name:NSMetadataQueryDidFinishGatheringNotification object:q];
        [[NSNotificationCenter defaultCenter] removeObserver:self name:NSMetadataQueryDidUpdateNotification object:q];
        [self.metaQueries removeObjectForKey:path];
        if (self.activeMetaQueries > 0) self.activeMetaQueries--;
        NSMutableDictionary *t = [self taskFor:path create:YES];
        [t removeObjectForKey:@"querying"];
        t[@"sizeChecked"] = @YES;
        [self fallbackSizeFromPlaceholder:path];
        [self notify:path];
        return;
    }
    // 3 秒还没结果就收工，避免查询一直挂着
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSMetadataQuery *qq = self.metaQueries[path];
        if (qq && self.activeMetaQueries > 0) self.activeMetaQueries--;
        if (!qq) return;
        @try {
            [qq disableUpdates];
            [qq stopQuery];
        } @catch (NSException *ex) {
            gMTMetaQueryBroken = YES;
        }
        [[NSNotificationCenter defaultCenter] removeObserver:self name:NSMetadataQueryDidFinishGatheringNotification object:qq];
        [[NSNotificationCenter defaultCenter] removeObserver:self name:NSMetadataQueryDidUpdateNotification object:qq];
        [self.metaQueries removeObjectForKey:path];
        NSMutableDictionary *t = [self taskFor:path create:YES];
        [t removeObjectForKey:@"querying"];
        if (!t[@"total"]) [self fallbackSizeFromPlaceholder:path];
        [self notify:path];
    });
}

- (void)metaQueryNotify:(NSNotification *)n {
    @try {
    NSMetadataQuery *q = (NSMetadataQuery *)n.object;
    if (![q isKindOfClass:[NSMetadataQuery class]]) return;
    [q disableUpdates];   // 读 results 前先冻结，避免边更新边遍历
    NSString *path = nil;
    for (NSString *k in self.metaQueries.allKeys) if (self.metaQueries[k] == q) { path = k; break; }
    if (!path.length) { [q enableUpdates]; return; }
    NSMutableDictionary *t = [self taskFor:path create:YES];
    NSString *want = t[@"name"] ?: path.lastPathComponent;
    NSString *wantDir = path.stringByDeletingLastPathComponent.lastPathComponent;
    for (NSMetadataItem *item in q.results) {
        NSString *ip = [item valueForAttribute:NSMetadataItemPathKey];
        if (![ip isKindOfClass:[NSString class]]) continue;
        if (![[ip lastPathComponent] isEqualToString:want]) continue;
        // 同名文件可能很多，用父目录名再过滤一次
        NSString *ipDir = ip.stringByDeletingLastPathComponent.lastPathComponent;
        if (wantDir.length && ipDir.length && ![ipDir isEqualToString:wantDir]) continue;
        NSNumber *size = [item valueForAttribute:NSMetadataItemFSSizeKey];
        if ([size isKindOfClass:[NSNumber class]] && size.longLongValue > 0) [self storeCachedSize:size forPath:path];
        NSNumber *pct = [item valueForAttribute:NSMetadataUbiquitousItemPercentDownloadedKey];
        NSNumber *dl = [item valueForAttribute:NSMetadataUbiquitousItemIsDownloadedKey];
        if ([size isKindOfClass:[NSNumber class]] && size.longLongValue > 0) t[@"total"] = size;
        if ([pct isKindOfClass:[NSNumber class]]) t[@"percent"] = pct;
        if ([dl boolValue]) t[@"state"] = @3;
        break;
    }
    [t removeObjectForKey:@"querying"];
    t[@"sizeChecked"] = @YES;
    if (t[@"total"]) [self storeCachedSize:t[@"total"] forPath:path];
    [self notify:path];
    [q enableUpdates];
    } @catch (NSException *e) {
        NSLog(@"[MTCloudTask] meta query exception: %@", e);
    }
}
// 元数据查不到时才退回占位 plist；只认 NSURLFileSizeKey，绝不拿占位文件自身大小冒充
- (void)fallbackSizeFromPlaceholder:(NSString *)path {
    NSDictionary *ph = [self placeholderInfo:path];
    id size = ph[@"NSURLFileSizeKey"];
    if ([size isKindOfClass:[NSNumber class]] && [size longLongValue] > 0) {
        [self taskFor:path create:YES][@"total"] = size;
        [self storeCachedSize:size forPath:path];
    }
}

- (NSURL *)targetURLForPath:(NSString *)path name:(NSString *)name {
    NSString *dir = path.stringByDeletingLastPathComponent;
    NSString *n = name.length ? name : path.lastPathComponent;
    return [NSURL fileURLWithPath:[dir stringByAppendingPathComponent:n]];
}

- (BOOL)startTask:(NSString *)path name:(NSString *)name error:(NSString **)err {
    NSMutableDictionary *t = [self taskFor:path create:YES];
    if (name.length) t[@"name"] = name;
    if (!t[@"total"]) [self fetchSizeForPath:path name:name];
    NSURL *target = [self targetURLForPath:path name:name];
    NSError *e = nil;
    BOOL ok = [[NSFileManager defaultManager] startDownloadingUbiquitousItemAtURL:target error:&e];
    if (!ok) {
        // 有些系统只认占位 URL
        e = nil;
        ok = [[NSFileManager defaultManager] startDownloadingUbiquitousItemAtURL:[NSURL fileURLWithPath:path] error:&e];
    }
    if (!ok) {
        t[@"state"] = @3;
        if (err) *err = e.localizedDescription ?: @"系统拒绝了这个下载请求";
        [self notify:path];
        return NO;
    }
    t[@"state"] = @1;
    t[@"start"] = @([[NSDate date] timeIntervalSince1970]);
    [self rememberActive:target.path total:[t[@"total"] longLongValue]];
    if (!t[@"progress"]) t[@"progress"] = @0.01;
    [self notify:path];
    return YES;
}

- (void)toggleForPath:(NSString *)path name:(NSString *)name completion:(void (^)(NSString *))completion {
    NSInteger st = [self stateForPath:path];
    if (st == 1) {   // 下载中 → 暂停
        // 暂停只停我们自己的进度轮询，不再调用私有的 stopDownloadingUbiquitousItemAtURL:
        // 那个调用在 15.x 上会连 .icloud 占位一起清掉，表现就是“暂停后文件直接消失、重启也不回来”。
        // 系统后台可能继续下完，那是系统的进度，不是我们控制的。
        NSMutableDictionary *t2 = [self taskFor:path create:YES];
        t2[@"state"] = @2;
        t2[@"paused"] = @YES;
        [self notify:path];
        if (completion) completion(nil);
        return;
    }
    // 空闲 / 暂停 → 开始或继续
    NSString *err = nil;
    [self startTask:path name:name error:&err];
    if (completion) completion(err);
}

- (void)tick {
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *path in self.tasks.allKeys) {
        NSMutableDictionary *t = self.tasks[path];
        if ([t[@"state"] integerValue] != 1) continue;
        NSString *name = t[@"name"];
        if (!name.length) {
            // 从占位名还原真实文件名：.foo.txt.icloud → foo.txt
            NSString *base = path.lastPathComponent;
            if ([base hasPrefix:@"."] && [base hasSuffix:@".icloud"])
                name = [base substringWithRange:NSMakeRange(1, base.length - 1 - 7)];
        }
        NSURL *target = [self targetURLForPath:path name:name];
        NSDictionary *fa = [fm attributesOfItemAtPath:target.path error:NULL];
        long long bytes = [fa[NSFileSize] longLongValue];
        BOOL exists = (fa != nil);
        NSNumber *total = t[@"total"];

        NSNumber *pc = t[@"percent"];
        if (!pc) {
            NSDictionary *d = [target resourceValuesForKeys:@[NSURLUbiquitousItemPercentDownloadedKey] error:NULL];
            pc = d[NSURLUbiquitousItemPercentDownloadedKey];
        }
        NSDictionary *ph = [self placeholderInfo:path];
        if ([pc doubleValue] <= 0 && ph[@"NSURLUbiquitousItemPercentDownloadedKey"])
            pc = ph[@"NSURLUbiquitousItemPercentDownloadedKey"];
        // 系统这个键有时给 0~1 的小数、有时给 0~100 的百分数：统一成 0~1
        double raw = [pc doubleValue];
        double frac = raw > 1.0 ? raw / 100.0 : raw;
        double bySize = (total.doubleValue > 0 && bytes > 0)
                        ? MIN(1.0, (double)bytes / (double)total.doubleValue) : 0;
        // “下载完成”必须有实据：文件字节数够，或系统明确 100% 且已经落盘一半以上。
        // 之前只要文件存在就判完成，而 iCloud 一开始就建 0 字节文件，于是 50% 时直接跳 100。
        BOOL complete = NO;
        if (total.doubleValue > 0 && bytes >= (long long)(total.doubleValue * 0.999)) complete = YES;
        else if (frac >= 0.999 && exists && (!total.doubleValue || bySize >= 0.5)) complete = YES;
        else if (!total.doubleValue && exists && frac <= 0 && [t[@"progress"] doubleValue] >= 0.9) complete = YES;
        double real = MAX(frac, bySize);
        if (!complete && real <= 0) {
            // 系统不给任何进度：按经过时间做缓动估算，封顶 85%
            double st = [t[@"start"] doubleValue];
            double el = st > 0 ? ([[NSDate date] timeIntervalSince1970] - st) : 0;
            real = 0.85 * (1.0 - exp(-el / 12.0));
        } else if (complete) {
            real = 1.0;   // 已确认完成：不再瞬间跳满，交给下面的缓动爬到 100
            t[@"done"] = @YES;
        }
        // 显示值做单向缓动：每次 tick 最多推进 (目标-当前) 的一部分，并保证最小步长。
        // 这样系统的百分比来回抖（0.22 → 1.0）也不会带着进度条来回跳，小文件也是一路爬到满。
        double cur = [t[@"progress"] doubleValue];
        double want = MAX(cur, MIN(0.999, real));
        double next = cur + (want - cur) * 0.45;
        double minStep = 0.015;
        if (next < cur + minStep) next = MIN(want, cur + minStep);
        if ([t[@"done"] boolValue]) {
            if (next >= 0.995) {
                t[@"state"] = @3; t[@"progress"] = @1.0;
                [self forgetActive:target.path];
                [self notify:path];
                continue;
            }
            next = MAX(next, cur + 0.14);
        }
        t[@"progress"] = @(MAX(0.01, MIN(0.99, next)));
        // frac 是百分比时清掉，避免下一次又被当成真实 100%
        if (raw > 1.0 && frac >= 0.99) [t removeObjectForKey:@"percent"];
        [self notify:path];
    }
}

@end
