#import "AppDelegate.h"
#import "MTFileViewController.h"
#import "MTAndroidBackLink.h"
#import "MTAndroidBack.h"
#import "MTTheme.h"
#import "MTExtSafety.h"
#import "MTExtV2.h"
#import "MTExtensionManagerController.h"
#import "MTM3Controls.h"

// 启动自诊断日志：固定 /var/mobile/Documents/MTFile/boot.log
// 每步追加一行，即使随后闪退，最后一行 = 执行到的最远位置（Filza 直接可读）
void BootLog(NSString *msg) {
    NSString *dir = @"/var/mobile/Documents/MTFile";
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *p = [dir stringByAppendingPathComponent:@"boot.log"];
    NSData *d = [[NSString stringWithFormat:@"%@ | %@\n", [NSDate date], msg] dataUsingEncoding:NSUTF8StringEncoding];
    if ([fm fileExistsAtPath:p]) {
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:p];
        if (fh) { [fh seekToEndOfFile]; [fh writeData:d]; [fh closeFile]; }
    } else {
        [fm createFileAtPath:p contents:d attributes:nil];
    }
}

@implementation AppDelegate

// 主 app 侧分享排障日志（与扩展日志合流到同一文件）
static void MLog(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSString *line = [NSString stringWithFormat:@"%@ | [app] %@\n", [NSDate date], msg];
    NSString *dir = @"/var/mobile/Documents/MTFile";
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *path = [dir stringByAppendingPathComponent:@"mt_share.log"];
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:path]) {
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
        [fh seekToEndOfFile];
        [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
        [fh closeFile];
    } else {
        [line writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    @try {
        // 扩展崩溃守卫：上一次如果死在扩展加载/扩展页面里，这里会先禁用对应扩展，
        // 连续第二次则进入安全模式（全部禁用）。必须在加载任何扩展之前调用。
        MTExtSafetyBeginLaunch();
        if (MTExtSafetyPendingReports().count || MTExtSafetySafeMode())
            BootLog([NSString stringWithFormat:@"扩展安全：reports=%lu safeMode=%d",
                     (unsigned long)MTExtSafetyPendingReports().count, MTExtSafetySafeMode()]);
        BootLog(@"启动 1/6: 创建窗口");
        self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
        self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        BootLog(@"启动 2/6: 创建根控制器");
        self.window.rootViewController = [[MTFileViewController alloc] init];
        [self.window makeKeyAndVisible];
        // 出场自带：AndroidBack 1.1.7 源码级移植，直接装进本进程（不再需要 dylib / ellekit）
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            MTAndroidBackInstall(self.window);
            // 出厂扩展：液态玻璃引擎随启动加载（只读已启用扩展，未安装则什么都不做）
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                @try { [MTExtV2Store instanceForExtension:@"com.lgyz.mt.ext.liquidass"]; } @catch (NSException *e) {}
            });
        });

        // 强制创建设置文件（/var/mobile/Library/Preferences/com.lgyz.mtfile.plist）
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        // 内置默认设置（DefaultSettings.plist）注册为出厂默认：仅对未设置过的键生效
        NSString *defaultsPath = [[NSBundle mainBundle] pathForResource:@"DefaultSettings" ofType:@"plist"];
        if (defaultsPath) {
            NSDictionary *defaults = [NSDictionary dictionaryWithContentsOfFile:defaultsPath];
            if (defaults.count) [ud registerDefaults:defaults];
        }
        if (![ud objectForKey:@"mt_first_run"]) {
            [ud setBool:YES forKey:@"mt_first_run"];
            [ud synchronize];
        }

        // 自动收集分享扩展日志（扫描扩展沙箱容器 → 复制到可见位置，排障零门槛）
        BootLog(@"启动 3/6: 收集分享日志");
        [self collectShareLogs];

        // 冷启动被打开方式/URL 唤醒：优先处理 launchOptions 里的 URL（抢在系统清理 tmp 收件箱前）
        NSURL *launchURL = launchOptions[UIApplicationLaunchOptionsURLKey];
        BootLog(@"启动 4/6: 处理唤醒 URL");
        if ([launchURL isFileURL]) {
            [self importFileURL:launchURL];
        } else if ([launchURL.scheme isEqualToString:@"mtfile"]) {
            [self handleMTFileURL:launchURL];
        }

        // 启动封面：按主题纯色，无缝衔接系统 Launch Screen，0.4s 后淡出
        BootLog(@"启动 5/6: 启动封面");
        UIView *cover = [[UIView alloc] initWithFrame:self.window.bounds];
        cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        cover.backgroundColor = [MTTheme isGlass] ? [UIColor colorWithRed:0.118 green:0.118 blue:0.118 alpha:1.0] : [MTTheme bg];
        [self.window addSubview:cover];
        [UIView animateWithDuration:0.35 delay:0.35 options:UIViewAnimationOptionCurveEaseOut animations:^{
            cover.alpha = 0;
        } completion:^(BOOL finished) {
            [cover removeFromSuperview];
        }];
        // 启动后静默检查一次更新（version.json；失败不打扰）
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIViewController *root = self.window.rootViewController;
            if ([root respondsToSelector:@selector(checkUpdateOnLaunch)]) {
                [(MTFileViewController *)root checkUpdateOnLaunch];
            }
        });
        // 安卓 Material 3 控件：hook 只装一次、内部每处都自查开关，关着时完全不生效；
        // 装一次就够整个进程用，所以重开 App 不需要再去设置里拨一遍开关
        @try {
            MTM3Install();
            if (MTM3Enabled())
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.9 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    @try { MTM3RefreshAll(); } @catch (NSException *e) {}
                });
        } @catch (NSException *e) {}
        BootLog(@"启动 6/6: 完成");
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self showExtSafetyAlertIfNeeded];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self handlePendingShare];
        });
    } @catch (NSException *e) {
        BootLog([NSString stringWithFormat:@"启动异常: %@ | %@", e.name, e.reason]);
        @throw e;
    }
    return YES;
}

- (void)showExtSafetyAlertIfNeeded {
    NSArray<NSDictionary *> *reports = MTExtSafetyPendingReports();
    BOOL safe = MTExtSafetySafeMode();
    if (!reports.count && !safe) return;
    NSMutableString *msg = [NSMutableString string];
    NSMutableSet *ids = [NSMutableSet set];
    for (NSDictionary *r in reports) {
        NSString *eid = r[@"ext"] ?: @"未知扩展";
        [ids addObject:eid];
        [msg appendFormat:@"· %@ 在%@时崩溃\n", eid,
         [r[@"kind"] isEqualToString:@"load"] ? @"加载" : @"打开页面"];
    }
    if (msg.length) [msg appendString:@"\n已自动禁用该扩展，其它扩展和文件功能不受影响。\n可在「扩展管理」里排查后手动重新启用。"];
    if (safe) [msg appendString:@"\n\n连续两次因扩展崩溃，已进入安全模式：所有扩展暂时禁用。\n确认不是扩展引起后，可在扩展管理里逐个恢复。"];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:(safe ? @"已进入扩展安全模式" : @"扩展崩溃保护")
                                                               message:msg
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"去扩展管理" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        MTExtSafetyAcknowledgeReports();
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:[MTExtensionManagerController new]];
        [self.window.rootViewController presentViewController:nav animated:YES completion:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        MTExtSafetyAcknowledgeReports();
    }]];
    [self.window.rootViewController presentViewController:ac animated:YES completion:nil];
}

- (void)applicationDidEnterBackground:(UIApplication *)application {
    // 正常退到后台：清掉“扩展页面在前台”的标记，避免被系统杀掉时误判成扩展崩溃
    MTExtSafetyClearActive();
    MTExtSafetyClearLoading();
}

- (void)applicationWillTerminate:(UIApplication *)application {
    MTExtSafetyClearActive();
    MTExtSafetyClearLoading();
}

// filza:// 接管开关（设置 → 接管 filza:// 链接）
static BOOL MTFilzaTakeoverEnabled(void) {
    NSNumber *n = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_handle_filza"];
    return n ? [n boolValue] : YES;   // 未设置过时默认接管
}

- (BOOL)application:(UIApplication *)application openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {
    if ([url isFileURL]) {
        [self importFileURL:url];
        return YES;
    }
    NSString *scheme = url.scheme.lowercaseString;
    if ([scheme isEqualToString:@"filza"]) {
        if (MTFilzaTakeoverEnabled()) {
            [self handleFilzaURL:url];
            return YES;
        }
        // 关闭接管：尽量把链接原样交给 Filza，交不出去再提示
        if ([self forwardFilzaURLToFilzaApp:url]) return YES;
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"未接管 filza://"
                                                                   message:@"已在设置里关闭“接管 filza:// 链接”，且没找到可用的 Filza。\n\n要打开这个路径可以点“用 MTFile 打开”。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"用 MTFile 打开" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self handleFilzaURL:url];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self.window.rootViewController presentViewController:ac animated:YES completion:nil];
        });
        return YES;
    }
    if (![scheme isEqualToString:@"mtfile"]) return NO;
    [self handleMTFileURL:url];
    return YES;
}

// filza://view/var/mobile/...、filza://edit/...、filza:///var/mobile/... 都按路径跳转
- (void)handleFilzaURL:(NSURL *)url {
    NSString *path = url.path;
    if (!path.length) path = @"/";
    path = [path stringByRemovingPercentEncoding] ?: path;
    // 目录直接进；文件进它所在的目录（避免把文件当成目录打开）
    BOOL isDir = NO;
    if ([[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isDir] && !isDir) {
        path = [path stringByDeletingLastPathComponent];
    }
    if (!path.length) path = @"/";
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:@"MTNavigateToPath" object:nil userInfo:@{@"path": path}];
    });
}

- (BOOL)forwardFilzaURLToFilzaApp:(NSURL *)url {
    Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
    if (!wsCls) return NO;
    id ws = [wsCls performSelector:NSSelectorFromString(@"defaultWorkspace")];
    NSArray *bids = @[@"com.TIGI-Software.Filza", @"com.TIGI-Software.FilzaLite", @"com.tigisoftware.filza"];
    SEL openApp = NSSelectorFromString(@"openApplicationWithBundleID:");
    SEL openURL = NSSelectorFromString(@"openURL:withOptions:");
    for (NSString *bid in bids) {
        if ([ws respondsToSelector:openURL]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
            BOOL ok = [[ws performSelector:openURL withObject:url withObject:@{}] boolValue];
#pragma clang diagnostic pop
            if (ok) return YES;
        }
        if ([ws respondsToSelector:openApp]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
            [ws performSelector:openApp withObject:bid];
#pragma clang diagnostic pop
            return YES;
        }
    }
    return NO;
}


#pragma mark - 分享进来的文件：直接定位源目录，不复制

// 分享扩展不再往收件箱复制文件，只把「源文件路径」写进这个单子；
// 主 app 回到前台就把当前面板跳到该文件所在目录并把它标绿。
// 源文件读不到时（FileProvider 临时副本被系统清了）才退回收件箱提示。
- (void)applicationDidBecomeActive:(UIApplication *)application {
    [self handlePendingShare];
}

- (void)handlePendingShare {
    NSString *pf = @"/var/mobile/Documents/MTFile/share_pending.plist";
    NSArray *arr = [NSArray arrayWithContentsOfFile:pf];
    if (![arr isKindOfClass:[NSArray class]] || !arr.count) return;
    [[NSFileManager defaultManager] removeItemAtPath:pf error:NULL];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *found = nil;
    for (id o in [arr reverseObjectEnumerator]) {
        if (![o isKindOfClass:[NSString class]] || ![o length]) continue;
        BOOL isDir = NO;
        if ([fm fileExistsAtPath:o isDirectory:&isDir] && !isDir) { found = o; break; }
    }
    MLog(@"待定位分享项 %lu 个，命中: %@", (unsigned long)arr.count, found ?: @"无");
    NSDictionary *info = nil;
    if (found) {
        info = @{ @"path": [found stringByDeletingLastPathComponent], @"select": found };
    } else {
        NSString *inbox = @"/var/mobile/Documents/MTFile/Inbox";
        info = @{ @"path": inbox };
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.9 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:@"MTNavigateToPath" object:nil userInfo:info];
    });
}

- (void)handleMTFileURL:(NSURL *)url {
    NSString *path = url.path;
    if ([url.host isEqualToString:@"import"]) {
        // 分享扩展暂存完成：把沙箱容器里的文件复制进收件箱（主 app no-sandbox 可读扩展容器）
        NSString *src = [self queryValue:url key:@"path"];
        [self importSharedFile:src];
        return;
    }
    // 支持任意路径：mtfile:///var/mobile/Documents → 主文件夹跳转到该目录
    if ([url.host isEqualToString:@"inbox"]) path = @"/var/mobile/Documents/MTFile/Inbox";
    if (!path.length) path = @"/";
    // 延迟等待界面就绪，避免冷启动时监听未注册
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:@"MTNavigateToPath" object:nil userInfo:@{@"path": path}];
    });
}

- (NSString *)queryValue:(NSURL *)url key:(NSString *)key {
    NSURLComponents *cc = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    for (NSURLQueryItem *qi in cc.queryItems ?: @[]) {
        if ([qi.name isEqualToString:key]) return qi.value;
    }
    return nil;
}

// 把分享扩展暂存的文件导入收件箱；成功跳转收件箱
- (void)importSharedFile:(NSString *)src {
    MLog(@"importSharedFile 收到: %@", src);
    if (!src.length) { MLog(@"路径为空，放弃"); return; }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *inbox = @"/var/mobile/Documents/MTFile/Inbox";
    if (![fm fileExistsAtPath:inbox]) {
        [fm createDirectoryAtPath:inbox withIntermediateDirectories:YES attributes:nil error:nil];
    }
    // 顺带把分享日志复制到可见位置，方便排障
    NSString *extLog = [src.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"mt_share.log"];
    if ([fm fileExistsAtPath:extLog]) {
        NSString *logDst = @"/var/mobile/Documents/MTFile/mt_share.log";
        NSError *le = nil;
        if ([fm fileExistsAtPath:logDst]) [fm removeItemAtPath:logDst error:nil];
        [fm copyItemAtPath:extLog toPath:logDst error:&le];
    }
    NSError *err = nil;
    BOOL ok = NO;
    if (![fm fileExistsAtPath:src]) {
        MLog(@"原路径不存在: %@，开始全容器扫描同名文件", src);
        NSString *found = [self findSharedFileEverywhere:src.lastPathComponent];
        if (found) {
            MLog(@"全容器扫描找到: %@", found);
            src = found;
        } else {
            MLog(@"全容器扫描未找到: %@", src.lastPathComponent);
        }
    }
    if ([fm fileExistsAtPath:src]) {
        // 源文件能直接读 → 不再复制一份到收件箱，直接跳到它所在目录并选中
        MLog(@"源文件可读，直接定位: %@", src);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.55 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:@"MTNavigateToPath" object:nil
                userInfo:@{ @"path": [src stringByDeletingLastPathComponent], @"select": src }];
        });
        return;
    }
    if (NO) {
        NSString *name = src.lastPathComponent;
        NSString *dest = [inbox stringByAppendingPathComponent:name];
        NSInteger k = 1;
        while ([fm fileExistsAtPath:dest]) {
            NSString *base = name.stringByDeletingPathExtension;
            NSString *ext = name.pathExtension;
            dest = [inbox stringByAppendingPathComponent:
                    [NSString stringWithFormat:@"%@-%ld%@", base, (long)k, ext.length ? [@"." stringByAppendingString:ext] : @""]];
            k++;
        }
        if ([fm copyItemAtPath:src toPath:dest error:&err]) {
            NSDictionary *a = [fm attributesOfItemAtPath:src error:nil];
            NSDictionary *b = [fm attributesOfItemAtPath:dest error:nil];
            if ([a[NSFileSize] isEqualToNumber:b[NSFileSize]]) ok = YES;
            MLog(@"复制成功 → %@", dest);
        } else {
            MLog(@"复制失败: %@ (code %ld)", err.localizedDescription ?: @"无描述", (long)err.code);
        }
    }
    MLog(@"导入结果: %@", ok ? @"成功" : @"失败(文件保留在系统收件箱)");
    NSString *target = ok ? @"/var/mobile/Documents/MTFile/Inbox" : (src ? src.stringByDeletingLastPathComponent : @"/");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:@"MTNavigateToPath" object:nil userInfo:@{@"path": target}];
    });
}

// 打开方式接收的文件：后台线程查找+复制进收件箱（主线程绝不阻塞，防止看门狗杀进程）
- (void)importFileURL:(NSURL *)url {
    MLog(@"打开方式收到: %@", url.absoluteString);
    MLog(@"  路径: %@", url.path);
    MLog(@"  文件URL: %d 安全作用域: %d", (int)url.isFileURL, (int)[url startAccessingSecurityScopedResource]);
    NSString *src = url.path;
    if (!src.length) { MLog(@"打开方式路径为空"); return; }
    NSFileManager *fm = [NSFileManager defaultManager];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        // 能直接读源文件 → 不复制，直接定位到它本来所在的目录
        NSString *direct = ([fm fileExistsAtPath:src] ? src : [self findSharedFileEverywhere:src.lastPathComponent]);
        if (direct && ![direct containsString:@"/Documents/Inbox/"]) {
            MLog(@"源文件可读，直接定位（不复制）: %@", direct);
            NSString *parent = direct.stringByDeletingLastPathComponent;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [[NSNotificationCenter defaultCenter] postNotificationName:@"MTNavigateToPath" object:nil
                    userInfo:@{ @"path": parent, @"select": direct }];
            });
            return;
        }
        // 落到 Inbox 的副本：按同名同大小回找原始文件，找到就直接定位过去，不再用它
        if (direct && [direct containsString:@"/Inbox/"]) {
            NSString *orig = [self findOriginalForCopiedFile:direct];
            if (orig) {
                NSString *parent = orig.stringByDeletingLastPathComponent;
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:@"MTNavigateToPath" object:nil
                        userInfo:@{ @"path": parent, @"select": orig }];
                });
                return;
            }
        }
        NSString *inbox = @"/var/mobile/Documents/MTFile/Inbox";
        if (![fm fileExistsAtPath:inbox]) {
            [fm createDirectoryAtPath:inbox withIntermediateDirectories:YES attributes:nil error:nil];
        }
        NSString *resolved = direct ?: src;
        if (![fm fileExistsAtPath:src]) {
            MLog(@"原路径不存在: %@，开始轻量容器扫描同名文件", src);
            NSString *found = [self findSharedFileEverywhere:src.lastPathComponent];
            if (found) {
                MLog(@"容器扫描找到: %@", found);
                resolved = found;
            } else {
                MLog(@"容器扫描未找到: %@", src.lastPathComponent);
            }
        }
        BOOL ok = NO;
        NSString *target = @"/";
        if ([fm fileExistsAtPath:resolved]) {
            NSString *name = resolved.lastPathComponent;
            NSString *dest = [inbox stringByAppendingPathComponent:name];
            NSInteger k = 1;
            while ([fm fileExistsAtPath:dest]) {
                NSString *base = name.stringByDeletingPathExtension;
                NSString *ext = name.pathExtension;
                dest = [inbox stringByAppendingPathComponent:
                        [NSString stringWithFormat:@"%@-%ld%@", base, (long)k, ext.length ? [@"." stringByAppendingString:ext] : @""]];
                k++;
            }
            NSError *err = nil;
            @try {
                if ([fm copyItemAtPath:resolved toPath:dest error:&err]) {
                    NSDictionary *a = [fm attributesOfItemAtPath:resolved error:nil];
                    NSDictionary *b = [fm attributesOfItemAtPath:dest error:nil];
                    if ([a[NSFileSize] isEqualToNumber:b[NSFileSize]]) ok = YES;
                    MLog(@"复制成功 → %@", dest);
                } else {
                    MLog(@"复制失败: %@ (code %ld)", err.localizedDescription ?: @"无描述", (long)err.code);
                }
            } @catch (NSException *e) {
                MLog(@"复制异常: %@", e);
            }
        }
        MLog(@"导入结果: %@", ok ? @"成功" : @"失败(文件保留在系统收件箱)");
        target = ok ? @"/var/mobile/Documents/MTFile/Inbox" : (resolved ? resolved.stringByDeletingLastPathComponent : @"/");
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:@"MTNavigateToPath" object:nil userInfo:@{@"path": target}];
        });
    });
}

// 系统把分享的文件复制进我们的 Inbox 后，按「同名 + 同大小」去各 App 容器里找原始文件，
// 找到就跳到它的真实目录（微信/QQ/下载器下载的文件都在它们自己的容器里）
- (NSString *)findOriginalForCopiedFile:(NSString *)copiedPath {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:copiedPath]) return nil;
    NSString *name = copiedPath.lastPathComponent;
    NSDictionary *ca = [fm attributesOfItemAtPath:copiedPath error:nil];
    unsigned long long size = [ca[NSFileSize] unsignedLongLongValue];
    NSString *base = @"/var/mobile/Containers/Data/Application";
    NSMutableArray *queue = [NSMutableArray array];
    for (NSString *a in [fm contentsOfDirectoryAtPath:base error:nil] ?: @[]) {
        for (NSString *sub in @[@"Documents", @"Library", @"tmp"]) {
            [queue addObject:[[[base stringByAppendingPathComponent:a] stringByAppendingPathComponent:sub] copy]];
        }
    }
    NSInteger scanned = 0;
    while (queue.count && scanned < 60000) {
        NSString *dir = queue.firstObject;
        [queue removeObjectAtIndex:0];
        NSArray *items = [fm contentsOfDirectoryAtPath:dir error:nil];
        for (NSString *n in items ?: @[]) {
            scanned++;
            NSString *full = [dir stringByAppendingPathComponent:n];
            BOOL isDir = NO;
            if (![fm fileExistsAtPath:full isDirectory:&isDir]) continue;
            if (isDir) { if (queue.count < 4000) [queue addObject:full]; continue; }
            if (![n isEqualToString:name]) continue;
            if ([full containsString:@"/Documents/Inbox/"] || [full isEqualToString:copiedPath]) continue;
            NSDictionary *a = [fm attributesOfItemAtPath:full error:nil];
            if ([a[NSFileSize] unsignedLongLongValue] == size) {
                MLog(@"找到原始文件（同名同大小）: %@", full);
                return full;
            }
        }
    }
    return nil;
}

// 轻量容器扫描同名文件：所有 app 容器的 tmp/com.lgyz.mtfile-Inbox 与 Documents/Inbox（后台线程，绝不全盘 find）
- (NSString *)findSharedFileEverywhere:(NSString *)name {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *base = @"/var/mobile/Containers/Data/Application";
    NSArray *dirs = [fm contentsOfDirectoryAtPath:base error:NULL];
    for (NSString *a in dirs ?: @[]) {
        NSString *root = [base stringByAppendingPathComponent:a];
        NSArray *cands = @[
            [root stringByAppendingPathComponent:@"tmp/com.lgyz.mtfile-Inbox"],
            [root stringByAppendingPathComponent:@"Documents/Inbox"]
        ];
        for (NSString *c in cands) {
            NSString *f = [c stringByAppendingPathComponent:name];
            if ([fm fileExistsAtPath:f]) return f;
        }
    }
    return nil;
}

// 扫描 PluginKitPlugin 下所有扩展的 Documents/mt_share.log，复制到 /var/mobile/Documents/MTFile/mt_share.log
- (void)collectShareLogs {
    @try {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *pk = @"/var/mobile/Containers/Data/PluginKitPlugin";
        NSArray *dirs = [fm contentsOfDirectoryAtPath:pk error:NULL];
    NSMutableArray *found = [NSMutableArray array];
    for (NSString *d in dirs ?: @[]) {
        NSString *log = [pk stringByAppendingPathComponent:
                         [d stringByAppendingPathComponent:@"Documents/mt_share.log"]];
        if ([fm fileExistsAtPath:log]) [found addObject:log];
    }
    if (!found.count) return;
    NSString *outDir = @"/var/mobile/Documents/MTFile";
    if (![fm fileExistsAtPath:outDir]) {
        [fm createDirectoryAtPath:outDir withIntermediateDirectories:YES attributes:nil error:nil];
    }
    NSMutableString *all = [NSMutableString string];
    for (NSString *p in found) {
        NSString *content = [NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:nil];
        if (content.length) [all appendString:content];
    }
    [all writeToFile:[outDir stringByAppendingPathComponent:@"mt_share.log"]
          atomically:YES encoding:NSUTF8StringEncoding error:nil];
    } @catch (NSException *e) {
        BootLog([NSString stringWithFormat:@"collectShareLogs 异常: %@ | %@", e.name, e.reason]);
    }
}

@end
