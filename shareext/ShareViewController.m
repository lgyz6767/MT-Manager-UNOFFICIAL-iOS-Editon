#import <UIKit/UIKit.h>
#if __has_include(<UniformTypeIdentifiers/UniformTypeIdentifiers.h>)
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#endif

// iOS 11+ 有这个方法，但老 SDK 头文件里没声明，这里补一份声明
@interface NSItemProvider (MTInPlaceProvider)
- (void)loadInPlaceFileRepresentationForTypeIdentifier:(NSString *)typeIdentifier
                                               options:(NSDictionary *)options
                                     completionHandler:(void (^)(NSURL *url, BOOL isInPlace, NSError *error))handler;
@end

@interface ShareViewController : UIViewController
@end

@implementation ShareViewController

static NSString *ShareDocumentsPath(void) {
    NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    return dirs.firstObject;
}

// 可见日志：直接写 /var/mobile/Documents/MTFile/mt_share.log（扩展已签名 no-sandbox，必可写）
// 主 app 打开 MT 就能看到，不再需要"复制日志"环节
static void SLog(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSString *line = [NSString stringWithFormat:@"%@ | [share] %@\n", [NSDate date], msg];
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

- (void)viewDidLoad {
    [super viewDidLoad];
    SLog(@"viewDidLoad 执行，扩展已启动");
    SLog(@"扩展沙箱 Documents: %@", ShareDocumentsPath());
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    UIActivityIndicatorView *sp = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    sp.center = self.view.center;
    [self.view addSubview:sp];
    [sp startAnimating];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [self handleShare];
    });
}

- (void)handleShare {
    NSExtensionContext *ctx = self.extensionContext;
    NSArray *items = ctx.inputItems;
    SLog(@"收到 %lu 个分享项", (unsigned long)items.count);
    NSMutableArray *results = [NSMutableArray array];
    NSMutableArray *stored = [NSMutableArray array];
    // total 按附件(provider)总数计，避免多附件时第一个就误判完成
    NSUInteger total = 0;
    for (NSExtensionItem *it in items) total += it.attachments.count;
    for (NSExtensionItem *it in items) {
        for (NSItemProvider *p in it.attachments) {
            SLog(@"provider 类型: %@", [p registeredTypeIdentifiers]);
            if ([p hasItemConformingToTypeIdentifier:UTTypeFileURL.identifier]) {
                // 优先 loadInPlaceFileRepresentation：拿到的是源文件的原始 URL（可能带安全作用域），
                // 不会先复制一份到扩展的临时目录；系统不支持时才退回 loadItem。
                if ([p respondsToSelector:@selector(loadInPlaceFileRepresentationForTypeIdentifier:options:completionHandler:)]) {
                    [p loadInPlaceFileRepresentationForTypeIdentifier:UTTypeFileURL.identifier options:nil
                                                    completionHandler:^(NSURL *url, BOOL isInPlace, NSError *err) {
                        if (url.path.length) {
                            SLog(@"in-place 源: %@ (isInPlace=%d)", url.path, (int)isInPlace);
                            [url startAccessingSecurityScopedResource];
                            [self storeFile:url results:results stored:stored total:total];
                            return;
                        }
                        SLog(@"in-place 失败(%@)，退回 loadItem", err.localizedDescription ?: @"无 URL");
                        [p loadItemForTypeIdentifier:UTTypeFileURL.identifier options:nil
                                   completionHandler:^(id item, NSError *e2) {
                            NSURL *src = item;
                            if (e2 || ![src isKindOfClass:[NSURL class]]) {
                                [results addObject:@"加载失败"];
                                if (results.count >= total) [self finishWithResults:results stored:stored];
                                return;
                            }
                            [self storeFile:src results:results stored:stored total:total];
                        }];
                    }];
                    continue;
                }
                [p loadItemForTypeIdentifier:UTTypeFileURL.identifier options:nil
                            completionHandler:^(id item, NSError *err) {
                    NSURL *src = item;
                    if (err || ![src isKindOfClass:[NSURL class]]) {
                        SLog(@"加载文件失败: %@", err.localizedDescription ?: @"非 URL");
                        [results addObject:@"加载失败"];
                        if (results.count >= total) [self finishWithResults:results stored:stored];
                        return;
                    }
                    SLog(@"源: %@", src.path);
                    [self storeFile:src results:results stored:stored total:total];
                }];
            } else {
                SLog(@"非文件类型，跳过");
                [results addObject:@"跳过"];
                if (results.count >= total) [self finishWithResults:results stored:stored];
            }
        }
    }
    if (!items.count) [self finishWithResults:@[@"无内容"] stored:stored];
}

// Filza "Save to Filza" 模式：扩展自己把文件同步复制到可见收件箱
// /var/mobile/Documents/MTFile/Inbox（扩展 no-sandbox 可写），不依赖系统 Inbox 复制
- (void)storeFile:(NSURL *)src results:(NSMutableArray *)results stored:(NSMutableArray *)stored total:(NSUInteger)total {
    NSString *srcPath = src.path;
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:srcPath]) {
        SLog(@"源路径不存在: %@", srcPath);
        [results addObject:@"失败: 源文件不存在"];
        if (results.count >= total) [self finishWithResults:results stored:stored];
        return;
    }
    NSDictionary *a = [fm attributesOfItemAtPath:srcPath error:nil];
    SLog(@"源文件存在 %llu 字节 → %@", [a[NSFileSize] unsignedLongLongValue], srcPath);

    // 不复制：只登记源文件路径，主 app 回到前台后直接跳到它所在目录并选中
    NSString *dir = @"/var/mobile/Documents/MTFile";
    NSError *err = nil;
    if (![fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:&err]) {
        SLog(@"创建目录失败: %@", err.localizedDescription ?: @"未知");
        [results addObject:@"失败: 无写权限"];
        if (results.count >= total) [self finishWithResults:results stored:stored];
        return;
    }
    NSString *pf = [dir stringByAppendingPathComponent:@"share_pending.plist"];
    NSMutableArray *pending = [NSMutableArray arrayWithContentsOfFile:pf] ?: [NSMutableArray array];
    [pending addObject:srcPath];
    if ([pending writeToFile:pf atomically:YES]) {
        SLog(@"已登记待定位: %@", srcPath);
        [results addObject:@"成功"];
        [stored addObject:srcPath];
        if (results.count >= total) [self finishWithResults:results stored:stored];
        return;
    }
    SLog(@"登记失败，回退复制进收件箱: %@", srcPath);
    NSString *inbox = [dir stringByAppendingPathComponent:@"Inbox"];
    NSString *name = srcPath.lastPathComponent;
    NSString *dest = [inbox stringByAppendingPathComponent:name];
    NSInteger k = 1;
    while ([fm fileExistsAtPath:dest]) {
        NSString *base = name.stringByDeletingPathExtension;
        NSString *ext = name.pathExtension;
        dest = [inbox stringByAppendingPathComponent:
                [NSString stringWithFormat:@"%@-%ld%@", base, (long)k, ext.length ? [@"." stringByAppendingString:ext] : @""]];
        k++;
    }
    err = nil;
    if ([fm copyItemAtPath:srcPath toPath:dest error:&err]) {
        NSDictionary *b = [fm attributesOfItemAtPath:dest error:nil];
        if ([a[NSFileSize] isEqualToNumber:b[NSFileSize]]) {
            SLog(@"复制成功 → %@（%llu 字节）", dest, [b[NSFileSize] unsignedLongLongValue]);
            [results addObject:@"成功"];
            [stored addObject:dest];
        } else {
            SLog(@"复制后大小不一致（%llu ≠ %llu）", [a[NSFileSize] unsignedLongLongValue], [b[NSFileSize] unsignedLongLongValue]);
            [results addObject:@"失败: 复制校验失败"];
        }
    } else {
        SLog(@"复制失败: %@ (code %ld)", err.localizedDescription ?: @"无描述", (long)err.code);
        [results addObject:[NSString stringWithFormat:@"失败: %@", err.localizedDescription ?: @"复制失败"]];
    }
    if (results.count >= total) [self finishWithResults:results stored:stored];
}

- (void)finishWithResults:(NSArray *)results stored:(NSArray *)stored {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSInteger ok = 0;
        for (NSString *r in results) if ([r isEqualToString:@"成功"]) ok++;
        SLog(@"整体结果: %ld 个成功 / %lu 个分享项", (long)ok, (unsigned long)results.count);
        if (ok > 0) {
            // 文件已直接落到 /var/mobile/Documents/MTFile/Inbox，主 app 启动/前台时会自动跳转
            // action-extension 直接完成即可（不再依赖不可靠的 openURL 唤起）
            [self.extensionContext completeRequestReturningItems:nil completionHandler:nil];
        } else {
            NSString *msg = [results componentsJoinedByString:@"\n"];
            UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"导入失败"
                message:msg preferredStyle:UIAlertControllerStyleAlert];
            [ac addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
                [self.extensionContext completeRequestReturningItems:nil completionHandler:nil];
            }]];
            [self presentViewController:ac animated:YES completion:nil];
        }
    });
}

@end
