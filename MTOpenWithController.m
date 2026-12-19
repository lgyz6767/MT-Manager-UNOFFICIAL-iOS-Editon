#import "MTOpenWithController.h"
#import <objc/message.h>
#import <sys/stat.h>
#import "MTExtV2.h"
#import "MTExtSafety.h"
#import "MTFileItem.h"
#import "MTTheme.h"
#import "MTFileStore.h"
#import "MTTextViewerController.h"
#import "MTImageViewerController.h"
#import "MTIconEditorController.h"
#import "MTVideoEditorController.h"
#import "MTAudioPlayerController.h"
#import "MTWebViewController.h"
#import "MTMaterialRipple.h"
#import "MTAlertCenter.h"
#import "MTApkTools.h"
#import "MTDylibDisasm.h"
#import "MTFileViewController.h"
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <AVKit/AVKit.h>

// 安卓 MT 风格「打开方式...」：顶部横向标签页（内置 / 系统建议 / 文本 / 图片 / 视频 / 音频 / 全部）
// 下面是三列图标网格，点图标直接打开；右上角搜索、问号帮助，底部「关闭」

static UIColor *MTTileColor(NSString *kind) {
    if ([kind isEqualToString:@"text"] || [kind isEqualToString:@"viewtext"]) return [UIColor colorWithRed:0.23 green:0.43 blue:0.96 alpha:1];
    if ([kind isEqualToString:@"archive"]) return [UIColor colorWithRed:0.55 green:0.35 blue:0.23 alpha:1];
    if ([kind isEqualToString:@"image"]) return [UIColor colorWithRed:0.07 green:0.54 blue:0.49 alpha:1];
    if ([kind isEqualToString:@"hex"]) return [UIColor colorWithRed:0.27 green:0.42 blue:0.45 alpha:1];
    if ([kind isEqualToString:@"audio"]) return [UIColor colorWithRed:0.82 green:0.23 blue:0.29 alpha:1];
    if ([kind isEqualToString:@"video"]) return [UIColor colorWithRed:0.85 green:0.45 blue:0.16 alpha:1];
    if ([kind isEqualToString:@"html"]) return [UIColor colorWithRed:0.12 green:0.44 blue:0.85 alpha:1];
    if ([kind isEqualToString:@"systemopen"]) return [UIColor colorWithRed:0.20 green:0.47 blue:0.92 alpha:1];
    if ([kind isEqualToString:@"share"]) return [UIColor colorWithRed:0.29 green:0.33 blue:0.39 alpha:1];
    if ([kind isEqualToString:@"xml"]) return [UIColor colorWithRed:0.23 green:0.43 blue:0.96 alpha:1];
    if ([kind isEqualToString:@"dex"]) return [UIColor colorWithRed:0.20 green:0.60 blue:0.56 alpha:1];
    if ([kind isEqualToString:@"arsc"]) return [UIColor colorWithRed:0.72 green:0.50 blue:0.05 alpha:1];
    if ([kind isEqualToString:@"apkinfo"]) return [UIColor colorWithRed:0.20 green:0.66 blue:0.33 alpha:1];
    if ([kind isEqualToString:@"apks"]) return [UIColor colorWithRed:0.55 green:0.35 blue:0.23 alpha:1];
    if ([kind isEqualToString:@"linuxscript"]) return [UIColor colorWithRed:0.23 green:0.43 blue:0.96 alpha:1];
    if ([kind isEqualToString:@"font"]) return [UIColor colorWithRed:0.35 green:0.33 blue:0.80 alpha:1];
    if ([kind isEqualToString:@"signature"]) return [UIColor colorWithRed:0.42 green:0.45 blue:0.50 alpha:1];
    if ([kind isEqualToString:@"plugin"]) return [UIColor colorWithRed:0.13 green:0.55 blue:0.42 alpha:1];
    if ([kind isEqualToString:@"web"]) return [UIColor colorWithRed:0.12 green:0.44 blue:0.85 alpha:1];
    if ([kind isEqualToString:@"svg"]) return [UIColor colorWithRed:0.07 green:0.54 blue:0.49 alpha:1];
    if ([kind isEqualToString:@"dot9"]) return [UIColor colorWithRed:0.07 green:0.54 blue:0.49 alpha:1];
    if ([kind isEqualToString:@"ipa"]) return [UIColor colorWithRed:0.20 green:0.47 blue:0.92 alpha:1];
    return [UIColor colorWithRed:0.35 green:0.40 blue:0.47 alpha:1];
}


#pragma mark - 第三方 App（按文件类型枚举）

// 读取某个 App 的 Info.plist，返回它能打开的 UTI 列表
static NSArray<NSString *> *MTDocTypesForApp(NSURL *bundleURL) {
    if (!bundleURL) return @[];
    NSData *d = [NSData dataWithContentsOfFile:[bundleURL.path stringByAppendingPathComponent:@"Info.plist"]];
    if (!d) return @[];
    id plist = [NSPropertyListSerialization propertyListWithData:d options:NSPropertyListImmutable format:NULL error:NULL];
    if (![plist isKindOfClass:[NSDictionary class]]) return @[];
    NSArray *types = plist[@"CFBundleDocumentTypes"];
    NSMutableArray *out = [NSMutableArray array];
    if ([types isKindOfClass:[NSArray class]]) {
        for (NSDictionary *t in types) {
            if (![t isKindOfClass:[NSDictionary class]]) continue;
            id cts = t[@"LSItemContentTypes"];
            if ([cts isKindOfClass:[NSArray class]]) [out addObjectsFromArray:cts];
            id exts = t[@"CFBundleTypeExtensions"];
            if ([exts isKindOfClass:[NSArray class]]) {
                for (NSString *e in exts) if (e.length) [out addObject:[NSString stringWithFormat:@".%@", e.lowercaseString]];
            }
        }
    }
    return out;
}

static UIImage *MTAppIconForBundle(NSURL *bundleURL) {
    NSData *d = [NSData dataWithContentsOfFile:[bundleURL.path stringByAppendingPathComponent:@"Info.plist"]];
    id plist = d ? [NSPropertyListSerialization propertyListWithData:d options:NSPropertyListImmutable format:NULL error:NULL] : nil;
    NSArray *names = nil;
    if ([plist isKindOfClass:[NSDictionary class]]) {
        NSDictionary *icons = plist[@"CFBundleIcons"];
        NSArray *files = icons[@"CFBundlePrimaryIcon"][@"CFBundleIconFiles"];
        if ([files isKindOfClass:[NSArray class]] && files.count) names = files;
        if (!names) {
            NSString *single = plist[@"CFBundleIconFile"];
            if (single.length) names = @[single];
        }
    }
    for (NSString *n in names) {
        for (NSString *suffix in @[@"@3x.png", @"@2x.png", @".png", @""]) {
            NSString *p = [[bundleURL.path stringByAppendingPathComponent:n] stringByAppendingString:suffix];
            UIImage *img = [UIImage imageWithContentsOfFile:p];
            if (img) return img;
        }
    }
    return nil;
}

// 第三方 App 图标：只走 LaunchServices 的图标数据 + 包内 png。
// 不能用 +[UIImage _applicationIconImageForBundleIdentifier:format:scale:]：
// 那条路会拉 IconServices 的 CoreImage 共享上下文，在部分机器上 CI::GLContext 空指针崩
static UIImage *MTAppIconForBID(NSString *bid) {
    if (!bid.length) return nil;
    static NSCache *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [[NSCache alloc] init]; cache.countLimit = 256; });
    UIImage *hit = [cache objectForKey:bid];
    if (hit) return hit;

    Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
    if (wsCls) {
        id ws = [wsCls performSelector:NSSelectorFromString(@"defaultWorkspace")];
        SEL allSel = NSSelectorFromString(@"allInstalledApplications");
        NSArray *apps = [ws respondsToSelector:allSel] ? [ws performSelector:allSel] : nil;
        for (id p in apps) {
            SEL bSel = NSSelectorFromString(@"bundleIdentifier");
            NSString *b = [p respondsToSelector:bSel] ? [p performSelector:bSel] : nil;
            if (![b isEqualToString:bid]) continue;
            SEL dataSel = NSSelectorFromString(@"iconDataForVariant:");
            if ([p respondsToSelector:dataSel]) {
                for (int v = 2; v >= 0; v--) {
                    id d = ((id (*)(id, SEL, int))objc_msgSend)(p, dataSel, v);
                    if ([d isKindOfClass:[NSData class]] && [(NSData *)d length]) {
                        UIImage *img = [UIImage imageWithData:d];
                        if (img) { [cache setObject:img forKey:bid]; return img; }
                    }
                }
            }
            SEL uSel = NSSelectorFromString(@"bundleURL");
            id u = [p respondsToSelector:uSel] ? [p performSelector:uSel] : nil;
            if ([u isKindOfClass:[NSURL class]]) {
                UIImage *img = MTAppIconForBundle(u);
                if (img) { [cache setObject:img forKey:bid]; return img; }
            }
            break;
        }
    }
    return nil;
}

// 应用图标蒙版：iOS 原图是方角，按官方圆角曲率裁一次
static UIImage *MTMaskedAppIcon(UIImage *img, CGFloat size) {
    if (!img) return nil;
    CGFloat radius = size * 0.225;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, [UIScreen mainScreen].scale);
    UIBezierPath *clip = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size, size)
                                                   cornerRadius:radius];
    [clip addClip];
    [img drawInRect:CGRectMake(0, 0, size, size)];
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out;
}

// 把文件塞进目标 App 的沙盒（Documents），再拉起 App —— 比 openURL 传 LSApplicationIdentifier 可靠
static BOOL MTDeliverFileToApp(NSString *bid, NSString *path) {
    Class proxyCls = NSClassFromString(@"LSApplicationProxy");
    if (!proxyCls) return NO;
    id proxy = [proxyCls performSelector:NSSelectorFromString(@"applicationProxyForIdentifier:") withObject:bid];
    if (!proxy) return NO;
    NSURL *container = [proxy performSelector:NSSelectorFromString(@"dataContainerURL")];
    if (![container isKindOfClass:[NSURL class]]) return NO;
    NSString *inbox = [[container.path stringByAppendingPathComponent:@"Documents"] stringByAppendingPathComponent:@"Inbox"];
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm createDirectoryAtPath:inbox withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *dest = [inbox stringByAppendingPathComponent:path.lastPathComponent];
    [fm removeItemAtPath:dest error:NULL];
    NSError *cpErr = nil;
    if (![fm copyItemAtPath:path toPath:dest error:&cpErr]) return NO;
    chmod(dest.fileSystemRepresentation, 0644);
    return YES;
}

// 枚举已安装的第三方 App：能打开该类型的排在前面，其余照常列出（MT 官方也是全列）
static NSArray<NSDictionary *> *MTThirdPartyAppsForPath(NSString *path) {
    Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
    if (!wsCls) return @[];
    id ws = [wsCls performSelector:NSSelectorFromString(@"defaultWorkspace")];
    if (!ws) return @[];
    NSArray *all = [ws performSelector:NSSelectorFromString(@"allInstalledApplications")];
    if (![all isKindOfClass:[NSArray class]]) return @[];

    NSString *ext = path.pathExtension.lowercaseString;
    NSString *uti = nil;
    Class utCls = NSClassFromString(@"UTType");
    if (utCls && ext.length) {
        id t = [utCls performSelector:NSSelectorFromString(@"typeWithFilenameExtension:") withObject:ext];
        uti = [t performSelector:NSSelectorFromString(@"identifier")];
    }
    NSString *selfBID = NSBundle.mainBundle.bundleIdentifier;

    // LaunchServices 自带的「谁能打开这个文件」查询，比自己猜 UTI 准
    NSMutableSet<NSString *> *openable = [NSMutableSet set];
    SEL appsForSel = NSSelectorFromString(@"applicationsForOpeningResource:");
    if ([ws respondsToSelector:appsForSel]) {
        @try {
            NSArray *can = [ws performSelector:appsForSel withObject:[NSURL fileURLWithPath:path]];
            if ([can isKindOfClass:[NSArray class]]) {
                for (id p in can) {
                    NSString *b = [p performSelector:NSSelectorFromString(@"bundleIdentifier")];
                    if (b.length) [openable addObject:b];
                }
            }
        } @catch (NSException *e) {}
    }

    NSMutableArray *matched = [NSMutableArray array];
    NSMutableArray *others = [NSMutableArray array];
    for (id proxy in all) {
        @try {
            NSString *bid = [proxy performSelector:NSSelectorFromString(@"bundleIdentifier")];
            NSString *name = [proxy performSelector:NSSelectorFromString(@"localizedName")];
            NSURL *bundleURL = [proxy performSelector:NSSelectorFromString(@"bundleURL")];
            if (!bid.length) continue;
            if ([bid hasPrefix:@"com.apple."]) continue;                 // 系统 App 不算第三方
            if ([bid isEqualToString:selfBID]) continue;
            if ([bid hasPrefix:@"com.lgyz.mtfile"]) continue;
            if (!name.length) name = [proxy performSelector:NSSelectorFromString(@"applicationType")] ? bid : bid;

            NSArray *types = MTDocTypesForApp(bundleURL);
            BOOL match = [openable containsObject:bid];
            for (NSString *t in types) {
                if (![t isKindOfClass:[NSString class]]) continue;
                if ([t hasPrefix:@"."]) {
                    if (ext.length && [t isEqualToString:[@"." stringByAppendingString:ext]]) { match = YES; break; }
                } else if (uti && [t isEqualToString:uti]) { match = YES; break; }
            }
            UIImage *icon = MTAppIconForBundle(bundleURL);
            if (!icon) icon = MTAppIconForBID(bid);
            icon = MTMaskedAppIcon(icon, 60);
            NSMutableDictionary *d = [@{@"title": name, @"sym": @"app", @"kind": @"thirdapp", @"cat": @"app", @"bid": bid,
                                        @"bid_url": bundleURL.absoluteString ?: @""} mutableCopy];
            if (icon) d[@"icon"] = icon;
            [(match ? matched : others) addObject:d];
        } @catch (NSException *e) { continue; }
    }
    NSMutableArray *out = [NSMutableArray arrayWithArray:matched];
    [out addObjectsFromArray:others];
    return out;
}

@implementation MTOpenWithController {
    MTFileItem *_item;
    UIView *_card;
    UIView *_mask;
    UIScrollView *_grid;
    UIScrollView *_tabs;
    UIView *_tabLine;
    UITextField *_searchField;
    NSArray<NSDictionary *> *_allActions;
    NSString *_tab;
    NSString *_query;
    UIView *_gridHost;
    UIView *_closeLine;
    UIButton *_closeBtn;
    UILabel *_emptyLabel;
    NSArray *_tabKeys;
}

- (instancetype)initWithItem:(MTFileItem *)item {
    self = [super init];
    if (self) { _item = item; _tab = @"builtin"; _query = @""; }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;

    _mask = [[UIView alloc] initWithFrame:self.view.bounds];
    _mask.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    _mask.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_mask];
    [_mask addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(close)]];

    UIEdgeInsets si = UIEdgeInsetsZero;
    if (@available(iOS 11.0, *)) si = self.view.safeAreaInsets;
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;
    CGRect frame = CGRectMake(16, si.top + 8, W - 32, H - si.top - si.bottom - 24);
    _card = [[UIView alloc] initWithFrame:frame];
    _card.backgroundColor = [MTTheme isGlass] ? [UIColor colorWithWhite:0.13 alpha:0.97] : [MTTheme panel];
    _card.layer.cornerRadius = 6;
    _card.clipsToBounds = YES;
    [self.view addSubview:_card];
    CGFloat cw = frame.size.width;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16, 18, cw - 120, 24)];
    title.text = @"打开方式...";
    title.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
    title.textColor = [MTTheme text];
    [_card addSubview:title];

    UIButton *search = [UIButton buttonWithType:UIButtonTypeSystem];
    search.frame = CGRectMake(cw - 74, 14, 32, 32);
    [search setImage:[UIImage systemImageNamed:@"magnifyingglass"] forState:UIControlStateNormal];
    search.tintColor = [MTTheme textDim];
    [search addTarget:self action:@selector(toggleSearch) forControlEvents:UIControlEventTouchUpInside];
    [_card addSubview:search];

    UIButton *help = [UIButton buttonWithType:UIButtonTypeSystem];
    help.frame = CGRectMake(cw - 40, 14, 32, 32);
    [help setImage:[UIImage systemImageNamed:@"questionmark.circle"] forState:UIControlStateNormal];
    help.tintColor = [MTTheme textDim];
    [help addTarget:self action:@selector(showHelp) forControlEvents:UIControlEventTouchUpInside];
    [_card addSubview:help];

    _searchField = [[UITextField alloc] initWithFrame:CGRectMake(12, 54, cw - 24, 32)];
    _searchField.hidden = YES;
    _searchField.backgroundColor = [MTTheme cell];
    _searchField.textColor = [MTTheme text];
    _searchField.font = [UIFont systemFontOfSize:14];
    _searchField.layer.cornerRadius = 6;
    _searchField.clipsToBounds = YES;
    _searchField.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 10, 32)];
    _searchField.leftViewMode = UITextFieldViewModeAlways;
    _searchField.clearButtonMode = UITextFieldViewModeWhileEditing;
    _searchField.returnKeyType = UIReturnKeySearch;
    [_searchField addTarget:self action:@selector(queryChanged:) forControlEvents:UIControlEventEditingChanged];
    [_card addSubview:_searchField];

    [self buildActions];
    [self buildTabs];

    CGFloat gridTop = 56 + 40;
    _grid = [[UIScrollView alloc] initWithFrame:CGRectMake(0, gridTop, cw, CGRectGetHeight(frame) - gridTop - 48)];
    _grid.alwaysBounceVertical = YES;
    _grid.showsVerticalScrollIndicator = NO;
    [_card addSubview:_grid];

    _emptyLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 40, cw - 32, 44)];
    _emptyLabel.text = @"这个分类下没有可用的打开方式";
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.numberOfLines = 2;
    _emptyLabel.font = [UIFont systemFontOfSize:14];
    _emptyLabel.textColor = [MTTheme textDim];
    _emptyLabel.hidden = YES;
    [_card addSubview:_emptyLabel];

    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0, CGRectGetHeight(frame) - 48, cw, 0.5)];
    line.backgroundColor = [MTTheme listDividerColor];
    _closeLine = line;
    [_card addSubview:line];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(0, CGRectGetHeight(frame) - 48, cw, 48);
    _closeBtn = closeBtn;
    [closeBtn setTitle:@"关闭" forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont systemFontOfSize:15];
    [closeBtn setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    [closeBtn addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [MTMaterialRipple enableOnButton:closeBtn style:0];
    [_card addSubview:closeBtn];

    [self renderGrid];

    _card.transform = CGAffineTransformMakeScale(0.96, 0.96);
    _card.alpha = 0;
    [UIView animateWithDuration:0.2 animations:^{
        self->_card.transform = CGAffineTransformIdentity;
        self->_card.alpha = 1;
    }];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIEdgeInsets si = UIEdgeInsetsZero;
    if (@available(iOS 11.0, *)) si = self.view.safeAreaInsets;
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;
    CGRect f = CGRectMake(16, si.top + 8, W - 32, H - si.top - si.bottom - 24);
    if (CGRectEqualToRect(f, _card.frame)) return;
    _card.frame = f;
    CGFloat cw = f.size.width, ch = f.size.height;
    _tabs.frame = CGRectMake(0, 56, cw, 40);
    CGFloat gridTop = _searchField.hidden ? 96 : 94;
    _grid.frame = CGRectMake(0, gridTop, cw, ch - gridTop - 48);
    _emptyLabel.frame = CGRectMake(16, gridTop + 40, cw - 32, 44);
    _closeLine.frame = CGRectMake(0, ch - 48, cw, 0.5);
    _closeBtn.frame = CGRectMake(0, ch - 48, cw, 48);
}

#pragma mark 动作表

- (void)buildActions {
    NSMutableArray *a = [NSMutableArray array];
    MTFileType t = _item.type;
    NSString *ext = _item.name.pathExtension.lowercaseString;
    BOOL isArchive = [MTFileStore isArchivePath:_item.path];
    BOOL textish = (t == MTFileTypeText || t == MTFileTypePlist || [ext isEqualToString:@"sh"] ||
                    [ext isEqualToString:@"log"] || [ext isEqualToString:@"html"] || [ext isEqualToString:@"htm"] ||
                    [ext isEqualToString:@"json"] || [ext isEqualToString:@"xml"] || [ext isEqualToString:@"md"]);
    if (textish) [a addObject:@{@"title": @"编辑文本", @"sym": @"doc.text", @"cat": @"text", @"kind": @"text"}];
    if (isArchive) [a addObject:@{@"title": @"浏览压缩包", @"sym": @"archivebox", @"cat": @"archive", @"kind": @"archive"}];
    if (t == MTFileTypeImage) {
        [a addObject:@{@"title": @"查看图片", @"sym": @"photo", @"cat": @"image", @"kind": @"image"}];
        [a addObject:@{@"title": @"图标编辑", @"sym": @"app.badge", @"cat": @"image", @"kind": @"iconedit"}];
    }
    [a addObject:@{@"title": @"十六进制", @"sym": @"number", @"cat": @"text", @"kind": @"hex"}];
    if (t == MTFileTypeAudio) [a addObject:@{@"title": @"播放音乐", @"sym": @"music.note", @"cat": @"audio", @"kind": @"audio"}];
    if (t == MTFileTypeVideo) {
        [a addObject:@{@"title": @"播放视频", @"sym": @"play.rectangle", @"cat": @"video", @"kind": @"video"}];
        [a addObject:@{@"title": @"视频编辑", @"sym": @"timeline.selection", @"cat": @"video", @"kind": @"videoedit"}];
    }
    if ([ext isEqualToString:@"html"] || [ext isEqualToString:@"htm"])
        [a addObject:@{@"title": @"网页预览", @"sym": @"safari", @"cat": @"text", @"kind": @"html"}];
    if (!textish && !isArchive && t != MTFileTypeImage && t != MTFileTypeAudio && t != MTFileTypeVideo)
        [a addObject:@{@"title": @"查看文本", @"sym": @"doc.plaintext", @"cat": @"text", @"kind": @"viewtext"}];

    // 安卓 MT 的内置功能那一排（截图里的 Xml/Dex/Arsc/Apk/Apks/脚本/字体/签名/插件/网页/Svg/点九）
    [a addObjectsFromArray:@[
        @{@"title": @"Xml 功能", @"sym": @"chevron.left.forwardslash.chevron.right", @"cat": @"text", @"kind": @"xml"},
        @{@"title": @"Dex 功能", @"sym": @"01.square", @"cat": @"text", @"kind": @"dex"},
        @{@"title": @"Arsc 功能", @"sym": @"square.stack.3d.up", @"cat": @"text", @"kind": @"arsc"},
        @{@"title": @"Apk 信息", @"sym": @"cube.box", @"cat": @"other", @"kind": @"apkinfo"},
        @{@"title": @"Apks 功能", @"sym": @"shippingbox", @"cat": @"other", @"kind": @"apks"},
        @{@"title": @"Linux 脚本", @"sym": @"terminal", @"cat": @"text", @"kind": @"linuxscript"},
        @{@"title": @"查看字体", @"sym": @"textformat", @"cat": @"other", @"kind": @"font"},
        @{@"title": @"导入签名", @"sym": @"key", @"cat": @"other", @"kind": @"signature"},
        @{@"title": @"插件信息", @"sym": @"puzzlepiece.extension", @"cat": @"other", @"kind": @"plugin"},
        @{@"title": @"网页功能", @"sym": @"globe", @"cat": @"text", @"kind": @"web"},
        @{@"title": @"Svg 功能", @"sym": @"photo.artframe", @"cat": @"image", @"kind": @"svg"},
        @{@"title": @"点九编辑", @"sym": @"square.grid.3x3", @"cat": @"image", @"kind": @"dot9"},
        @{@"title": @"IPA 功能", @"sym": @"app.badge", @"cat": @"other", @"kind": @"ipa"},
        @{@"title": @"Dylib 反编译", @"sym": @"chevron.left.slash.chevron.right", @"cat": @"other", @"kind": @"dylibdis"},
    ]];

    NSMutableArray *sys = [NSMutableArray array];
    [sys addObject:@{@"title": @"系统打开菜单", @"sym": @"square.grid.2x2", @"cat": @"system", @"kind": @"systemopen"}];
    [sys addObject:@{@"title": @"分享", @"sym": @"square.and.arrow.up", @"cat": @"system", @"kind": @"share"}];
    [sys addObject:@{@"title": @"拷贝路径", @"sym": @"doc.on.clipboard", @"cat": @"system", @"kind": @"copypath"}];
    [sys addObjectsFromArray:MTThirdPartyAppsForPath(_item.path)];

    // 扩展注入的「打开方式」条目（mt_openWithItemsForPath:），用来把扩展自己的功能挂到这里
    NSArray *hookItems = [MTExtV2Store openWithItemsForPath:_item.path];
    NSMutableArray *hookExts = [NSMutableArray array];
    for (NSDictionary *it in hookItems) {
        NSMutableDictionary *m = [it mutableCopy];
        m[@"sym"] = it[@"sym"] ?: (it[@"icon"] ?: @"puzzlepiece.extension");
        m[@"desc"] = it[@"desc"] ?: @"由扩展提供";
        m[@"cat"] = @"extension";
        m[@"kind"] = @"extension";
        [hookExts addObject:m];
    }

    // 扩展专栏：扩展注册的编辑器（manifest.editors 里声明 format/name/icon）
    NSMutableArray *exts = [NSMutableArray array];
    NSString *fileExt = _item.isDirectory ? @"" : _item.path.pathExtension.lowercaseString;
    for (NSDictionary *r in [MTExtV2Store registeredEditors]) {
        NSArray *fmts = r[@"formats"];
        BOOL match = fileExt.length && [fmts containsObject:fileExt];
        NSMutableArray *shown = [NSMutableArray array];
        for (NSString *f in fmts) [shown addObject:[@"." stringByAppendingString:f]];
        [exts addObject:@{@"title": r[@"title"] ?: @"扩展编辑器",
                          @"sym": r[@"icon"] ?: @"pencil",
                          @"cat": r[@"cat"] ?: @"text",
                          @"kind": @"extension",
                          @"eid": r[@"eid"] ?: @"",
                          @"match": @(match),
                          @"desc": [shown componentsJoinedByString:@" "] ?: @""}];
    }
    if (fileExt.length) [exts sortUsingComparator:^NSComparisonResult(NSDictionary *x, NSDictionary *y) {
        BOOL mx = [x[@"match"] boolValue], my = [y[@"match"] boolValue];
        if (mx == my) return NSOrderedSame;
        return mx ? NSOrderedAscending : NSOrderedDescending;
    }];

    _allActions = [[[a arrayByAddingObjectsFromArray:sys] arrayByAddingObjectsFromArray:hookExts] arrayByAddingObjectsFromArray:exts];
}

#pragma mark 标签条

- (void)buildTabs {
    NSArray *titles = @[@"内置", @"系统建议", @"应用", @"扩展", @"文本", @"图片", @"视频", @"音频", @"全部"];
    _tabKeys = @[@"builtin", @"system", @"app", @"extension", @"text", @"image", @"video", @"audio", @"all"];
    CGFloat x = 8;
    CGFloat cw = CGRectGetWidth(_card.bounds);
    [_tabs removeFromSuperview];
    _tabs = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 56, cw, 40)];
    _tabs.showsHorizontalScrollIndicator = NO;
    _tabs.backgroundColor = UIColor.clearColor;
    [_card addSubview:_tabs];
    NSMutableArray *buttons = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
        NSString *s = titles[i];
        CGFloat w = [s sizeWithAttributes:@{NSFontAttributeName: [UIFont systemFontOfSize:15]}].width + 28;
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(x, 0, w, 38);
        [b setTitle:s forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:15];
        b.tag = i;
        [b addTarget:self action:@selector(tabTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_tabs addSubview:b];
        [buttons addObject:b];
        x += w;
    }
    _tabs.contentSize = CGSizeMake(x + 8, 40);
    _tabLine = [[UIView alloc] initWithFrame:CGRectMake(0, 38, 0, 2)];
    _tabLine.backgroundColor = [MTTheme accent];
    [_tabs addSubview:_tabLine];
    [self updateTabStyles];
}

- (void)updateTabStyles {
    NSInteger sel = [_tabKeys indexOfObject:_tab];
    if (sel == NSNotFound) sel = 0;
    CGFloat x = 8;
    for (UIView *v in _tabs.subviews) {
        if (![v isKindOfClass:[UIButton class]]) continue;
        UIButton *b = (UIButton *)v;
        BOOL on = (b.tag == sel);
        [b setTitleColor:(on ? [MTTheme accent] : [MTTheme textDim]) forState:UIControlStateNormal];
        CGFloat w = CGRectGetWidth(b.frame);
        if (on) {
            CGRect lf = _tabLine.frame;
            lf.origin.x = x + 10;
            lf.size.width = w - 20;
            _tabLine.frame = lf;
            [_tabs scrollRectToVisible:CGRectInset(b.frame, -40, 0) animated:YES];
        }
        x += w;
    }
    _tabLine.hidden = (sel == NSNotFound);
}

- (void)tabTapped:(UIButton *)b {
    _tab = _tabKeys[b.tag];
    [self updateTabStyles];
    [self renderGrid];
}

#pragma mark 网格

- (NSArray *)actionsForTab {
    if ([_tab isEqualToString:@"builtin"]) {
        NSMutableArray *m = [NSMutableArray array];
        for (NSDictionary *d in _allActions) if (![d[@"cat"] isEqualToString:@"system"] && ![d[@"cat"] isEqualToString:@"app"] && ![d[@"kind"] isEqualToString:@"extension"]) [m addObject:d];
        return m;
    }
    if ([_tab isEqualToString:@"system"]) {
        NSMutableArray *m = [NSMutableArray array];
        for (NSDictionary *d in _allActions) if ([d[@"cat"] isEqualToString:@"system"]) [m addObject:d];
        return m;
    }
    if ([_tab isEqualToString:@"extension"]) {
        NSMutableArray *m = [NSMutableArray array];
        for (NSDictionary *d in _allActions) if ([d[@"kind"] isEqualToString:@"extension"]) [m addObject:d];
        return m;
    }
    if ([_tab isEqualToString:@"all"]) return _allActions;
    NSMutableArray *m = [NSMutableArray array];
    for (NSDictionary *d in _allActions) if ([d[@"cat"] isEqualToString:_tab]) [m addObject:d];
    return m;
}

- (void)renderGrid {
    for (UIView *v in _grid.subviews) [v removeFromSuperview];
    NSArray *list = [self actionsForTab];
    if (_query.length) {
        list = [list filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *d, NSDictionary *b) {
            return [d[@"title"] localizedCaseInsensitiveContainsString:_query];
        }]];
    }
    _emptyLabel.hidden = list.count > 0;
    _emptyLabel.frame = CGRectMake(16, CGRectGetMinY(_grid.frame) + 40, CGRectGetWidth(_card.bounds) - 32, 44);
    [_card bringSubviewToFront:_emptyLabel];

    CGFloat cw = CGRectGetWidth(_card.bounds);
    CGFloat pad = 12;
    CGFloat colW = (cw - pad * 2) / 3.0;
    CGFloat cellH = 104, iconS = 58;
    for (NSInteger i = 0; i < (NSInteger)list.count; i++) {
        NSDictionary *d = list[i];
        NSInteger col = i % 3, row = i / 3;
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = CGRectMake(pad + col * colW, 8 + row * cellH, colW, cellH);
        b.tag = i;

        UIView *icon = [[UIView alloc] initWithFrame:CGRectMake((colW - iconS) / 2.0, 0, iconS, iconS)];
        UIImage *appIcon = d[@"icon"];
        icon.backgroundColor = appIcon ? UIColor.clearColor : MTTileColor(d[@"kind"]);
        icon.layer.cornerRadius = 13;
        icon.clipsToBounds = YES;
        icon.userInteractionEnabled = NO;
        CGRect glyphFrame = CGRectMake((iconS - 30) / 2.0, (iconS - 30) / 2.0, 30, 30);
        if (appIcon) glyphFrame = CGRectInset(icon.bounds, 3, 3);
        UIImageView *glyph = [[UIImageView alloc] initWithFrame:glyphFrame];
        glyph.image = appIcon ? appIcon : [[UIImage systemImageNamed:d[@"sym"]] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        glyph.tintColor = UIColor.whiteColor;
        glyph.contentMode = UIViewContentModeScaleAspectFit;
        [icon addSubview:glyph];
        [b addSubview:icon];

        UILabel *lab = [[UILabel alloc] initWithFrame:CGRectMake(0, iconS + 8, colW, 32)];
        lab.text = d[@"title"];
        lab.textAlignment = NSTextAlignmentCenter;
        lab.font = [UIFont systemFontOfSize:11.5];
        lab.textColor = [MTTheme text];
        lab.numberOfLines = 2;
        lab.userInteractionEnabled = NO;
        [b addSubview:lab];

        [MTMaterialRipple enableOnButton:b style:0];
        [b addTarget:self action:@selector(tileTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_grid addSubview:b];
    }
    NSInteger rows = (list.count + 2) / 3;
    _grid.contentSize = CGSizeMake(cw, MAX(CGRectGetHeight(_grid.bounds), 8 + rows * cellH));
}

#pragma mark 执行

- (void)tileTapped:(UIButton *)btn {
    NSArray *list = [self actionsForTab];
    if (_query.length) {
        list = [list filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *d, NSDictionary *b) {
            return [d[@"title"] localizedCaseInsensitiveContainsString:_query];
        }]];
    }
    if (btn.tag >= (NSInteger)list.count) return;
    NSDictionary *act = list[btn.tag];
    NSString *kind = act[@"kind"];
    // 大文件先问一句：内置预览是整份读进内存，几 MB 以上容易卡死/闪退
    __weak typeof(self) ws = self;
    [self guardLargeFile:act kind:kind then:^{
        [ws runAct:act kind:kind];
    }];
}

- (void)guardLargeFile:(NSDictionary *)act kind:(NSString *)kind then:(void (^)(void))go {
    if (!go) return;
    if ([kind isEqualToString:@"ipa"]) { go(); return; }   // 只读包信息，不整包载入
    NSString *path = _item.path;
    NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
    unsigned long long size = [attr[NSFileSize] unsignedLongLongValue];
    NSNumber *v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_bigfile_warn_mb"];
    double limitMB = v ? [v doubleValue] : 4.0;             // 0 = 关闭提醒
    if (limitMB <= 0 || size < (unsigned long long)(limitMB * 1024 * 1024)) { go(); return; }

    NSString *sizeText = [NSByteCountFormatter stringFromByteCount:(long long)size countStyle:NSByteCountFormatterCountStyleFile];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"文件比较大"
        message:[NSString stringWithFormat:@"「%@」有 %@，内置预览会整份读进内存，可能卡顿或闪退。\n\n要继续打开吗？", _item.name ?: path.lastPathComponent, sizeText]
        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"继续打开" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { go(); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)runAct:(NSDictionary *)act kind:(NSString *)kind {
    static NSSet *apkKinds = nil;
    static dispatch_once_t onceTok;
    dispatch_once(&onceTok, ^{
        apkKinds = [NSSet setWithArray:@[@"xml", @"dex", @"arsc", @"apkinfo", @"apks", @"linuxscript",
                                          @"font", @"signature", @"plugin", @"web", @"svg", @"dot9", @"ipa"]];
    });
    if ([kind isEqualToString:@"ipa"]) {
        UIViewController *vc = self.presentingViewController;
        while (vc && ![vc isKindOfClass:[MTFileViewController class]]) vc = vc.presentingViewController;
        MTFileViewController *host = (MTFileViewController *)vc;
        if (host) {
            [self dismissViewControllerAnimated:YES completion:^{ [host showIPAInfo:_item.path]; }];
        } else {
            [MTAlertCenter showWithTitle:@"IPA 功能" message:@"请在主界面里打开 IPA 使用。"];
        }
        return;
    }
    if ([apkKinds containsObject:kind]) {
        [MTApkTools runKind:kind item:_item host:self];
        return;
    }
    if ([kind isEqualToString:@"text"] || [kind isEqualToString:@"viewtext"]) {
        [self presentVC:[[MTTextViewerController alloc] initWithPath:_item.path]];
    } else if ([kind isEqualToString:@"hex"]) {
        [self presentVC:[[MTTextViewerController alloc] initWithPath:_item.path forceHex:YES]];
    } else if ([kind isEqualToString:@"image"]) {
        [self presentVC:[[MTImageViewerController alloc] initWithPath:_item.path]];
    } else if ([kind isEqualToString:@"audio"]) {
        [self presentVC:[[MTAudioPlayerController alloc] initWithPath:_item.path]];
    } else if ([kind isEqualToString:@"video"]) {
        AVPlayerViewController *av = [[AVPlayerViewController alloc] init];
        av.player = [AVPlayer playerWithURL:[NSURL fileURLWithPath:_item.path]];
        [self presentVC:av];
    } else if ([kind isEqualToString:@"html"]) {
        [self presentVC:[[MTWebViewController alloc] initWithPath:_item.path]];
    } else if ([kind isEqualToString:@"archive"]) {
        [self close];
        NSError *err = nil;
        NSArray *lines = [MTFileStore archiveListingAtPath:_item.path error:&err];
        if (!lines) return;
        NSString *text = [[lines subarrayWithRange:NSMakeRange(0, MIN(lines.count, 60))] componentsJoinedByString:@"\n"];
        if (lines.count > 60) text = [text stringByAppendingString:@"\n…（仅前 60 行）"];
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"压缩包内容" message:text preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
        [self.topmostVC presentViewController:ac animated:YES completion:nil];
    } else if ([kind isEqualToString:@"dylibdis"]) {
        [self presentVC:[[MTDylibDisasmVC alloc] initWithPath:_item.path]];
    } else if ([kind isEqualToString:@"iconedit"]) {
        NSString *path = _item.path;
        __weak typeof(self) ws = self;
        [self close];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            typeof(self) ss = ws; if (!ss) return;
            [ss presentVC:[[MTIconEditorController alloc] initWithPath:path]];
        });
    } else if ([kind isEqualToString:@"videoedit"]) {
        NSString *path = _item.path;
        __weak typeof(self) ws = self;
        [self close];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            typeof(self) ss = ws; if (!ss) return;
            [ss presentVC:[[MTVideoEditorController alloc] initWithPath:path]];
        });
    } else if ([kind isEqualToString:@"extension"]) {
        void (^hook)(NSString *) = act[@"handler"];
        if (hook) {
            NSString *path = _item.path;
            __weak typeof(self) ws = self;
            NSString *hookEid = act[@"eid"];
            [self close];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                typeof(self) ss = ws; if (!ss) return;
                @try { hook(path); } @catch (NSException *ex) {
                    [MTAlertCenter showWithTitle:@"扩展出错" message:[NSString stringWithFormat:@"%@: %@", ex.name, ex.reason ?: @""]];
                }
                if (hookEid.length) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        UIViewController *top = [UIApplication sharedApplication].keyWindow.rootViewController;
                        while (top.presentedViewController) top = top.presentedViewController;
                        if (top != [UIApplication sharedApplication].keyWindow.rootViewController)
                            MTExtSafetyWatchActiveController(top, hookEid);
                    });
                }
            });
            return;
        }
        NSString *eid = act[@"eid"];
        NSString *path = _item.path;
        NSString *fmt = path.pathExtension.lowercaseString;
        NSArray *formats = nil;
        for (NSDictionary *r in [MTExtV2Store registeredEditors]) if ([r[@"eid"] isEqualToString:eid]) formats = r[@"formats"];
        if (formats.count && ![formats containsObject:fmt]) {
            [MTAlertCenter showWithTitle:@"格式不匹配"
                                  message:[NSString stringWithFormat:@"%@ 只接管 %@，当前文件是 .%@。", act[@"title"] ?: @"该扩展", [formats componentsJoinedByString:@"/"], fmt.length ? fmt : @"无扩展名"]];
            return;
        }
        __weak typeof(self) ws = self;
        [self close];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIViewController *vc = [MTExtV2Store editorForPath:path preferExtension:eid];
            if (!vc) {
                [MTAlertCenter showWithTitle:@"扩展未响应" message:@"该扩展没有返回编辑器页面（可能已被禁用或加载失败）。"];
                return;
            }
            [ws presentVC:vc];
            NSString *edEid = [MTExtV2Store lastEditorExtensionID];
            if (edEid.length)
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    UIViewController *top = [UIApplication sharedApplication].keyWindow.rootViewController;
                    while (top.presentedViewController) top = top.presentedViewController;
                    MTExtSafetyWatchActiveController(top, edEid);
                });
        });
    } else if ([kind isEqualToString:@"thirdapp"]) {
        NSDictionary *meta = act;
        NSString *bid = [meta[@"bid"] copy];
        NSString *appName = [meta[@"title"] copy];
        NSString *path = [_item.path copy];
        [self close];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
            id ws = [wsCls performSelector:NSSelectorFromString(@"defaultWorkspace")];
            SEL sel = NSSelectorFromString(@"openURL:withOptions:error:");
            BOOL ok = NO;
            if (ws && [ws respondsToSelector:sel]) {
                NSMethodSignature *sig = [ws methodSignatureForSelector:sel];
                NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
                @try {
                inv.target = ws; inv.selector = sel;
                NSURL *url = [NSURL fileURLWithPath:path];
                NSDictionary *opts = @{@"LSApplicationIdentifier": bid, @"LSOpenInApplication": bid};
                NSError *err = nil;
                void *errPtr = &err;
                [inv setArgument:&url atIndex:2];
                [inv setArgument:&opts atIndex:3];
                [inv setArgument:&errPtr atIndex:4];
                [inv invoke];
                BOOL ret = NO;
                [inv getReturnValue:&ret];
                ok = ret;
                } @catch (NSException *e) { ok = NO; }
            }
            if (!ok) {
                // openURL 的 LSApplicationIdentifier 在真机上不保证把文件带过去：
                // 先把文件放进目标 App 的 Documents/Inbox，再拉 App（微信/QQ 等都能在「最近文件」里看到）
                BOOL delivered = MTDeliverFileToApp(bid, path);
                SEL act = NSSelectorFromString(@"openApplicationWithBundleID:");
                if (ws && [ws respondsToSelector:act]) { @try { [ws performSelector:act withObject:bid]; } @catch (NSException *e) {} }
                if (delivered) {
                    [MTAlertCenter showWithTitle:@"已交给应用"
                                          message:[NSString stringWithFormat:@"文件已放入 %@ 的 Documents/Inbox，在它的「文件」入口里打开即可。", appName ?: bid]];
                }
            }
            if (!ok) {
                // 退路：交给系统文档交互菜单，那里会列出所有能打开该类型的 App
                UIViewController *top = [UIApplication sharedApplication].keyWindow.rootViewController;
                while (top.presentedViewController) top = top.presentedViewController;
                UIDocumentInteractionController *dc = [UIDocumentInteractionController interactionControllerWithURL:[NSURL fileURLWithPath:path]];
                objc_setAssociatedObject(top.view, "mt_openwith_dc2", dc, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                if (![dc presentOpenInMenuFromRect:CGRectMake(top.view.bounds.size.width / 2, top.view.bounds.size.height / 2, 1, 1) inView:top.view animated:YES]) {
                    [MTAlertCenter showWithTitle:@"打不开" message:[NSString stringWithFormat:@"%@ 没有响应打开请求，可以试试「系统打开菜单」。", appName ?: @""]];
                }
            }
        });
    } else if ([kind isEqualToString:@"systemopen"]) {
        NSString *path = _item.path;
        UIViewController *host = self;
        [self close];
        // 等弹窗真正收掉再让系统菜单出现，否则 UIDocumentInteractionController 会静默失败
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIDocumentInteractionController *dc = [UIDocumentInteractionController interactionControllerWithURL:[NSURL fileURLWithPath:path]];
            UIView *hv = host.presentingViewController.view ?: [UIApplication sharedApplication].keyWindow.rootViewController.view;
            objc_setAssociatedObject(hv, "mt_openwith_dc", dc, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (![dc presentOpenInMenuFromRect:CGRectMake(0, 0, 1, 1) inView:hv animated:YES])
                [MTAlertCenter showWithTitle:@"没有可用的应用" message:@"系统认为没有其它 App 能打开这种文件。"];
        });
    } else if ([kind isEqualToString:@"share"]) {
        UIActivityViewController *vc = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:_item.path]] applicationActivities:nil];
        [self presentViewController:vc animated:YES completion:nil];
    } else if ([kind isEqualToString:@"copypath"]) {
        [UIPasteboard generalPasteboard].string = _item.path;
        [MTAlertCenter showWithTitle:@"已复制路径" message:_item.path];
    }
}

- (void)presentVC:(UIViewController *)vc {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:nav animated:YES completion:nil];
}

- (UIViewController *)topmostVC {
    UIViewController *vc = self;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

#pragma mark 搜索 / 帮助

- (void)toggleSearch {
    BOOL show = _searchField.hidden;
    _searchField.hidden = !show;
    if (show) {
        [_searchField becomeFirstResponder];
        _tabs.hidden = YES;
        CGRect gf = _grid.frame;
        gf.origin.y = 94;
        gf.size.height = CGRectGetHeight(_card.bounds) - 94 - 48;
        _grid.frame = gf;
    } else {
        _searchField.text = @"";
        _query = @"";
        [_searchField resignFirstResponder];
        _tabs.hidden = NO;
        CGRect gf = _grid.frame;
        gf.origin.y = 96;
        gf.size.height = CGRectGetHeight(_card.bounds) - 96 - 48;
        _grid.frame = gf;
        [self renderGrid];
    }
}

- (void)queryChanged:(UITextField *)tf {
    _query = tf.text ?: @"";
    [self renderGrid];
}

- (void)showHelp {
    NSString *msg = @"「内置」是 MT 自己的查看器；「系统建议」交给系统去挑能打开这个文件的 App；"
                    @"「文本 / 图片 / 视频 / 音频」按文件类型过滤内置能力；「全部」是两者合并。";
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"打开方式说明" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
    if (self.onClose) self.onClose();
}

@end
