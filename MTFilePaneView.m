#import "MTFileTypes.h"
#import <objc/message.h>
#import "MTFilePaneView.h"
#import "MTHaptic.h"
#import "MTMaterialRipple.h"
#import "MTCloudTask.h"
#import "MTDebEditorController.h"
#import "MTBuildFlags.h"
#import "MTShell.h"
#import "MTShell.h"
#import "MTFilzaScripts.h"
#import "MTZipEdit.h"
#import "MTSideFeatures.h"
#import <MobileCoreServices/MobileCoreServices.h>
#if __has_include(<UniformTypeIdentifiers/UniformTypeIdentifiers.h>)
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#endif
#import "MTAlertCenter.h"
#import "MTFileVectorIcon.h"
#import "MTFileStore.h"
#import <ImageIO/ImageIO.h>
#import "MTTheme.h"
#import "MTWQAccess.h"
#import "MTOpenWithController.h"
#import "MTToolsPanel.h"
#import "MTPropsPanel.h"
#import "MTExtV2.h"
#import "MTCompress.h"
#import "MTArchive.h"
#import <dlfcn.h>

// 文件列表 cell：应用标题/副标题左右偏移（设置可调）

// Files 风格：文件夹图标右下角叠一个小号 App 图标
static UIImage *MTFolderWithAppBadge(UIImage *folder, UIImage *app) {
    if (!app) return folder;
    CGSize size = folder ? folder.size : CGSizeMake(30, 30);
    if (size.width < 10) size = CGSizeMake(30, 30);
    CGFloat badge = 16;
    // 经典位图上下文：UIGraphicsImageRenderer 在部分环境会拉 CoreImage 上下文
    UIGraphicsBeginImageContextWithOptions(size, NO, 0);
    [folder drawInRect:CGRectMake(0, 0, size.width, size.height)];
    CGRect br = CGRectMake(size.width - badge - 1, size.height - badge - 1, badge, badge);
    UIBezierPath *clipPath = [UIBezierPath bezierPathWithRoundedRect:br cornerRadius:4];
    [clipPath addClip];
    [app drawInRect:br];
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out;
}

@interface MTFileCell : UITableViewCell
@end

@implementation MTFileCell
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat off = [MTTheme titleOffset];
    if (off == 0) return;
    CGRect tf = self.textLabel.frame;
    tf.origin.x += off;
    self.textLabel.frame = tf;
    CGRect df = self.detailTextLabel.frame;
    df.origin.x += off;
    self.detailTextLabel.frame = df;
}
@end


// 自定义 pan：touchesBegan（触摸按下瞬间）记录精确起点，
// 绕开系统 pan 的识别延迟（Began/shouldBegin 时手指已移动 ~10pt，导致起点/行漂移）
@interface MTMultiPanRecognizer : UIPanGestureRecognizer
@property (nonatomic, assign) CGPoint startPointInView;
@end

@implementation MTMultiPanRecognizer
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    UITouch *t = [touches anyObject];
    if (t) self.startPointInView = [t locationInView:self.view];   // 按下瞬间的精确位置
}
@end

// 私有 LaunchServices 方法签名（运行时自查，不存在就退回扫目录）
@interface NSObject (MTLSShim)
- (id)defaultWorkspace;
- (NSArray *)allApplications;
- (NSString *)bundleIdentifier;
- (NSURL *)bundleURL;
- (NSURL *)bundleContainerURL;
- (NSURL *)dataContainerURL;
- (NSDictionary *)groupContainerURLs;
@end

@interface MTFilePaneView () <UIGestureRecognizerDelegate, UIContextMenuInteractionDelegate>
@property (nonatomic, assign) CFAbsoluteTime suppressSelectUntil;
@property (nonatomic, assign) NSInteger animToken;   // 进场动画代次：并发 reload 时只让最新一次生效
@property (nonatomic, assign) BOOL animActive;
@property (nonatomic, assign) CGFloat animTotal;
@property (nonatomic, assign) NSInteger animFirstRow;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) MTFileItem *cloudPending;
@property (nonatomic, strong) UITapGestureRecognizer *paneTap;
@property (nonatomic, strong) UILongPressGestureRecognizer *multiPress;
@property (nonatomic, weak) UIView *pressGlow;
@property (nonatomic, strong) UIPanGestureRecognizer *multiPan;   // 按下直接左滑=多选（MT 原版）
@property (nonatomic, assign) CGPoint pressStart;
@property (nonatomic, strong) MTFileItem *pressItem;
@property (nonatomic, strong) UITableViewCell *pressCell;
@property (nonatomic, strong) UIView *mtRefreshHeader;
@property (nonatomic, strong) CAShapeLayer *mtRefreshArc;
@property (nonatomic, assign) BOOL mtRefreshing;
@property (nonatomic, assign) BOOL pressMenuShown;
@property (nonatomic, strong) NSMutableSet<NSString *> *recentGreenPaths;   // 刚压缩出的文件（绿色名字）
@property (nonatomic, assign) CGFloat mtRefreshProgress;
@property (nonatomic, assign) CGFloat mtRefreshRestoreInset;
@property (nonatomic, strong) CADisplayLink *mtRefreshLink;
@property (nonatomic, assign) CFTimeInterval mtRefreshLoopStart;
@property (nonatomic, assign) CGFloat mtRefreshLoopDepth;
@property (nonatomic, copy) NSString *mtZipCachePath;
@property (nonatomic, strong) NSArray *mtZipCacheEntries;
@property (nonatomic, assign) BOOL multiTriggered;
@property (nonatomic, strong) UIView *innerShadowView;   // 内阴影容器（副栏）
@property (nonatomic, strong) CAGradientLayer *shadowTop;
@property (nonatomic, strong) CAGradientLayer *shadowBottom;
@property (nonatomic, strong) CAGradientLayer *shadowLeft;
@property (nonatomic, strong) CAGradientLayer *shadowRight;
@property (nonatomic, strong) NSMutableArray<MTFileItem *> *filteredItems;
@property (nonatomic, strong) NSMutableArray<NSString *> *historyBack;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *mtScrollMemory;   // 每个路径记住滚动位置
@property (nonatomic, copy) NSString *mtScrollLastPath;
@property (nonatomic, strong) NSMutableArray<NSString *> *historyForward;
@property (nonatomic, assign) CFAbsoluteTime lastScrollTime;
@property (nonatomic, strong) UIDocumentInteractionController *docController; // 第三方 app 打开
@property (nonatomic, copy) NSString *searchQuery;
@property (nonatomic, assign) BOOL deepSearch;              // 搜索走「递归子目录」
@property (nonatomic, strong) NSArray<MTFileItem *> *deepResults;
@property (nonatomic, assign) NSInteger deepToken;
@property (nonatomic, copy) NSString *filterText;
@property (nonatomic, assign) BOOL sortByName;
@property (nonatomic, assign) BOOL sortDesc;          // 倒序（当前生效值）
@property (nonatomic, strong) MTFileItem *parentItem;
@property (nonatomic, strong) NSArray *androidMenuBlocks;
@property (nonatomic, strong) MTFileItem *androidMenuItem;
@end

@implementation MTFilePaneView
@synthesize filterText = _filterText;

- (UITableView *)tableView { return _tableView; }

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [MTTheme panel];
        _historyBack = [NSMutableArray array];
        _historyForward = [NSMutableArray array];
        [self buildTable];
        __weak typeof(self) ws = self;
        [[MTCloudTask shared] addObserver:self block:^(NSString *path) { [ws cloudTaskChanged:path]; }];
    }
    return self;
}

#pragma mark - Views

- (void)buildShadow {
    _innerShadowView = [[UIView alloc] initWithFrame:CGRectZero];
    _innerShadowView.userInteractionEnabled = NO;   // 不挡触摸/滚动
    _shadowTop    = [CAGradientLayer layer];
    _shadowBottom = [CAGradientLayer layer];
    _shadowLeft   = [CAGradientLayer layer];
    _shadowRight  = [CAGradientLayer layer];
    UIColor *black = [UIColor colorWithWhite:0 alpha:[MTTheme shadowDepth]];
    UIColor *clear = [UIColor colorWithWhite:0 alpha:0.0];
    _shadowTop.colors    = @[(id)black.CGColor, (id)clear.CGColor];
    _shadowBottom.colors = @[(id)clear.CGColor, (id)black.CGColor];
    _shadowLeft.colors   = @[(id)black.CGColor, (id)clear.CGColor];
    _shadowRight.colors  = @[(id)clear.CGColor, (id)black.CGColor];
    _shadowTop.startPoint = CGPointMake(0.5, 0); _shadowTop.endPoint = CGPointMake(0.5, 1);
    _shadowBottom.startPoint = CGPointMake(0.5, 0); _shadowBottom.endPoint = CGPointMake(0.5, 1);
    _shadowLeft.startPoint = CGPointMake(0, 0.5); _shadowLeft.endPoint = CGPointMake(1, 0.5);
    _shadowRight.startPoint = CGPointMake(0, 0.5); _shadowRight.endPoint = CGPointMake(1, 0.5);
    [_innerShadowView.layer addSublayer:_shadowTop];
    [_innerShadowView.layer addSublayer:_shadowBottom];
    [_innerShadowView.layer addSublayer:_shadowLeft];
    [_innerShadowView.layer addSublayer:_shadowRight];
    _innerShadowView.hidden = self.isPrimary;   // 副栏（非主栏）阴影启动即显示
    [self addSubview:_innerShadowView];
}

- (void)buildTable {
    [self buildShadow];
    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.backgroundColor = [MTTheme isGlass] ? [UIColor clearColor] : [MTTheme cell];
    UIView *bgv = [[UIView alloc] initWithFrame:CGRectZero];
    bgv.backgroundColor = [MTTheme cell];
    _tableView.backgroundView = bgv;
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    _tableView.separatorInset = UIEdgeInsetsZero;                          // inset 0，整行宽
    _tableView.layoutMargins = UIEdgeInsetsZero;
    _tableView.rowHeight = [MTTheme rowHeight];
    [self addSubview:_tableView];
    if (_innerShadowView.superview) [_innerShadowView removeFromSuperview];
    [self addSubview:_innerShadowView];   // 内阴影盖在列表之上（不接收触摸）

    // 点击列表任意处（行交给 didSelectRow，打开文件本身也会设主栏）→ 切换主文件夹，无弹窗
    _paneTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(paneTapped)];
    _paneTap.delegate = self;
    _paneTap.cancelsTouchesInView = NO;   // 关键：不吞掉 cell 的触摸（否则点不了行）
    [_tableView addGestureRecognizer:_paneTap];

    [self rebuildMultiGestures];
}

// 多选手势方式：0=左滑多选+长按菜单（默认，MT 原版完整交互） 1=仅长按菜单（无左滑）
// 多选滑动方向：mt_multisel_dir 0=左滑触发 1=右滑触发
- (NSInteger)multiSelDir {
    NSNumber *v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_multisel_dir"];
    return v ? [v integerValue] : 0;
}

// 多选滑动动画：mt_multisel_anim 关掉后行不跟手移动，只保留触发时的蓝色高亮
- (BOOL)multiSelAnim {
    NSNumber *v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_multisel_anim"];
    return v ? [v boolValue] : YES;
}
// 手势调试日志：设置里打开后把每个手势状态追加到 /var/mobile/Documents/mt_gesture.log
- (void)logGesture:(NSString *)msg {
    NSNumber *dbg = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_gesture_debug"];
    if (!dbg || ![dbg boolValue]) return;
    NSString *path = @"/var/mobile/Documents/mt_gesture.log";
    NSString *line = [NSString stringWithFormat:@"%@ | mode=%ld | %@\n", [NSDate date], (long)[self multiSelMode], msg];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!fh) {
        [line writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    } else {
        [fh seekToEndOfFile];
        [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
        [fh closeFile];
    }
}

- (NSInteger)multiSelMode {
    NSNumber *v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_multisel_mode"];
    return v ? [v integerValue] : 0;
}

- (void)rebuildMultiGestures {
    if (_multiPan)   { [_tableView removeGestureRecognizer:_multiPan];   _multiPan = nil; }
    if (_multiPress) { [_tableView removeGestureRecognizer:_multiPress]; _multiPress = nil; }
    // 多选统一走左滑（tableView 级 pan + 自定义子类精确按下起点）
    _multiPan = [[MTMultiPanRecognizer alloc] initWithTarget:self action:@selector(handleMultiPan:)];
    _multiPan.delegate = self;
    _multiPan.cancelsTouchesInView = NO;
    [_tableView addGestureRecognizer:_multiPan];
    // 长按菜单样式 1=安卓还原 → 自建长按手势弹两列面板；0=iOS 上下文 → 由系统 UIContextMenuInteraction 处理，不建手势
    if ([self longPressStyle] == 1) {
        _multiPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleMultiPress:)];
        _multiPress.minimumPressDuration = 0.35;
        _multiPress.cancelsTouchesInView = YES;   // 长按弹菜单时不要再触发"打开文件"
        [_tableView addGestureRecognizer:_multiPress];
    }
}

// 长按菜单样式：0=iOS 上下文菜单（UIContextMenuInteraction） 1=安卓还原两列菜单
- (NSInteger)longPressStyle {
    NSNumber *v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_longpress_style"];
    return v ? [v integerValue] : 0;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _tableView.frame = self.bounds;
    [self setupMTRefresh];
    [self layoutShadow];
}

- (void)layoutShadow {
    const CGFloat d = [MTTheme shadowBlur];   // 内阴影扩散度
    CGRect b = self.bounds;
    _shadowTop.frame    = CGRectMake(0, 0, b.size.width, d);
    _shadowBottom.frame = CGRectMake(0, b.size.height - d, b.size.width, d);
    _shadowLeft.frame   = CGRectMake(0, 0, d, b.size.height);
    _shadowRight.frame  = CGRectMake(b.size.width - d, 0, d, b.size.height);
    _innerShadowView.frame = b;
}

#pragma mark - Multi select

- (void)setMultiSelectMode:(BOOL)multiSelectMode {
    _multiSelectMode = multiSelectMode;
}

#pragma mark - Navigation history

- (void)pushHistory {
    if (!self.currentDirectory) return;
    if (self.historyBack.lastObject && [self.historyBack.lastObject isEqualToString:self.currentDirectory]) return;
    [self.historyBack addObject:self.currentDirectory];
    if (self.historyBack.count > 100) [self.historyBack removeObjectAtIndex:0];
    [self.historyForward removeAllObjects];
}

- (void)goBack {
    if (!self.historyBack.count) return;
    NSString *prev = self.historyBack.lastObject;
    [self.historyBack removeLastObject];
    if (self.currentDirectory) [self.historyForward addObject:self.currentDirectory];
    self.currentDirectory = prev;
    self.enterAnimated = YES;   // 历史后退同样逐行出现
    [self reloadData];
}

- (void)goForward {
    if (!self.historyForward.count) return;
    NSString *next = self.historyForward.lastObject;
    [self.historyForward removeLastObject];
    if (self.currentDirectory) [self.historyBack addObject:self.currentDirectory];
    self.currentDirectory = next;
    [self reloadData];
}

- (BOOL)canGoUp {
    if ([self.currentDirectory hasPrefix:@"zipv://"]) return YES;
    if (self.searchQuery.length) return YES;
    return !([self.currentDirectory isEqualToString:@"/"] || self.currentDirectory.length == 0);
}

- (void)goUp {
    [self clearNewFileMarks];
    if ([self.currentDirectory hasPrefix:@"zipv://"]) {
        [self pushHistory];
        NSString *inner = [MTFilePaneView zipInnerOfVirtual:self.currentDirectory];
        if (!inner.length && self.mtZipReturnPath.length) {
            // 退到压缩包根：回到打开压缩包之前的位置（压缩包套娃时是外层压缩包内目录，不是临时目录）
            self.currentDirectory = self.mtZipReturnPath;
            self.mtZipReturnPath = nil;
        } else {
            self.currentDirectory = [MTFilePaneView virtualParentOf:self.currentDirectory];
        }
        self.enterAnimated = YES;
        [self reloadData];
        return;
    }
    if (self.mtZipTempPath.length && [self.currentDirectory isEqualToString:self.mtZipTempPath]) {
        // 临时解压兜底目录的“上一级”= 压缩包本来所在的目录，避免掉进 /var/mobile/Documents/MTFile/.tmp
        self.mtZipTempPath = nil;
        [self pushHistory];
        self.currentDirectory = self.mtZipReturnPath.length ? self.mtZipReturnPath : [MTFilePaneView zipParentFallback];
        self.mtZipReturnPath = nil;
        self.enterAnimated = YES;
        [self reloadData];
        return;
    }
    if (self.searchQuery.length) { [self exitSearch]; return; }   // 搜索中：返回上一级=退出搜索
    if ([self.currentDirectory isEqualToString:@"/"]) return;
    [self pushHistory];
    NSString *lsRoot = MTLocalStorageRoot();
    BOOL isAppFolder = NO;
    for (NSDictionary *f in MTSharedAppDocuments()) {
        if ([self.currentDirectory isEqualToString:f[@"path"]]) { isAppFolder = YES; break; }
    }
    if (isAppFolder && lsRoot.length) {
        self.currentDirectory = lsRoot;   // 应用 Documents 的“上级”是我的 iPhone，而不是它的容器目录
        self.enterAnimated = YES;
        [self reloadData];
        return;
    }
    self.currentDirectory = [self.currentDirectory stringByDeletingLastPathComponent];
    self.enterAnimated = YES;   // 返回上一级同样逐行出现
    [self reloadData];
}

- (void)refresh {
    self.enterAnimated = YES;   // 三点菜单/长按菜单刷新也要从上到下依次出现
    [self reloadData];
}

- (void)markNewFileAndReload:(NSString *)path {
    if (!path.length) return;
    if (!self.recentGreenPaths) self.recentGreenPaths = [NSMutableSet set];
    [self.recentGreenPaths addObject:path];
    self.enterAnimated = YES;   // 从上到下依次出现
    [self reloadData];
}

- (void)markNewFilesAndReload:(NSArray<NSString *> *)paths {
    if (!paths.count) return;
    if (!self.recentGreenPaths) self.recentGreenPaths = [NSMutableSet set];
    for (NSString *p in paths) if (p.length) [self.recentGreenPaths addObject:p];
    self.enterAnimated = YES;
    [self reloadData];
}

- (void)clearNewFileMarks {
    [self.recentGreenPaths removeAllObjects];
}

- (void)gotoPath:(NSString *)path {
    [self clearNewFileMarks];
    [self pushHistory];
    self.currentDirectory = path;
    [self reloadData];
}

#pragma mark - Actions

- (void)paneTapped {
    // 点击列表任意处（行交给 didSelectRow，打开文件本身也会设主栏）→ 切换主文件夹，无弹窗
    [self.delegate paneDidRequestPrimary:self];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    // multiPan 与列表滚动同时识别：消除识别延迟（起点用 touchesBegan 精确记录）
    // 方向由 handler 仲裁：纵向=滚动（纯忽略放行），横向左=多选，互不干扰
    if ((g == self.multiPan && other == self.tableView.panGestureRecognizer) ||
        (g == self.tableView.panGestureRecognizer && other == self.multiPan)) return YES;
    return NO;
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g {
    // 列表正在滚动/惯性滑动时不识别左滑，保证滚动流畅（静止后才能左滑多选）
    if (g == self.multiPan && (self.tableView.dragging || self.tableView.decelerating)) {
        return NO;
    }
    if (g == self.multiPan) {
        // 起点必须在普通行上（不能是 ".."），且不在边缘返回区内；方向由 handler 在移动后仲裁
        CGPoint p = [g locationInView:self.tableView];
        NSIndexPath *ip = [self.tableView indexPathForRowAtPoint:p];
        if (!ip || ip.row >= self.filteredItems.count) return NO;
        MTFileItem *it = self.filteredItems[ip.row];
        return it != self.parentItem;
    }
    if (g == self.paneTap) {
        // 点在行上 → 交给 didSelectRow；空白处 → 切主栏
        CGPoint p = [g locationInView:self.tableView];
        if ([self.tableView indexPathForRowAtPoint:p]) return NO;
        return YES;
    }
    return YES;
}

#pragma mark - Animations（安卓风格按压/返回动画）

- (void)animateBack {
    [self animateRowsIn];
}

- (void)showPaneMenu {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:self.currentDirectory message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"刷新" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self refresh]; }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"搜索" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self.delegate pane:self requestSearchInDirectory:self.currentDirectory];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"排序方式" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self.delegate pane:self requestSortInDirectory:self.currentDirectory];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:self.hiddenFilesVisible ? @"隐藏隐藏文件" : @"显示隐藏文件" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        self.hiddenFilesVisible = !self.hiddenFilesVisible;
        [self reloadData];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"新建文件夹" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self.delegate pane:self requestNewFolderInDirectory:self.currentDirectory];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:self.multiSelectMode ? @"退出多选" : @"多选" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self toggleMultiSelect];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"交换窗口" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self.delegate paneDidRequestSwap:self];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"同步到另一窗口" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self.delegate paneDidRequestSync:self];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    UIViewController *host = self.window.rootViewController;
    while (host.presentedViewController) host = host.presentedViewController;
    [host presentViewController:ac animated:YES completion:nil];
}

- (void)toggleMultiSelect {
    self.multiSelectMode = !self.multiSelectMode;
    if (!self.multiSelectMode) {
        for (MTFileItem *it in self.items) it.selected = NO;
    }
    [self applyFilterAndSort];
    [self.tableView reloadData];
}

#pragma mark - 主题刷新

- (void)applyTheme {
    self.tableView.rowHeight = [MTTheme rowHeight];
    [self setIsPrimary:self.isPrimary];   // 重设主/副（刷新内阴影强度）
    [self.tableView reloadData];
    self.backgroundColor = [MTTheme panel];
    self.tableView.backgroundColor = [MTTheme isGlass] ? [UIColor clearColor] : [MTTheme cell];
    if (!self.tableView.backgroundView) {
        UIView *bgv = [[UIView alloc] initWithFrame:CGRectZero];
        bgv.backgroundColor = [MTTheme cell];
        self.tableView.backgroundView = bgv;
    }
    self.tableView.backgroundView.backgroundColor = [MTTheme cell];
    self.tableView.separatorColor = [MTTheme separator];
    [self setIsPrimary:self.isPrimary];   // 重刷边框/阴影配色
    [self reloadData];
    [self rebuildMultiGestures];
    // B9：FAB 主题刷新（红底固定，菜单卡片面随 panel）
}

#pragma mark - 压缩包 / 第三方打开

- (void)viewArchive:(MTFileItem *)item {
    NSError *err = nil;
    NSArray *lines = [MTFileStore archiveListingAtPath:item.path error:&err];
    if (!lines) {
        [self.delegate pane:self requestShowProperties:item];  // 兜底
        return;
    }
    NSString *text = [[lines subarrayWithRange:NSMakeRange(0, MIN(lines.count, 60))] componentsJoinedByString:@"\n"];
    if (lines.count > 60) text = [text stringByAppendingString:@"\n…（仅显示前 60 行）"];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"压缩包内容" message:text preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
    UIViewController *vc = [self.delegate performSelector:@selector(topVC)];
    [vc presentViewController:ac animated:YES completion:nil];
}

- (void)extractArchive:(MTFileItem *)item {
    NSString *name = item.name.stringByDeletingPathExtension;
    NSString *dir = [item.path.stringByDeletingLastPathComponent stringByAppendingPathComponent:name];
    NSError *err = nil;
    if ([MTFileStore extractArchiveAtPath:item.path toDirectory:dir error:&err]) {
        [self reloadData];
        [self.delegate pane:self didOpenDirectory:self.currentDirectory];
    } else {
        [MTAlertCenter showWithTitle:@"解压失败" message:err.localizedDescription];
    }
}

// 带密码解压：口令写进全局，失败就提示口令错
- (void)extractArchiveWithPassword:(MTFileItem *)item {
    UIViewController *host = [self.delegate performSelector:@selector(topVC)];
    while (host.presentedViewController) host = host.presentedViewController;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"带密码解压"
                                                               message:@"加密的 zip / 7z / rar 需要口令"
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"压缩包口令";
        tf.secureTextEntry = NO;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"解压" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *pw = ac.textFields.firstObject.text;
        MTArchiveSetPassphrase(pw.length ? pw : nil);
        NSString *name = item.name.stringByDeletingPathExtension;
        NSString *dir = [item.path.stringByDeletingLastPathComponent stringByAppendingPathComponent:name];
        NSError *err = nil;
        // 加密包优先走 libarchive（支持 AES / ZipCrypto），内置 zip 解压不认口令
        BOOL ok = MTArchiveExtractAll(item.path, dir, &err);
        MTArchiveSetPassphrase(nil);
        if (ok) {
            [self reloadData];
            [self.delegate pane:self didOpenDirectory:self.currentDirectory];
        } else {
            [MTAlertCenter showWithTitle:@"解压失败" message:err.localizedDescription ?: @"口令错误或压缩包损坏"];
        }
    }]];
    [host presentViewController:ac animated:YES completion:nil];
}

- (void)testArchiveItem:(MTFileItem *)item {
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        NSString *report = MTArchiveTestArchive(item.path);
        dispatch_async(dispatch_get_main_queue(), ^{
            [MTAlertCenter showWithTitle:@"压缩包测试" message:report];
        });
    });
}

// 把压缩包内条目导出到临时目录，返回可被系统 / 编辑器打开的真实路径（读不出来返回 nil）
- (NSString *)exportVirtualItemToTemp:(MTFileItem *)item {
    NSString *zip = [MTFilePaneView zipPathOfVirtual:self.currentDirectory];
    if (!zip.length) return nil;
    NSString *inner = [MTFilePaneView zipInnerOfVirtual:self.currentDirectory];
    inner = [inner stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
    NSString *full = inner.length ? [inner stringByAppendingFormat:@"/%@", item.name] : item.name;
    NSData *data = MTArchiveReadEntryAt(zip, full);
    if (!data.length) {   // 兜底：按文件名后缀匹配（老包中央目录名不规范时）
        data = MTZipReadEntryNamed(zip, item.name);
    }
    if (!data.length) return nil;
    // 无沙盒越狱 App 下 NSTemporaryDirectory() 不可写，统一用已验证可写的 Documents/MTFile/.tmp
    NSString *dir = @"/var/mobile/Documents/MTFile/.tmp/mtzip-preview";
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *safeName = [item.name stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
    if (!safeName.length) safeName = @"item";
    NSString *dst = [dir stringByAppendingPathComponent:safeName];
    if ([[NSFileManager defaultManager] fileExistsAtPath:dst]) {   // 同名先加随机后缀，避免互相覆盖
        NSString *base = dst.lastPathComponent.stringByDeletingPathExtension;
        NSString *ext = dst.pathExtension;
        NSString *n = [NSString stringWithFormat:@"%@-%08x.%@", base, (unsigned)arc4random(), ext];
        dst = [dir stringByAppendingPathComponent:n];
    }
    if (![data writeToFile:dst options:NSDataWritingAtomic error:NULL]) return nil;
    return dst;
}

- (BOOL)isArchiveName:(NSString *)name {
    NSString *e = name.pathExtension.lowercaseString;
    return [@[@"zip", @"ipa", @"tipa", @"deb", @"tar", @"gz", @"tgz", @"bz2", @"xz", @"7z", @"rar"] containsObject:e];
}

- (NSString *)currentVirtualDisplay {
    NSString *zip = [MTFilePaneView zipPathOfVirtual:self.currentDirectory];
    NSString *inner = [MTFilePaneView zipInnerOfVirtual:self.currentDirectory];
    if (!zip.length) return @"";
    NSString *base = zip.lastPathComponent;
    return inner.length ? [base stringByAppendingFormat:@"/%@", inner] : base;
}


#pragma mark - 压缩包内解压

- (NSString *)virtualExtractRootForZip:(NSString *)zip {
    NSString *base = zip.lastPathComponent.stringByDeletingPathExtension;
    if (!base.length) base = @"解压结果";
    return [zip.stringByDeletingLastPathComponent stringByAppendingPathComponent:base];
}

- (void)extractVirtualItem:(MTFileItem *)item toRoot:(NSString *)root {
    NSString *zip = [MTFilePaneView zipPathOfVirtual:self.currentDirectory];
    if (!zip.length || !root.length) return;
    NSString *clean = [root stringByStandardizingPath];
    if ([clean hasSuffix:@"/"]) clean = [clean substringToIndex:clean.length - 1];
    [self ensureZipPasswordThen:^(BOOL ok) {
        if (!ok) return;
        if ([self.delegate respondsToSelector:@selector(pane:extractVirtualItems:fromZip:toDir:preserveInnerPath:)]) {
            [self.delegate pane:self extractVirtualItems:@[item] fromZip:zip toDir:clean preserveInnerPath:YES];
        }
    }];
}

// 「解压到当前目录」= 当前目录/压缩包名/条目在包内的相对路径（与 MT 安卓版一致）
- (void)extractVirtualItemHere:(MTFileItem *)item {
    NSString *zip = [MTFilePaneView zipPathOfVirtual:self.currentDirectory];
    if (!zip.length) return;
    [self extractVirtualItem:item toRoot:[self virtualExtractRootForZip:zip]];
}

// 「解压到…」：给一个可编辑的目标目录
- (void)askExtractVirtualItem:(MTFileItem *)item {
    NSString *zip = [MTFilePaneView zipPathOfVirtual:self.currentDirectory];
    if (!zip.length) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"解压到…"
        message:@"会按包内相对路径建子目录；点「用副窗口目录」可解到另一栏当前目录。"
        preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = [self virtualExtractRootForZip:zip];
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
        tf.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    if (self.peerDirectory.length && ![self.peerDirectory hasPrefix:@"zipv://"]) {
        [ac addAction:[UIAlertAction actionWithTitle:@"用副窗口目录" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self extractVirtualItem:item toRoot:self.peerDirectory];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *p = ac.textFields.firstObject.text ?: @"";
        p = [p stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (!p.length) return;
        [self extractVirtualItem:item toRoot:p];
    }]];
    UIViewController *host = self.window.rootViewController;
    while (host.presentedViewController) host = host.presentedViewController;
    [host presentViewController:ac animated:YES completion:nil];
}

// 加密包：没有口令时先问；已问过（含用户放弃）则不再重复弹
- (void)ensureZipPasswordThen:(void (^)(BOOL ok))then {
    NSString *zip = [MTFilePaneView zipPathOfVirtual:self.currentDirectory];
    if (!zip.length || !MTArchiveIsEncrypted(zip) || MTArchivePassphrase().length) { if (then) then(YES); return; }
    UIViewController *host = [self.delegate isKindOfClass:[UIViewController class]] ? (UIViewController *)self.delegate : self.window.rootViewController;
    MTPromptArchivePassword(zip, host, ^(BOOL ok) { if (then) then(ok); });
}

- (void)previewVirtualFile:(MTFileItem *)item {
    NSString *zipNow = [MTFilePaneView zipPathOfVirtual:self.currentDirectory];
    if (zipNow.length && MTArchiveIsEncrypted(zipNow) && !MTArchivePassphrase().length) {
        [self ensureZipPasswordThen:^(BOOL ok) { if (ok) [self previewVirtualFile:item]; }];
        return;
    }
    // 压缩包内再套压缩包：先导出内层包，再当压缩包打开（顶栏仍显示 外层.zip/内层.zip）
    if ([self isArchiveName:item.name]) {
        NSString *tmp = [self exportVirtualItemToTemp:item];
        if (!tmp) {
            [MTAlertCenter showWithTitle:@"无法打开" message:@"这个压缩包读不出来：可能已加密、是分卷，或压缩算法不支持。"];
            return;
        }
        NSString *outer = self.displayPathOverride.length ? self.displayPathOverride : [self currentVirtualDisplay];
        self.pendingDisplayPath = outer.length ? [outer stringByAppendingFormat:@"/%@", item.name] : item.name;
        [self.delegate pane:self didOpenItem:[MTFileItem itemWithPath:tmp]];
        return;
    }
    if ((item.type == MTFileTypeText || item.type == MTFileTypePlist || item.type == MTFileTypeOther) &&
        [self.delegate respondsToSelector:@selector(pane:editVirtualItem:)]) {
        // 文本类：编辑后可询问写回压缩包
        [self.delegate pane:self editVirtualItem:item];
        return;
    }
    NSString *tmp = [self exportVirtualItemToTemp:item];
    if (!tmp) {
        [MTAlertCenter showWithTitle:@"无法预览" message:@"这个条目读不出来：可能已加密、是分卷，或压缩算法不支持（如 zstd/ppmd）。"];
        return;
    }
    MTFileItem *tmpItem = [MTFileItem itemWithPath:tmp];
    if (self.delegate) [self.delegate pane:self didOpenItem:tmpItem];
}


- (void)compressItem:(MTFileItem *)item {
    [self compressItems:@[item]];
}

// Filos duplicateFile：同目录复制副本（name_copy.ext，重复自动加数字）
- (void)duplicateItem:(MTFileItem *)item {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = item.path.stringByDeletingLastPathComponent;
    NSString *base = item.name.stringByDeletingPathExtension;
    NSString *ext = item.name.pathExtension;
    NSString *dst = nil;
    for (NSInteger i = 1; i < 999; i++) {
        NSString *candidate = ext.length ? [NSString stringWithFormat:@"%@_copy%ld.%@", base, (long)i, ext]
                                         : [NSString stringWithFormat:@"%@_copy%ld", base, (long)i];
        NSString *p = [dir stringByAppendingPathComponent:candidate];
        if (![fm fileExistsAtPath:p]) { dst = p; break; }
    }
    if (!dst) { [MTAlertCenter showWithTitle:@"复制副本失败" message:@"找不到可用文件名"]; return; }
    NSError *err = nil;
    if ([fm copyItemAtPath:item.path toPath:dst error:&err]) {
        [self reloadData];
        [MTAlertCenter showWithTitle:@"已创建副本" message:dst.lastPathComponent];
    } else {
        [MTAlertCenter showWithTitle:@"复制副本失败" message:err.localizedDescription];
    }
}

// Filos copyFileToClipboard：文件数据 + UTI 写入系统剪贴板
- (void)copyToClipboard:(MTFileItem *)item {
    NSData *data = [NSData dataWithContentsOfFile:item.path];
    if (!data) { [MTAlertCenter showWithTitle:@"复制失败" message:@"无法读取文件"]; return; }
    NSString *uti = @"public.data";
    NSString *ext = item.path.pathExtension.lowercaseString;
    if (ext.length) {
        UTType *ut = [UTType typeWithFilenameExtension:ext];   // iOS14+ 现代 API（替代已在 iOS15 移除的 UTTypeCreatePreferredIdentifierForTag）
        if (ut.identifier) { uti = ut.identifier; }
    }
    [[UIPasteboard generalPasteboard] setData:data forPasteboardType:uti];
    [MTAlertCenter showWithTitle:@"已复制到剪贴板" message:[NSString stringWithFormat:@"%@（%@）", item.name, uti]];
}

- (void)openInOtherApp:(MTFileItem *)item {
    NSURL *url = [NSURL fileURLWithPath:item.path];
    self.docController = [UIDocumentInteractionController interactionControllerWithURL:url];
    [self.docController presentOpenInMenuFromRect:CGRectMake(self.bounds.size.width/2, self.bounds.size.height/2, 1, 1)
                                           inView:self animated:YES];
}

#pragma mark - 多选手势 / 长按菜单

// 按下直接向左滑：行跟随手指 → 超过 24pt 进入多选（弹回 + 蓝色渐变 0.3s）
- (void)handleMultiPan:(UIPanGestureRecognizer *)g {
    CGPoint now = [g locationInView:self.tableView];
    switch (g.state) {
        case UIGestureRecognizerStateBegan: {
            // 用 touchesBegan 记录的精确按下位置（非系统延迟后的当前位置）
            if ([g isKindOfClass:[MTMultiPanRecognizer class]]) {
                self.pressStart = ((MTMultiPanRecognizer *)g).startPointInView;
            } else {
                self.pressStart = now;
            }
            NSIndexPath *ip = [self.tableView indexPathForRowAtPoint:self.pressStart];
            MTFileItem *item = nil;
            if (ip && ip.row < self.filteredItems.count) {
                MTFileItem *cand = self.filteredItems[ip.row];
                if (cand != self.parentItem) item = cand;
            }
            self.pressCell = item ? [self.tableView cellForRowAtIndexPath:ip] : nil;
            self.multiTriggered = NO;
            [self logGesture:[NSString stringWithFormat:@"panBegan pressStart=(%.1f,%.1f) row=%ld item=%@",
                              self.pressStart.x, self.pressStart.y,
                              (long)(ip ? ip.row : -1), item.name ?: @"nil"]];
            break;
        }
        case UIGestureRecognizerStateChanged: {
            if (self.multiTriggered) return;
            if (!self.pressCell) return;   // 起点行已重建，放弃跟随避免串行
            CGFloat dx = now.x - self.pressStart.x;   // 精确起点算位移（MTMultiPanRecognizer.touchesBegan 记录）
            CGFloat dy = now.y - self.pressStart.y;
            [self logGesture:[NSString stringWithFormat:@"  panChanged now=(%.1f,%.1f) dx=%.1f dy=%.1f", now.x, now.y, dx, dy]];
            if (fabs(dy) > fabs(dx) * 1.2) {   // 纵向主导 → 纯忽略（不动 transform、不重置手势），滚动交给 scrollView
                [self logGesture:@"  →纵向忽略"];
                return;
            }
            BOOL anim = [self multiSelAnim];
            // 左右滑都可以触发多选（不再限制方向）
            if (anim) self.pressCell.contentView.transform = CGAffineTransformMakeTranslation(MAX(MIN(dx, 40), -40), 0);
            if (fabs(dx) > [self currentMultiSelDist]) {
                [self doTriggerMultiSelect];
            }
            break;
        }
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled: {
            UITableViewCell *cell = self.pressCell;
            [UIView animateWithDuration:0.30 animations:^{
                cell.contentView.transform = CGAffineTransformIdentity;
            }];
            self.pressCell = nil;
            break;
        }
        default: break;
    }
}


- (void)showPressGlowOnCell:(UITableViewCell *)cell {
    [self fadeOutPressGlow];
    if (!cell) return;
    UIView *glow = [[UIView alloc] initWithFrame:cell.contentView.bounds];
    glow.backgroundColor = [UIColor whiteColor];
    glow.alpha = 0;
    glow.userInteractionEnabled = NO;
    glow.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [cell.contentView addSubview:glow];
    self.pressGlow = glow;
    // 文件慢慢变亮
    [UIView animateWithDuration:0.55 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        glow.alpha = 0.12;
    } completion:nil];
}

- (void)fadeOutPressGlow {
    UIView *g = self.pressGlow;
    self.pressGlow = nil;
    if (!g) return;
    // 恢复时间 = 变亮时间的一半
    [UIView animateWithDuration:0.275 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        g.alpha = 0;
    } completion:^(BOOL f) {
        [g removeFromSuperview];
    }];
}

- (void)doTriggerMultiSelect {
    NSIndexPath *ip = [self.tableView indexPathForRowAtPoint:self.pressStart];
    if (!ip || ip.row >= self.filteredItems.count) return;
    self.multiTriggered = YES;
    [self logGesture:[NSString stringWithFormat:@"  →触发多选 row=%ld item=%@", (long)ip.row, self.filteredItems[ip.row].name]];
    [self enterMultiSelectWithItem:self.filteredItems[ip.row] atIndexPath:ip];
}

- (void)handleMultiPress:(UILongPressGestureRecognizer *)g {
    // 最早版行为：长按识别后松手才弹菜单（避免识别瞬间弹窗挡住后续操作）
    CGPoint loc = [g locationInView:self.tableView];
    switch (g.state) {
        case UIGestureRecognizerStateBegan: {
            MTHapticLongPress();
            NSIndexPath *ip = [self.tableView indexPathForRowAtPoint:loc];
            MTFileItem *item = nil;
            if (ip && ip.row < self.filteredItems.count) {
                MTFileItem *cand = self.filteredItems[ip.row];
                if (cand != self.parentItem) item = cand;
            }
            self.pressStart = loc;
            self.pressItem = item;
            if (item) {
                UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:ip];
                [self showPressGlowOnCell:cell];
                // 长按达到阈值即弹菜单，不必松手
                self.pressMenuShown = YES;
                self.suppressSelectUntil = CFAbsoluteTimeGetCurrent() + 0.8;
                if (self.multiSelectMode) {
                    [self showBatchMenu];
                } else if ([self longPressStyle] == 1) {
                    [self showAndroidMenu:item];
                } else {
                    [self showItemMenu:item];
                }
            }
            break;
        }
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled: {
            MTFileItem *item = self.pressItem;
            self.pressItem = nil;
            if (self.pressMenuShown) {   // 已在达到阈值时弹过菜单，松手不再重复
                self.pressMenuShown = NO;
                return;
            }
            if (!item) { [self fadeOutPressGlow]; return; }
            self.suppressSelectUntil = CFAbsoluteTimeGetCurrent() + 0.8;   // 双保险：长按后短时间忽略点击
            if (self.multiSelectMode) { [self showBatchMenu]; return; }   // 多选态长按 → 批量菜单
            if ([self longPressStyle] == 1) {
                [self showAndroidMenu:item];   // 安卓还原：两列菜单
            } else {
                [self showItemMenu:item];      // iOS 系统菜单
            }
            break;
        }
        default: break;
    }
}



// 压缩包虚拟目录：长按任何条目 → 只能整包解压
// 压缩包内条目的长按菜单：条目与压缩包外保持一致（同样的顺序/图标），
// 只有「移动到另一窗口」置灰、「复制到另一窗口」改成「解压到副文件夹」，其余写入型操作用灰态表示只读。
- (UIMenu *)buildVirtualZipContextMenu:(MTFileItem *)item {
    NSMutableArray *acts = [NSMutableArray array];
    if (item.isDirectory) {
        [acts addObject:[UIAction actionWithTitle:@"打开" image:[UIImage systemImageNamed:@"folder"] identifier:nil handler:^(__kindof UIAction *action) {
            [self pushHistory];
            self.currentDirectory = item.path;
            self.enterAnimated = YES;
            [self reloadData];
        }]];
    } else {
        [acts addObject:[UIAction actionWithTitle:@"预览" image:[UIImage systemImageNamed:@"eye"] identifier:nil handler:^(__kindof UIAction *action) {
            [self previewVirtualFile:item];
        }]];
        [acts addObject:[UIAction actionWithTitle:@"打开方式..." image:[UIImage systemImageNamed:@"square.grid.2x2"] identifier:nil handler:^(__kindof UIAction *action) {
            NSString *tmp = [self exportVirtualItemToTemp:item];
            if (tmp) [self showOpenWith:[MTFileItem itemWithPath:tmp]];
            else [MTAlertCenter showWithTitle:@"无法打开" message:@"这个条目读不出来，可能已加密或算法不支持。"];
        }]];
        [acts addObject:[UIAction actionWithTitle:@"用其他应用打开" image:[UIImage systemImageNamed:@"square.and.arrow.up"] identifier:nil handler:^(__kindof UIAction *action) {
            NSString *tmp = [self exportVirtualItemToTemp:item];
            if (tmp) [self openInOtherApp:[MTFileItem itemWithPath:tmp]];
            else [MTAlertCenter showWithTitle:@"无法打开" message:@"这个条目读不出来，可能已加密或算法不支持。"];
        }]];
    }
    [acts addObject:[UIAction actionWithTitle:@"解压到当前目录" image:[UIImage systemImageNamed:@"arrow.down.doc"] identifier:nil handler:^(__kindof UIAction *action) {
        [self extractVirtualItemHere:item];
    }]];
    [acts addObject:[UIAction actionWithTitle:@"解压到…" image:[UIImage systemImageNamed:@"folder.badge.plus"] identifier:nil handler:^(__kindof UIAction *action) {
        [self askExtractVirtualItem:item];
    }]];
    // 与压缩包外菜单完全同序：重命名 / 复制→解压到副文件夹 / 移动(灰) / 属性 / 删除(灰)
    UIAction *rename = [UIAction actionWithTitle:@"重命名" image:[UIImage systemImageNamed:@"pencil"] identifier:nil handler:^(__kindof UIAction *action) {}];
    rename.attributes = UIMenuElementAttributesDisabled;
    [acts addObject:rename];
    // 原「复制到另一窗口」在压缩包内语义 = 解压到副文件夹
    [acts addObject:[UIAction actionWithTitle:@"解压到副文件夹" image:[UIImage systemImageNamed:@"arrow.down.to.line"] identifier:nil handler:^(__kindof UIAction *action) {
        [self.delegate pane:self extractVirtualItems:@[item] toOtherPane:YES];
    }]];
    UIAction *move = [UIAction actionWithTitle:@"移动到另一窗口" image:[UIImage systemImageNamed:@"folder"] identifier:nil handler:^(__kindof UIAction *action) {}];
    move.attributes = UIMenuElementAttributesDisabled;
    [acts addObject:move];
    [acts addObject:[UIAction actionWithTitle:@"属性" image:[UIImage systemImageNamed:@"info.circle"] identifier:nil handler:^(__kindof UIAction *action) {
        [MTAlertCenter showWithTitle:item.name
                              message:[NSString stringWithFormat:@"路径：%@\n大小：%@\n\n压缩包内条目为只读，修改请先解压。",
                                       item.path, item.sizeString.length ? item.sizeString : @"-"]];
    }]];
    UIAction *del = [UIAction actionWithTitle:@"删除" image:[UIImage systemImageNamed:@"trash"] identifier:nil handler:^(__kindof UIAction *action) {}];
    del.attributes = UIMenuElementAttributesDisabled | UIMenuElementAttributesDestructive;
    [acts addObject:del];
    return [UIMenu menuWithTitle:item.name children:acts];
}

// 安卓两列菜单：压缩包内也给出与外面一致的动作集合（移动/重命名/删除灰态，复制→解压到副文件夹）
- (void)showVirtualZipItemSheet:(MTFileItem *)item {
    NSString *zip = [MTFilePaneView zipPathOfVirtual:self.currentDirectory];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:item.name
                                                                message:@"包内条目默认只读；用编辑器修改后会询问是否写回压缩包"
                                                         preferredStyle:UIAlertControllerStyleActionSheet];
    if (item.isDirectory) {
        [ac addAction:[UIAlertAction actionWithTitle:@"打开" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self pushHistory];
            self.currentDirectory = item.path;
            self.enterAnimated = YES;
            [self reloadData];
        }]];
    } else {
        [ac addAction:[UIAlertAction actionWithTitle:@"预览" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self previewVirtualFile:item];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"编辑" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            if ([self.delegate respondsToSelector:@selector(pane:editVirtualItem:)]) {
                [self.delegate pane:self editVirtualItem:item];
            } else {
                [self previewVirtualFile:item];
            }
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"打开方式..." style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            NSString *tmp = [self exportVirtualItemToTemp:item];
            if (tmp) [self showOpenWith:[MTFileItem itemWithPath:tmp]];
            else [MTAlertCenter showWithTitle:@"无法打开" message:@"这个条目读不出来，可能已加密或算法不支持。"];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"用其他应用打开" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            NSString *tmp = [self exportVirtualItemToTemp:item];
            if (tmp) [self openInOtherApp:[MTFileItem itemWithPath:tmp]];
            else [MTAlertCenter showWithTitle:@"无法打开" message:@"这个条目读不出来，可能已加密或算法不支持。"];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"解压到当前目录" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self extractVirtualItemHere:item];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"解压到…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self askExtractVirtualItem:item];
    }]];
    UIAlertAction *rn = [UIAlertAction actionWithTitle:@"重命名" style:UIAlertActionStyleDefault handler:nil];
    rn.enabled = NO;
    [ac addAction:rn];
    // 「复制到另一窗口」在压缩包内改为「解压到副文件夹」
    UIAlertAction *mv = [UIAlertAction actionWithTitle:@"移动到另一窗口" style:UIAlertActionStyleDefault handler:nil];
    mv.enabled = NO;   // 压缩包内禁止移动
    [ac addAction:mv];
    [ac addAction:[UIAlertAction actionWithTitle:@"属性" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [MTAlertCenter showWithTitle:item.name
                              message:[NSString stringWithFormat:@"路径：%@\n大小：%@\n\n压缩包内条目为只读，修改请先解压。",
                                       item.path, item.sizeString.length ? item.sizeString : @"-"]];
    }]];
    UIAlertAction *del = [UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:nil];
    del.enabled = NO;
    [ac addAction:del];
    if (zip.length) {
        [ac addAction:[UIAlertAction actionWithTitle:@"解压整个压缩包到当前目录" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            NSString *base = zip.lastPathComponent.stringByDeletingPathExtension;
            NSString *dest = [zip.stringByDeletingLastPathComponent stringByAppendingPathComponent:base];
            NSError *err = nil;
            if ([MTFileStore extractArchiveAtPath:zip toDirectory:dest error:&err]) {
                [MTAlertCenter showWithTitle:@"已解压" message:dest];
            } else {
                [MTAlertCenter showWithTitle:@"解压失败" message:err.localizedDescription ?: @"未知错误"];
            }
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    UIViewController *host = self.window.rootViewController;
    while (host.presentedViewController) host = host.presentedViewController;
    ac.popoverPresentationController.sourceView = self;
    [host presentViewController:ac animated:YES completion:nil];
}

- (void)showVirtualZipSheet {
    NSString *zip = [MTFilePaneView zipPathOfVirtual:self.currentDirectory];
    if (!zip.length) return;
    NSString *base = zip.lastPathComponent.stringByDeletingPathExtension;
    NSString *dest = [zip.stringByDeletingLastPathComponent stringByAppendingPathComponent:base];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:zip.lastPathComponent
                                                                message:@"压缩包内文件为只读，不能移动/删除"
                                                         preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"解压到 %@", dest.lastPathComponent]
                                           style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSError *err = nil;
        if ([MTFileStore extractArchiveAtPath:zip toDirectory:dest error:&err]) {
            [MTAlertCenter showWithTitle:@"已解压" message:dest];
        } else {
            [MTAlertCenter showWithTitle:@"解压失败" message:err.localizedDescription ?: @"未知错误"];
        }
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    UIViewController *host = self.window.rootViewController;
    while (host.presentedViewController) host = host.presentedViewController;
    ac.popoverPresentationController.sourceView = self;
    [host presentViewController:ac animated:YES completion:nil];
}

- (void)showItemMenu:(MTFileItem *)item {
    if (self.multiSelectMode) { [self showBatchMenu]; return; }
    if (item.virtualItem) { [self showVirtualZipItemSheet:item]; return; }
    [self.delegate paneDidRequestPrimary:self];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:item.name message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    if (item.isDirectory) {
        [ac addAction:[UIAlertAction actionWithTitle:@"打开" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self pushHistory];
            [self.delegate pane:self didOpenDirectory:item.path];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"压缩为 zip" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self compressItem:item];
        }]];
    } else {
        [ac addAction:[UIAlertAction actionWithTitle:@"预览" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self.delegate pane:self didPreviewItem:item];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"打开方式..." style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self showOpenWith:item];
        }]];
        if ([MTFileStore isArchivePath:item.path]) {
            [ac addAction:[UIAlertAction actionWithTitle:@"查看压缩包" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                [self viewArchive:item];
            }]];
            [ac addAction:[UIAlertAction actionWithTitle:@"解压到当前目录" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                [self extractArchive:item];
            }]];
        }
        [ac addAction:[UIAlertAction actionWithTitle:@"用其他应用打开" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self openInOtherApp:item];
        }]];
        // 工具菜单（root 提权 / Filza 脚本）
        [ac addAction:[UIAlertAction actionWithTitle:@"工具" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self showToolsMenuForItem:item];
        }]];
    }
    if (!item.isDirectory && MTICloudItemCanEvict(item.path)) {
        [ac addAction:[UIAlertAction actionWithTitle:@"上传到 iCloud（并删除本地文件）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self evictToICloud:item];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"重命名" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self.delegate pane:self requestRenameItem:item];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"复制到另一窗口" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self.delegate pane:self requestCopyItems:@[item] toOtherPane:YES];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"移动到另一窗口" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self.delegate pane:self requestMoveItems:@[item] toOtherPane:YES];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"属性" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self.delegate pane:self requestShowProperties:item];
    }]];
    UIAlertAction *del = [UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [self.delegate pane:self requestDeleteItems:@[item]];
    }];
    [ac addAction:del];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    UIViewController *vc = [self.delegate performSelector:@selector(topVC)];
    [vc presentViewController:ac animated:YES completion:nil];
}

// 多选批量菜单：作用于所有选中项

// 「上传到 iCloud（并删除本地文件）」：确认云端已有副本 → 释放本地，腾出空间
// 只在 iCloud 容器内、且文件已经完整下载时出现，避免把「本来就没下载」的文件误判
- (void)evictToICloud:(MTFileItem *)item {
    NSError *err = nil;
    if (!MTICloudEvictLocalCopy(item.path, &err)) {
        [MTAlertCenter showWithTitle:@"无法释放本地副本"
                             message:err.localizedDescription ?: @"这个文件不在 iCloud 目录里，或者还没下载完成。"];
        return;
    }
    NSLog(@"[icloud] evicted local copy: %@", item.path);
    [MTAlertCenter showWithTitle:@"已上传到 iCloud"
                         message:[NSString stringWithFormat:@"「%@」的本地副本已删除，文件仍在 iCloud 云盘里，点一下即可重新下载。", item.name]];
    [self reloadData];
}

- (void)showOpenWith:(MTFileItem *)item {
    MTOpenWithController *ow = [[MTOpenWithController alloc] initWithItem:item];
    UIViewController *vc = [self.delegate performSelector:@selector(topVC)];
    [vc presentViewController:ow animated:YES completion:nil];
}


- (void)setIsPrimary:(BOOL)isPrimary {
    _isPrimary = isPrimary;
    self.tableView.backgroundColor = [MTTheme isGlass] ? [UIColor clearColor] : [MTTheme cell];
    // 内外阴影只取一种：向内阴影（MT 非活动窗口暗角）
    self.layer.shadowOpacity = 0;
    self.layer.borderWidth = 0;
    self.layer.shadowPath = nil;
    self.innerShadowView.hidden = isPrimary;
    if (isPrimary) {
        self.backgroundColor = [MTTheme panel];
    } else {
        self.backgroundColor = [MTTheme panel];
    }
    [self layoutShadow];
}


- (NSDictionary *)stats {
    NSUInteger dirs = 0, files = 0;
    for (MTFileItem *it in self.items) { if (it.isDirectory) dirs++; else files++; }
    NSMutableDictionary *d = [@{@"dirs": @(dirs), @"files": @(files)} mutableCopy];
    if (self.mtLastListError.length) d[@"error"] = self.mtLastListError;   // 让顶栏说清是「空目录」还是「没权限」
    return d;
}


- (void)setCurrentDirectory:(NSString *)currentDirectory {
    _currentDirectory = currentDirectory;
    [self mtLoadSortPrefs];
}

#pragma mark - 排序偏好（全局 / 仅当前文件夹）

- (BOOL)sortScopeFolder {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"mt_sort_scope_folder"];
}

- (NSDictionary *)mtSortFolderMap {
    NSDictionary *d = [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"mt_sort_folders"];
    return [d isKindOfClass:[NSDictionary class]] ? d : @{};
}

- (void)mtLoadSortPrefs {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSInteger mode = [ud integerForKey:@"mt_sort_mode"];
    BOOL desc = [ud boolForKey:@"mt_sort_desc"];
    if ([self sortScopeFolder]) {
        NSDictionary *e = [self mtSortFolderMap][self.currentDirectory ?: @""];
        if ([e isKindOfClass:[NSDictionary class]]) {
            mode = [e[@"mode"] integerValue];
            desc = [e[@"desc"] boolValue];
        }
    }
    _sortMode = mode;
    _sortDesc = desc;
}

- (void)mtSaveSortPrefs {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([self sortScopeFolder]) {
        NSMutableDictionary *all = [[self mtSortFolderMap] mutableCopy] ?: [NSMutableDictionary dictionary];
        all[self.currentDirectory ?: @""] = @{@"mode": @(_sortMode), @"desc": @(_sortDesc)};
        [ud setObject:all forKey:@"mt_sort_folders"];
    } else {
        [ud setInteger:_sortMode forKey:@"mt_sort_mode"];
        [ud setBool:_sortDesc forKey:@"mt_sort_desc"];
    }
}

- (void)setSortScopeFolder:(BOOL)v {
    [[NSUserDefaults standardUserDefaults] setBool:v forKey:@"mt_sort_scope_folder"];
    // 切换作用域后，当前目录继承该作用域里已存的值
    [self mtLoadSortPrefs];
    [self applyFilterAndSort];
    [self.tableView reloadData];
}

- (void)setSortDesc:(BOOL)v {
    _sortDesc = v;
    [self mtSaveSortPrefs];
    [self applyFilterAndSort];
    [self.tableView reloadData];
}


// 进场动画：只淡入，不位移（行距保持原样）。
// 由 tableView:willDisplayCell: 驱动 —— 每一行真正上屏时才开始淡入，
// 所以永远是「从上到下依次出现」，也不会把动画叠到复用的错误 cell 上。
- (void)animateRowsIn {
    CGFloat total = 0.1;
    NSNumber *v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_enter_anim"];
    if (v) total = [v floatValue];
    if (total <= 0) { _animActive = NO; return; }
    _animToken++;
    _animTotal = total;
    _animActive = YES;
    _animFirstRow = NSNotFound;
    NSInteger token = _animToken;
    __weak typeof(self) ws = self;
    // 窗口过后关掉，避免后续滚动/复用的行也被淡入
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((total * 1.2 + 0.35) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        typeof(self) ss = ws;
        if (!ss || token != ss->_animToken) return;
        ss->_animActive = NO;
    });
}

- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (!_animActive) { cell.alpha = 1; return; }
    NSArray<NSIndexPath *> *vis = [tableView indexPathsForVisibleRows];
    NSInteger first = vis.count ? vis.firstObject.row : 0;
    if (_animFirstRow == NSNotFound) _animFirstRow = first;
    NSInteger order = indexPath.row - _animFirstRow;
    if (order < 0) order = 0;
    if (order > 18) order = 18;   // 一屏之外的不再等
    cell.alpha = 0;
    [UIView animateWithDuration:MAX(_animTotal * 0.55, 0.08)
                          delay:_animTotal * (CGFloat)order / 9.0
                        options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ cell.alpha = 1; }
                     completion:nil];
}

- (void)setSearchQuery:(NSString *)query {
    [self setSearchQuery:query recursive:YES];
}

- (void)setSearchQuery:(NSString *)query recursive:(BOOL)recursive {
    _searchQuery = [query copy];
    if (!query.length) {
        _deepSearch = NO;
        _deepResults = nil;
        _deepToken++;
        [self applyFilterAndSort];
        [self.tableView reloadData];
        [self updateEmptyState];
        return;
    }
    if (!recursive || [self.currentDirectory hasPrefix:@"zipv://"]) {   // 只搜当前层
        _deepSearch = NO;
        _deepResults = nil;
        [self applyFilterAndSort];
        [self.tableView reloadData];
        return;
    }
    _deepSearch = YES;
    _deepResults = @[];
    _deepToken++;
    NSInteger token = _deepToken;
    [self applyFilterAndSort];
    [self.tableView reloadData];
    [self updateEmptyState];
    [self mtRunDeepSearch:query token:token];
}

// 递归扫子目录：后台跑，边扫边可取消（换路径/改关键词/退出搜索都会让 token 失效）
- (void)mtRunDeepSearch:(NSString *)query token:(NSInteger)token {
    NSString *base = [self.currentDirectory copy];
    BOOL skipHidden = !self.hiddenFilesVisible;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        NSMutableArray<MTFileItem *> *hits = [NSMutableArray array];
        const NSUInteger limit = 800;             // 命中上限
        const NSUInteger visitLimit = 200000;     // 扫描条目上限（防止在 / 上把设备跑死）
        NSUInteger visited = 0;
        CFAbsoluteTime lastPush = 0;
        NSArray *keys = @[NSURLIsDirectoryKey, NSURLFileSizeKey, NSURLContentModificationDateKey];
        NSDirectoryEnumerationOptions opt = skipHidden ? NSDirectoryEnumerationSkipsHiddenFiles : 0;
        NSDirectoryEnumerator *e = [fm enumeratorAtURL:[NSURL fileURLWithPath:base]
                            includingPropertiesForKeys:keys options:opt
                                         errorHandler:^BOOL(__unused NSURL *u, __unused NSError *err) { return YES; }];
        for (NSURL *u in e) {
            if (hits.count >= limit || visited >= visitLimit) break;
            if ((++visited & 0x3FF) == 0) {                     // 每 1024 条检查一次是否已失效
                if (token != self.deepToken) return;
            }
            NSString *full = u.path;
            if (!full.length || full.length <= base.length) continue;
            NSString *rel = [full substringFromIndex:base.length];
            if ([rel hasPrefix:@"/"]) rel = [rel substringFromIndex:1];
            if (!rel.length) continue;
            NSString *last = [full lastPathComponent];
            if (![last localizedCaseInsensitiveContainsString:query]) continue;
            NSDictionary *vals = [u resourceValuesForKeys:keys error:NULL];
            BOOL isDir = [vals[NSURLIsDirectoryKey] boolValue];
            MTFileItem *it = [MTFileItem new];                  // 不走 itemWithPath:（它每条要 4 次 lstat）
            it.path = full;
            it.name = rel;                                      // 相对路径，和安卓 MT 一致
            it.isDirectory = isDir;
            it.size = [vals[NSURLFileSizeKey] longLongValue];
            it.modDate = vals[NSURLContentModificationDateKey];
            it.type = [MTFileStore typeForPath:full isDirectory:isDir];
            [hits addObject:it];
            CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
            if (now - lastPush > 0.4 || hits.count == 1) {       // 节流：最多 2.5 次/秒刷新
                lastPush = now;
                NSArray *snap = [hits copy];
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (token != self.deepToken) return;
                    self.deepResults = snap;
                    [self applyFilterAndSort];
                    [self.tableView reloadData];
                });
            }
        }
        NSArray *final = [hits copy];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (token != self.deepToken) return;
            self.deepResults = final;
            [self applyFilterAndSort];
            [self.tableView reloadData];
            [self updateEmptyState];
        });
    });
}

- (BOOL)hasActiveSearch {
    return _searchQuery.length > 0;
}

- (NSString *)activeSearchQuery {
    return _searchQuery;
}

- (NSUInteger)visibleItemCount {
    return self.filteredItems.count;
}

- (void)exitSearch {
    if (!_searchQuery.length) return;
    _searchQuery = nil;
    _deepSearch = NO;
    _deepResults = nil;
    _deepToken++;
    [self applyFilterAndSort];
    [self.tableView reloadData];
    [self scrollToTopAnimated:YES];
}

- (void)scrollToTopAnimated:(BOOL)animated {
    if (self.filteredItems.count) {
        [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]
                              atScrollPosition:UITableViewScrollPositionTop animated:animated];
    }
}


- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.filteredItems.count;
}


- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"cell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[MTFileCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
        cell.backgroundColor = [MTTheme isGlass] ? [UIColor clearColor] : [MTTheme cell];
        cell.textLabel.textColor = [MTTheme text];
        cell.detailTextLabel.textColor = [MTTheme textDim];
        cell.textLabel.font = [UIFont systemFontOfSize:[MTTheme fontSize] weight:UIFontWeightMedium];
        cell.detailTextLabel.font = [UIFont systemFontOfSize:[MTTheme fontSize] - 4];
        cell.selectedBackgroundView = [[UIView alloc] init];
        cell.selectedBackgroundView.backgroundColor = [MTTheme cellSelected];
        cell.imageView.contentMode = UIViewContentModeScaleAspectFit;
    }
    MTFileItem *item = self.filteredItems[indexPath.row];
    UIColor *selBlue = [UIColor colorWithRed:0.16 green:0.42 blue:0.87 alpha:0.40];
    if (item.selected && item != self.parentItem) {
        cell.backgroundColor = selBlue;
        cell.textLabel.textColor = [UIColor whiteColor];
        cell.detailTextLabel.textColor = [UIColor colorWithWhite:1 alpha:0.85];
    } else {
        cell.backgroundColor = [MTTheme isGlass] ? [UIColor clearColor] : [MTTheme cell];
        cell.textLabel.textColor = [MTTheme text];
        cell.detailTextLabel.textColor = [MTTheme textDim];
    }
    if (item == self.parentItem) {
        cell.textLabel.text = @"..";
        cell.detailTextLabel.text = nil;
        cell.imageView.image = [MTFilePaneView iconForItem:item];   // 普通文件夹图标
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.accessoryView = nil;   // 必须清掉：复用 cell 会把云/进度徽标带过来
        return cell;
    }
    cell.textLabel.text = item.name;
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@  %@", item.dateString, item.sizeString];
    if ([self.recentGreenPaths containsObject:item.path]) {
        cell.textLabel.textColor = [UIColor colorWithRed:0.30 green:0.78 blue:0.42 alpha:1.0];
    }
    if (item.virtualItem) {
        cell.textLabel.textColor = [MTTheme textDim];
        cell.detailTextLabel.textColor = [[MTTheme textDim] colorWithAlphaComponent:0.75];
    }
    if (item.cloudOnly) {
        // iCloud 未下载：整行变灰，但左侧仍是文件类型图标，右侧只放云/进度徽标
        cell.textLabel.textColor = [UIColor colorWithWhite:0.52 alpha:1.0];
        cell.detailTextLabel.textColor = [UIColor colorWithWhite:0.42 alpha:1.0];
        MTCloudTask *ct = [MTCloudTask shared];
        NSInteger st = [ct stateForPath:item.path];
        [ct fetchSizeForPath:item.path name:item.name];
        NSString *sizeText = [ct sizeTextForPath:item.path];
        double p = [ct progressForPath:item.path];
        NSString *sz = sizeText ?: @"…";
        if (st == 1) {
            NSNumber *tb = [ct totalBytesForPath:item.path];
            if (tb.longLongValue > 0) {
                NSString *done = [NSByteCountFormatter stringFromByteCount:(long long)(tb.doubleValue * p) countStyle:NSByteCountFormatterCountStyleFile];
                cell.detailTextLabel.text = [NSString stringWithFormat:@"%@  %@/%@", @"正在下载", done, sizeText];
            } else {
                cell.detailTextLabel.text = [NSString stringWithFormat:@"%@  %.0f%%", @"正在下载", p * 100];
            }
        } else if (st == 2) {
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%@  %@", @"已暂停", sz];
        } else {
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%@  %@", @"未下载", sizeText ?: @"大小未知"];
        }
        MTCloudBadgeView *badge = [[MTCloudBadgeView alloc] initWithFrame:CGRectMake(0, 0, 34, 30)];
        badge.path = item.path;
        [badge applyState:st progress:[ct progressForPath:item.path]];
        __weak typeof(self) ws = self;
        badge.onTap = ^(NSString *p) { [ws cloudTogglePath:p]; };
        cell.accessoryView = badge;
    }
    cell.imageView.image = [MTFilePaneView iconForItem:item];
    cell.accessoryType = UITableViewCellAccessoryNone;   // MT 无箭头、选中不打勾
    // “我的 iPhone”里的应用文件夹：图标右下角叠 App 图标（同“文件”App）
    if (item.appFolder.length && item.appIcon) {
        cell.imageView.image = MTFolderWithAppBadge([MTFilePaneView iconForItem:item], item.appIcon);
    }
    if (!item.cloudOnly) { cell.accessoryView = nil; cell.accessoryType = UITableViewCellAccessoryNone; }
    if (item.isSymlink && !item.cloudOnly) {
        UILabel *arrow = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 30, 24)];
        arrow.text = @"->";
        arrow.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
        arrow.textColor = [MTTheme textDim];
        arrow.textAlignment = NSTextAlignmentRight;
        cell.accessoryView = arrow;
    }
    if ([self longPressStyle] == 0) {
        // iOS 上下文菜单：系统长按触发，cell 上挂一个交互（防重复）
        BOOL hasCMI = NO;
        for (id it in cell.contentView.interactions) {
            if ([it isKindOfClass:[UIContextMenuInteraction class]]) { hasCMI = YES; break; }
        }
        if (!hasCMI) {
            UIContextMenuInteraction *cmi = [[UIContextMenuInteraction alloc] initWithDelegate:self];
            [cell.contentView addInteraction:cmi];
        }
    } else {
        // 安卓还原样式：移除残留的 context menu 交互
        for (id it in [cell.contentView.interactions copy]) {
            if ([it isKindOfClass:[UIContextMenuInteraction class]]) [cell.contentView removeInteraction:it];
        }
    }
    return cell;
}

#pragma mark - UIContextMenuInteraction (iOS 上下文菜单)

- (UIContextMenuConfiguration *)contextMenuInteraction:(UIContextMenuInteraction *)interaction
                        configurationForMenuAtLocation:(CGPoint)location {
    UIView *v = interaction.view;
    UITableViewCell *cell = (UITableViewCell *)v.superview;
    if (![cell isKindOfClass:[UITableViewCell class]]) {
        cell = [v isKindOfClass:[UITableViewCell class]] ? (UITableViewCell *)v : nil;
    }
    if (!cell) return nil;
    NSIndexPath *ip = [self.tableView indexPathForCell:cell];
    if (!ip || ip.row >= self.filteredItems.count) return nil;
    MTFileItem *item = self.filteredItems[ip.row];
    if (item == self.parentItem) return nil;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil
        actionProvider:^UIMenu * _Nullable(NSArray<UIMenuElement *> * _Nonnull suggestedActions) {
            return [self buildContextMenuForItem:item];
        }];
}

- (UIMenu *)buildContextMenuForItem:(MTFileItem *)item {
    if (item.virtualItem) return [self buildVirtualZipContextMenu:item];
    NSMutableArray *acts = [NSMutableArray array];
    if (item.isDirectory) {
        [acts addObject:[UIAction actionWithTitle:@"打开" image:[UIImage systemImageNamed:@"folder"] identifier:nil handler:^(__kindof UIAction *action) {
            [self pushHistory];
            [self.delegate pane:self didOpenDirectory:item.path];
        }]];
        [acts addObject:[UIAction actionWithTitle:@"压缩为 zip" image:[UIImage systemImageNamed:@"archivebox"] identifier:nil handler:^(__kindof UIAction *action) {
            [self compressItem:item];
        }]];
    } else {
        [acts addObject:[UIAction actionWithTitle:@"预览" image:[UIImage systemImageNamed:@"eye"] identifier:nil handler:^(__kindof UIAction *action) {
            [self.delegate pane:self didPreviewItem:item];
        }]];
        [acts addObject:[UIAction actionWithTitle:@"打开方式..." image:[UIImage systemImageNamed:@"square.grid.2x2"] identifier:nil handler:^(__kindof UIAction *action) {
            [self showOpenWith:item];
        }]];
        if ([MTFileStore isArchivePath:item.path]) {
            [acts addObject:[UIAction actionWithTitle:@"查看压缩包" image:[UIImage systemImageNamed:@"doc.zipper"] identifier:nil handler:^(__kindof UIAction *action) {
                [self viewArchive:item];
            }]];
            [acts addObject:[UIAction actionWithTitle:@"解压到当前目录" image:[UIImage systemImageNamed:@"arrow.up.doc"] identifier:nil handler:^(__kindof UIAction *action) {
                [self extractArchive:item];
            }]];
        }
        [acts addObject:[UIAction actionWithTitle:@"用其他应用打开" image:[UIImage systemImageNamed:@"square.and.arrow.up"] identifier:nil handler:^(__kindof UIAction *action) {
            [self openInOtherApp:item];
        }]];
    }
    if (!item.isDirectory && MTICloudItemCanEvict(item.path)) {
        [acts insertObject:[UIAction actionWithTitle:@"上传到 iCloud（并删除本地文件）"
            image:[UIImage systemImageNamed:@"icloud.and.arrow.up"] identifier:nil handler:^(__kindof UIAction *action) {
            [self evictToICloud:item];
        }] atIndex:0];
    }
    [acts addObject:[UIAction actionWithTitle:@"重命名" image:[UIImage systemImageNamed:@"pencil"] identifier:nil handler:^(__kindof UIAction *action) {
        [self.delegate pane:self requestRenameItem:item];
    }]];
    [acts addObject:[UIAction actionWithTitle:@"复制副本" image:[UIImage systemImageNamed:@"plus.square.on.square"] identifier:nil handler:^(__kindof UIAction *action) {
        [self duplicateItem:item];
    }]];
    if (!item.isDirectory) {
        [acts addObject:[UIAction actionWithTitle:@"复制到剪贴板" image:[UIImage systemImageNamed:@"doc.on.doc.fill"] identifier:nil handler:^(__kindof UIAction *action) {
            [self copyToClipboard:item];
        }]];
    }
    [acts addObject:[UIAction actionWithTitle:@"复制到另一窗口" image:[UIImage systemImageNamed:@"doc.on.doc"] identifier:nil handler:^(__kindof UIAction *action) {
        [self.delegate pane:self requestCopyItems:@[item] toOtherPane:YES];
    }]];
    [acts addObject:[UIAction actionWithTitle:@"移动到另一窗口" image:[UIImage systemImageNamed:@"folder"] identifier:nil handler:^(__kindof UIAction *action) {
        [self.delegate pane:self requestMoveItems:@[item] toOtherPane:YES];
    }]];
    [acts addObject:[UIAction actionWithTitle:@"属性" image:[UIImage systemImageNamed:@"info.circle"] identifier:nil handler:^(__kindof UIAction *action) {
        [self.delegate pane:self requestShowProperties:item];
    }]];
    UIAction *del = [UIAction actionWithTitle:@"删除" image:[UIImage systemImageNamed:@"trash"] identifier:nil handler:^(__kindof UIAction *action) {
        [self.delegate pane:self requestDeleteItems:@[item]];
    }];
    del.attributes = UIMenuElementAttributesDestructive;
    [acts addObject:del];
    return [UIMenu menuWithTitle:item.name children:acts];
}

// 安卓还原两列菜单：按 MT 原版截图重做（顶部提示行 + 两列图标+文字 + 蓝点单窗口标记）
static UIImage *MTActionIcon(NSString *action) {
    static NSDictionary *names = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        names = @{@"copy": @"copy", @"move": @"move", @"delete": @"delete",
                  @"rename": @"rename", @"tools": @"tools", @"zip": @"zip",
                  @"props": @"props", @"share": @"share", @"openwith": @"openwith",
                  @"bookmark": @"bookmark", @"extractsub": @"extract"};
    });
    NSString *n = names[action];
    if (!n.length) return nil;
    UIImage *im = [UIImage imageNamed:[@"mt_action_" stringByAppendingString:n]];
    return [im imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

- (void)showAndroidMenu:(MTFileItem *)item {
    UIWindow *win = self.window;
    UIView *mask = [[UIView alloc] initWithFrame:win.bounds];
    mask.backgroundColor = [UIColor colorWithWhite:0 alpha:0.50];
    mask.tag = 9778;
    mask.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

    // 尺寸对齐安卓 MT：卡片收窄到约 72% 屏宽，行高 44，图标 22，文字 16
    CGFloat hintH = 0, rowH = 44;
    // 副窗口（右栏）里操作方向是「从右往左」，标题与图标都要反过来：<-复制 / <-移动
    NSString *copyTitle = self.isLeftPane ? @"复制 ->" : @"<-复制";
    NSString *moveTitle = self.isLeftPane ? @"移动 ->" : @"<-移动";
    NSString *copyIcon  = self.isLeftPane ? @"doc.on.doc" : @"arrow.left.square";
    NSString *moveIcon  = self.isLeftPane ? @"scissors" : @"arrow.left.square";
    NSArray *items;
    if (item.virtualItem) {
        // 压缩包内：与包外同一套两列布局、同一顺序；写入型操作灰态，复制→解压到副文件夹
        NSMutableArray *v = [NSMutableArray array];
        if (!item.isDirectory) [v addObject:@[@"预览", @"eye", @0, @"preview"]];
        [v addObjectsFromArray:@[
            @[self.isLeftPane ? @"解压到副文件夹" : @"<-解压到副文件夹", @"doc.on.doc", @1, @"extractsub"],
            @[moveTitle, moveIcon, @0, @"move", @1],
            @[@"删除", @"trash", @0, @"delete", @1],
            @[@"重命名", @"pencil", @0, @"rename", @1],
            @[@"工具", @"wrench.and.screwdriver", @0, @"tools", @1],
            @[@"压缩", @"arrow.down.to.line", @0, @"zip", @1],
            @[@"属性", @"exclamationmark.circle", @0, @"props"],
            @[@"分享", @"square.and.arrow.up", @0, @"share"],
            @[@"打开方式…", @"checkmark", @0, @"openwith"],
            @[@"添加书签", @"bookmark", @0, @"bookmark", @1],
        ]];
        items = v;
    } else {
        items = @[
            @[copyTitle, copyIcon, @1, @"copy"],
            @[moveTitle, moveIcon, @1, @"move"],
            @[@"删除", @"trash", @0, @"delete"],
            @[@"重命名", @"pencil", @0, @"rename"],
            @[@"工具", @"wrench.and.screwdriver", @0, @"tools"],
            @[@"压缩", @"arrow.down.to.line", @0, @"zip"],
            @[@"属性", @"exclamationmark.circle", @0, @"props"],
            @[@"分享", @"square.and.arrow.up", @0, @"share"],
            @[@"打开方式…", @"checkmark", @0, @"openwith"],
            @[@"添加书签", @"bookmark", @0, @"bookmark"],
        ];
        if (!item.isDirectory && MTICloudItemCanEvict(item.path)) {
            items = [@[@[@"上传到 iCloud", @"icloud.and.arrow.up", @0, @"evict"]] arrayByAddingObjectsFromArray:items];
        }
        if ([item.path.pathExtension.lowercaseString isEqualToString:@"deb"]) {
            // TrollStore 版没有 dpkg，安装项直接砍掉，只留包信息/编辑
            NSMutableArray *debItems = [NSMutableArray arrayWithObject:@[@"包信息", @"info.circle", @0, @"debinfo"]];
            if (!MTIsTrollStoreBuild() && MTDebInstallAvailable()) {
                [debItems addObject:@[@"终端安装", @"terminal", @0, @"debinstall"]];
                [debItems addObject:@[@"Sileo 安装", @"arrow.up.right.square", @0, @"debsileo"]];
            }
            items = [items arrayByAddingObjectsFromArray:debItems];
        }
    }
    // 按条目类型置灰：文件夹不能「打开方式 / 分享」；两栏同目录不能「移动」
    if (!item.virtualItem) {
        BOOL isDir = item.isDirectory;
        BOOL sameDir = self.peerDirectory.length && [self.peerDirectory isEqualToString:self.currentDirectory];
        NSMutableArray *patched = [NSMutableArray array];
        for (NSArray *orig in items) {
            NSArray *it = orig;
            NSString *key = it.count > 3 ? it[3] : @"";
            BOOL dis = it.count > 4 ? [it[4] boolValue] : NO;
            if (isDir && ([key isEqualToString:@"share"] || [key isEqualToString:@"openwith"])) dis = YES;
            if (sameDir && [key isEqualToString:@"move"]) dis = YES;
            if (dis != (it.count > 4 ? [it[4] boolValue] : NO)) {
                NSMutableArray *m = [it mutableCopy];
                while (m.count < 5) [m addObject:@0];
                m[4] = @(dis);
                it = m;
            }
            [patched addObject:it];
        }
        items = patched;
    }
    // 长按上下文菜单保持原来的宽两列铺满，不做「自适应」收窄（自适应只给三点菜单用）
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    NSNumber *wm = [ud objectForKey:@"mt_menu_width_mode"];
    NSNumber *mv = [ud objectForKey:@"mt_menu_width"];
    CGFloat cw;
    if (wm && [wm integerValue] == 1 && mv) {
        cw = [mv floatValue];
    } else {
        // 安卓 MT 实测：卡片约占屏宽 83%，比之前的 72% 更宽、更贴近截图
        cw = win.bounds.size.width * 0.83;
    }
    cw = MAX(252, MIN(cw, MIN(360, win.bounds.size.width - 28)));
    NSInteger rowCount = (items.count + 1) / 2;
    CGFloat contentH = hintH + rowCount * rowH + 16;
    CGFloat availH = MAX(win.bounds.size.height - 140, 200);   // 不压到底栏
    CGFloat cardH = MIN(contentH, availH);
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, cw, cardH)];
    card.center = CGPointMake(CGRectGetMidX(mask.bounds), CGRectGetMidY(mask.bounds));
    card.backgroundColor = [MTTheme isGlass] ? [UIColor colorWithWhite:0.12 alpha:0.94] : [MTTheme panel];
    card.layer.cornerRadius = 8;
    card.clipsToBounds = YES;

    // 顶部提示行
    UIScrollView *scroll = nil;
    if (contentH > availH) {
        scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, cw, cardH)];
        scroll.contentSize = CGSizeMake(cw, contentH);
        scroll.showsVerticalScrollIndicator = YES;
        [card addSubview:scroll];
    }
    UIView *host = scroll ? (UIView *)scroll : card;
    UIView *hintBar = nil;
    UILabel *hint = nil;
    UIButton *x = nil;
    if (hintH > 0) {
    hintBar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, cw, hintH)];
    hintBar.backgroundColor = [MTTheme cell];
    [host addSubview:hintBar];
    hint = [[UILabel alloc] initWithFrame:CGRectMake(14, 0, cw - 52, hintH)];
    hint.font = [UIFont systemFontOfSize:12];
    hint.textColor = [MTTheme textDim];
    NSMutableAttributedString *h = [[NSMutableAttributedString alloc] initWithString:@"带 "];
    [h appendAttributedString:[[NSAttributedString alloc] initWithString:@"•" attributes:@{NSForegroundColorAttributeName:[MTTheme accent]}]];
    [h appendAttributedString:[[NSAttributedString alloc] initWithString:@" 可长按单窗口操作"]];
    hint.attributedText = h;
    [hintBar addSubview:hint];
    x = [UIButton buttonWithType:UIButtonTypeSystem];
    x.frame = CGRectMake(cw - 40, 0, 40, hintH);
    [x setTitle:@"✕" forState:UIControlStateNormal];
    x.titleLabel.font = [UIFont systemFontOfSize:15];
    [x setTitleColor:[MTTheme textDim] forState:UIControlStateNormal];
    [x addTarget:self action:@selector(dismissAndroidMenu) forControlEvents:UIControlEventTouchUpInside];
    [hintBar addSubview:x];
    }

    self.androidMenuBlocks = items;
    self.androidMenuItem = item;
    // 安卓 MT：菜单项本身贴到卡片左右边缘、直角，不做内缩圆角
    CGFloat side = 0;
    CGFloat bw = cw / 2.0;
    for (NSInteger i = 0; i < items.count; i++) {
        NSArray *it = items[i];
        NSInteger col = i % 2, row = i / 2;
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        // 左右贴边（直角），上下保留 8pt 内边距，卡片里整体仍然居中
        b.frame = CGRectMake(side + col * bw, hintH + 8 + row * rowH, bw, rowH);
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        b.tag = i;
        b.tintColor = [MTTheme text];
        UIImage *actIcon = MTActionIcon(it[3]) ?: [UIImage systemImageNamed:it[1]];
        UIImageView *iconView = [[UIImageView alloc] initWithFrame:CGRectMake(18, (rowH - 22) / 2.0, 22, 22)];
        iconView.image = [actIcon imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        iconView.tintColor = [UIColor colorWithWhite:0.92 alpha:1.0];
        iconView.contentMode = UIViewContentModeScaleAspectFit;
        [b addSubview:iconView];
        UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(18 + 22 + 14, 0, bw - (18 + 22 + 14) - 12, rowH)];
        lbl.text = it[0];
        lbl.font = [UIFont systemFontOfSize:16];
        lbl.textColor = [MTTheme text];
        if ([it[2] boolValue]) {   // 右侧蓝色圆点
            NSMutableAttributedString *t = [[NSMutableAttributedString alloc] initWithString:it[0]
                attributes:@{NSFontAttributeName:[UIFont systemFontOfSize:16], NSForegroundColorAttributeName:[MTTheme text]}];
            [t appendAttributedString:[[NSAttributedString alloc] initWithString:@" •"
                attributes:@{NSFontAttributeName:[UIFont systemFontOfSize:16 weight:UIFontWeightBold],
                             NSForegroundColorAttributeName:[UIColor systemBlueColor]}]];
            lbl.attributedText = t;
        }
        [b addSubview:lbl];
        [b addTarget:self action:@selector(androidMenuTap:) forControlEvents:UIControlEventTouchUpInside];
        b.clipsToBounds = YES;
        b.backgroundColor = [UIColor clearColor];
        b.layer.cornerRadius = 0;   // 直角：与菜单卡片边缘对齐
        if (b.enabled) [MTMaterialRipple enableOnButton:b style:2];   // 安卓方形波浪（行本身直角）
        if (it.count > 4 && [it[4] boolValue]) { b.enabled = NO; b.alpha = 0.38; }   // 不可用项灰态（包内只读 / 文件夹分享 / 同目录移动）
        [host addSubview:b];
    }

    [mask addSubview:card];
    card.alpha = 1;                                  // 菜单文字不做渐显
    card.transform = CGAffineTransformMakeScale(0.94, 0.94);
    mask.alpha = 0;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(androidMenuMaskTap:)];
    tap.cancelsTouchesInView = NO;
    [mask addGestureRecognizer:tap];
    [win addSubview:mask];
    // 黑色背景比菜单晚 0.1s 淡入
    [UIView animateWithDuration:0.22 delay:0.10 options:UIViewAnimationOptionCurveEaseOut animations:^{
        mask.alpha = 1;
    } completion:nil];
    // 卡片只做弹出缩放，内容不淡入
    [UIView animateWithDuration:0.22 delay:0.02 options:UIViewAnimationOptionCurveEaseOut animations:^{
        card.transform = CGAffineTransformIdentity;
    } completion:nil];
    [self fadeOutPressGlow];
    [self logGesture:[NSString stringWithFormat:@"androidMenu shown for %@ (%lu items)", item.name, (unsigned long)items.count]];
}

-(void)androidMenuTap:(UIButton *)btn {
    MTFileItem *item = self.androidMenuItem;
    NSInteger idx = btn.tag;
    [self dismissAndroidMenu];
    if (!item || idx < 0 || idx >= (NSInteger)self.androidMenuBlocks.count) return;
    NSArray *it = self.androidMenuBlocks[idx];
    NSString *key = it[3];
    if (item.virtualItem) {
        if ([key isEqualToString:@"preview"]) {
            [self previewVirtualFile:item];
        } else if ([key isEqualToString:@"open"]) {
            [self pushHistory];
            self.currentDirectory = item.path;
            self.enterAnimated = YES;
            [self reloadData];
        } else if ([key isEqualToString:@"extractsub"]) {
            [self.delegate pane:self extractVirtualItems:@[item] toOtherPane:YES];
        } else if ([key isEqualToString:@"props"]) {
            [MTAlertCenter showWithTitle:item.name
                                  message:[NSString stringWithFormat:@"路径：%@\n大小：%@\n\n压缩包内条目为只读，修改请先解压。",
                                           item.path, item.sizeString.length ? item.sizeString : @"-"]];
        } else if ([key isEqualToString:@"share"] || [key isEqualToString:@"openwith"]) {
            NSString *tmp = [self exportVirtualItemToTemp:item];
            if (!tmp) { [MTAlertCenter showWithTitle:@"无法打开" message:@"这个条目读不出来，可能已加密或算法不支持。"]; return; }
            if ([key isEqualToString:@"share"]) [self openInOtherApp:[MTFileItem itemWithPath:tmp]];
            else [self showOpenWith:[MTFileItem itemWithPath:tmp]];
        }
        return;
    }
    if ([key isEqualToString:@"copy"]) {
        [self.delegate pane:self requestCopyItems:@[item] toOtherPane:YES];
    } else if ([key isEqualToString:@"move"]) {
        [self.delegate pane:self requestMoveItems:@[item] toOtherPane:YES];
    } else if ([key isEqualToString:@"delete"]) {
        [self.delegate pane:self requestDeleteItems:@[item]];
    } else if ([key isEqualToString:@"rename"]) {
        [self.delegate pane:self requestRenameItem:item];
    } else if ([key isEqualToString:@"tools"]) {
        [self showToolsMenuForItem:item];
    } else if ([key isEqualToString:@"zip"]) {
        [self compressItem:item];
    } else if ([key isEqualToString:@"props"]) {
        [self.delegate pane:self requestShowProperties:item];
    } else if ([key isEqualToString:@"share"]) {
        [self openInOtherApp:item];
    } else if ([key isEqualToString:@"openwith"]) {
        [self showOpenWith:item];
    } else if ([key isEqualToString:@"bookmark"]) {
        [self.delegate pane:self requestShowProperties:item];
    } else if ([key isEqualToString:@"evict"]) {
        [self evictToICloud:item];
    } else if ([key isEqualToString:@"debinfo"]) {
        [self editDebAtPath:item.path];
    } else if ([key isEqualToString:@"debinstall"]) {
        [self installDebAtPath:item.path sileo:NO];
    } else if ([key isEqualToString:@"debsileo"]) {
        [self installDebAtPath:item.path sileo:YES];
    }
}

#pragma mark - deb 快捷菜单

- (void)editDebAtPath:(NSString *)path {
    MTDebEditorController *vc = [[MTDebEditorController alloc] initWithDebPath:path];
    __weak typeof(self) ws = self;
    vc.onFinished = ^{ [ws reloadData]; };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    UIViewController *host = nil;
    if ([self.delegate respondsToSelector:@selector(topVC)]) host = [self.delegate performSelector:@selector(topVC)];
    if (!host) host = self.window.rootViewController;
    while (host.presentedViewController) host = host.presentedViewController;
    [host presentViewController:nav animated:YES completion:nil];
}

- (void)installDebAtPath:(NSString *)path sileo:(BOOL)sileo {
    if (sileo) {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *dir = @"/var/mobile/Documents/MTFileDeb";
        [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *dst = [dir stringByAppendingPathComponent:path.lastPathComponent];
        if (![fm copyItemAtPath:path toPath:dst error:nil]) {
            [MTAlertCenter showWithTitle:@"推送失败" message:@"复制到 Documents 失败（权限问题）"];
            return;
        }
        UIDocumentInteractionController *dc = [UIDocumentInteractionController interactionControllerWithURL:[NSURL fileURLWithPath:dst]];
        UIViewController *host = self.delegate ? [self.delegate performSelector:@selector(topVC)] : self.window.rootViewController;
        BOOL ok = [dc presentOpenInMenuFromRect:host.view.bounds inView:host.view animated:YES];
        if (!ok) {
            [MTAlertCenter showWithTitle:@"没有可用的安装器"
                                 message:[NSString stringWithFormat:@"已复制到：\n%@\n\n没有应用注册 .deb，请先安装 Sileo。", dst]];
        }
        return;
    }
    NSString *dpkg = MTSystemToolPath(@"dpkg");
    NSString *sh = MTSystemShellPath();
    // 必须把 dpkg 的真实退出码带出来：之前结尾是 echo，恒返回 0，把失败吞掉了
    NSString *cmd = [NSString stringWithFormat:@"'%@' -i '%@'; rc=$?; echo EXIT=$rc; exit $rc", dpkg ?: @"dpkg",
                     [path stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"]];
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSDictionary *r = nil;
        NSMutableString *trace = [NSMutableString string];
        if (!dpkg.length) {
            r = @{@"status": @(-1), @"output": @"找不到 dpkg（试过 /var/jb/usr/bin、/usr/bin 等）\n\n如果你用的是 TrollStore 版，deb 安装已关闭；越狱设备请在 Sileo 里确认 dpkg 已安装。"};
        } else {
            // 多路尝试：root 助手直连 → root 助手经 shell（补全环境）→ 普通权限
            NSDictionary *res = MTShellInstallDeb(path, NO, 240);
            [trace appendFormat:@"[dpkg -i] status=%d\n%@\n", [res[@"status"] intValue], res[@"output"] ?: @""];
            r = res;
            NSString *outStr = res[@"output"] ?: @"";
            BOOL depProblem = [outStr rangeOfString:@"dependency problems" options:NSCaseInsensitiveSearch].location != NSNotFound
                           || [outStr rangeOfString:@"depends on"].location != NSNotFound
                           || [outStr rangeOfString:@"依赖"].location != NSNotFound;
            if ([res[@"status"] intValue] != 0 && depProblem) {
                [trace appendString:@"\n[依赖不满足，改用 --force-depends 强制安装]\n"];
                res = MTShellInstallDeb(path, YES, 240);
                [trace appendFormat:@"[dpkg -i --force-depends] status=%d\n%@\n", [res[@"status"] intValue], res[@"output"] ?: @""];
                r = res;
            }
            if (!r) r = @{@"status": @(-1), @"output": @"没有可用的执行方式"};
            if ([r[@"status"] intValue] != 0) {
                NSString *probe = MTRootHelperProbe();
                NSString *hint = !MTRootHelperAvailable()
                    ? [NSString stringWithFormat:@"助手没有 setuid 位，dpkg 只能以 mobile 跑，必然报“需要超级用户权限”。\n请在终端执行：\nchown 0:0 /var/jb/usr/bin/mtroothelper && chmod 4755 /var/jb/usr/bin/mtroothelper\n然后重开 MT 管理器再试。"]
                    : [NSString stringWithFormat:@"root 助手存在，实测真实 uid = %@%@。", probe,
                       ([probe isEqualToString:@"0"] ? @"" : @"（真实 uid 不是 0，dpkg 必然拒绝；请用 1.1.0-12 之后的 deb）")];
                r = @{@"status": r[@"status"], @"output": [NSString stringWithFormat:@"%@\n\n全部尝试记录：\n%@", hint, trace]};
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [ws showToolOutputTitle:path.lastPathComponent command:cmd result:r];
            [ws reloadData];
        });
    });
}

- (UIButton *)androidMenuButtonWithTitle:(NSString *)t icon:(NSString *)icon frame:(CGRect)fr {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = fr;
    b.backgroundColor = [MTTheme isGlass] ? [UIColor colorWithWhite:1 alpha:0.08] : [MTTheme cell];
    b.layer.cornerRadius = 10;
    UIButtonConfiguration *cfg = [UIButtonConfiguration plainButtonConfiguration];
    cfg.title = t;
    cfg.image = [UIImage systemImageNamed:icon];
    cfg.imagePlacement = NSDirectionalRectEdgeLeading;
    cfg.imagePadding = 8;
    cfg.baseForegroundColor = [MTTheme text];
    cfg.contentInsets = NSDirectionalEdgeInsetsMake(0, 12, 0, 8);
    cfg.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey,id> * _Nonnull(NSDictionary<NSAttributedStringKey,id> * _Nonnull attrs) {
        NSMutableDictionary *d = [attrs mutableCopy];
        d[NSFontAttributeName] = [UIFont systemFontOfSize:13];
        return d;
    };
    b.configuration = cfg;
    b.tintColor = [MTTheme accent];
    [MTMaterialRipple enableOnButton:b style:0];
    return b;
}

- (void)androidMenuMaskTap:(UITapGestureRecognizer *)g {
    UIView *mask = g.view;
    UIView *card = mask.subviews.firstObject;
    CGPoint p = [g locationInView:mask];
    if (card && CGRectContainsPoint(card.frame, p)) return;   // 点卡片交给按钮
    [self dismissAndroidMenu];
}

- (void)dismissAndroidMenu {
    [self fadeOutPressGlow];
    UIView *mask = nil;
    for (UIView *v in self.window.subviews) if (v.tag == 9778) mask = v;
    if (!mask) return;
    UIView *card = mask.subviews.firstObject;
    [UIView animateWithDuration:0.16 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        mask.alpha = 0;
        card.alpha = 0;
        card.transform = CGAffineTransformMakeScale(0.97, 0.97);
    } completion:^(BOOL f){ [mask removeFromSuperview]; }];
}


- (void)compressItems:(NSArray<MTFileItem *> *)items {
    if (!items.count) return;
    UIViewController *vc = nil;
    if ([self.delegate isKindOfClass:[UIViewController class]]) vc = (UIViewController *)self.delegate;
    if (!vc) vc = self.window.rootViewController;
    if (!vc) return;
    // 「压缩到另一窗口路径」= 副窗口当前目录（虚拟压缩包内则退回它所在的真实目录）
    NSString *other = self.peerDirectory;
    if ([other hasPrefix:@"zipv://"]) {
        NSString *real = [MTFilePaneView zipPathOfVirtual:other];
        other = real.stringByDeletingLastPathComponent;
    }
    if ([other isEqualToString:self.currentDirectory]) other = nil;
    [MTCompressCenter presentPanelFrom:vc items:items otherDir:other];
}

#pragma mark - Data


- (void)setSortByName:(BOOL)byName { _sortByName = byName; [self applyFilterAndSort]; [self.tableView reloadData]; }

- (MTFileItem *)focusedItem {
    NSArray *sel = [self selectedItems];
    if (sel.count) return sel.firstObject;
    return [MTFileItem itemWithPath:self.currentDirectory];
}

- (NSArray<MTFileItem *> *)selectedItems {
    NSMutableArray *sel = [NSMutableArray array];
    for (MTFileItem *it in self.filteredItems) if (it.selected && it != self.parentItem) [sel addObject:it];
    return sel;
}

- (CGFloat)currentMultiSelDist {
    NSNumber *v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_multisel_dist"];
    return v ? [v floatValue] : 24.0;
}


- (void)enterMultiSelectWithItem:(MTFileItem *)item atIndexPath:(NSIndexPath *)ip {
    self.multiSelectMode = YES;
    item.selected = YES;
    [self.delegate paneDidRequestPrimary:self];   // 操作哪栏哪栏为主
    // 蓝色渐变动画 0.3s
    UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:ip];
    UIColor *blue = [UIColor colorWithRed:0.16 green:0.42 blue:0.87 alpha:0.40];
    [UIView animateWithDuration:0.30 animations:^{
        cell.backgroundColor = blue;
        cell.textLabel.textColor = [UIColor whiteColor];
        cell.detailTextLabel.textColor = [UIColor colorWithWhite:1 alpha:0.85];
    }];
    [self.tableView reloadData];
    [self.delegate paneDidChangeMultiSelect:self];
}


- (void)gotoPathString:(NSString *)path {
    if (!path.length) return;
    BOOL isDir = NO;
    BOOL ok = [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isDir];
    if (!ok || !isDir) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"路径无效" message:@"不存在或不是文件夹" preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
        UIViewController *vc = [self.delegate performSelector:@selector(topVC)];
        [vc presentViewController:ac animated:YES completion:nil];
        return;
    }
    [self pushHistory];
    self.currentDirectory = path;
    self.enterAnimated = YES;
    [self reloadData];
}

- (void)setFilterText:(NSString *)text {
    _filterText = [text copy];
    [self applyFilterAndSort];
    [self.tableView reloadData];
    [self updateEmptyState];
}

- (NSString *)filterText { return _filterText; }

- (void)invertSelection {
    for (MTFileItem *it in self.filteredItems) {
        if (it == self.parentItem) continue;
        it.selected = !it.selected;
    }
    self.multiSelectMode = YES;
    [self.tableView reloadData];
    [self.delegate paneDidChangeMultiSelect:self];
}

- (void)selectSameType {
    MTFileItem *ref = [self selectedItems].firstObject;
    if (!ref) return;
    NSString *ext = ref.path.pathExtension.lowercaseString;
    BOOL dir = ref.isDirectory;
    for (MTFileItem *it in self.filteredItems) {
        if (it == self.parentItem) continue;
        if (dir) { if (it.isDirectory) it.selected = YES; }
        else if (!it.isDirectory && [it.path.pathExtension.lowercaseString isEqualToString:ext]) it.selected = YES;
    }
    self.multiSelectMode = YES;
    [self.tableView reloadData];
    [self.delegate paneDidChangeMultiSelect:self];
}

- (void)selectAll {
    for (MTFileItem *it in self.filteredItems) {
        if (it != self.parentItem) it.selected = YES;
    }
    self.multiSelectMode = YES;
    [self.tableView reloadData];
    [self.delegate paneDidChangeMultiSelect:self];
}


- (void)clearSelection {
    for (MTFileItem *it in self.filteredItems) it.selected = NO;
    [self.tableView reloadData];
}


- (void)exitMultiSelect {
    self.multiSelectMode = NO;
    for (MTFileItem *it in self.filteredItems) it.selected = NO;
    [self.tableView reloadData];
    [self.delegate paneDidChangeMultiSelect:self];
}

// 长按菜单：普通模式=单项；多选模式=批量（作用于所有选中项）


- (void)showBatchMenu {
    NSArray *sel = [self selectedItems];
    if (!sel.count) { [self exitMultiSelect]; return; }
    if ([self.currentDirectory hasPrefix:@"zipv://"]) {
        // 压缩包内批量：复制语义 = 解压到副文件夹，移动/删除不可用
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"已选 %lu 项（压缩包内只读）", (unsigned long)sel.count] message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        [ac addAction:[UIAlertAction actionWithTitle:@"全选" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self selectAll]; }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"解压到副文件夹" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self.delegate pane:self extractVirtualItems:sel toOtherPane:YES];
            [self exitMultiSelect];
        }]];
        UIAlertAction *mv = [UIAlertAction actionWithTitle:@"移动到另一窗口" style:UIAlertActionStyleDefault handler:nil];
        mv.enabled = NO;
        [ac addAction:mv];
        [ac addAction:[UIAlertAction actionWithTitle:@"取消多选" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self exitMultiSelect]; }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        UIViewController *vc = [self.delegate performSelector:@selector(topVC)];
        [vc presentViewController:ac animated:YES completion:nil];
        return;
    }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"已选 %lu 项", (unsigned long)sel.count] message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"全选" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self selectAll];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"反选" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self invertSelection];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"类选（同类型）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self selectSameType];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"复制到另一窗口" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self.delegate pane:self requestCopyItems:sel toOtherPane:YES];
        [self exitMultiSelect];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"移动到另一窗口" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self.delegate pane:self requestMoveItems:sel toOtherPane:YES];
        [self exitMultiSelect];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"压缩为 zip" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self compressItems:sel];
        [self exitMultiSelect];
    }]];
    UIAlertAction *del = [UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [self.delegate pane:self requestDeleteItems:sel];
        [self exitMultiSelect];
    }];
    [ac addAction:del];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消多选" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self exitMultiSelect];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    UIViewController *vc = [self.delegate performSelector:@selector(topVC)];
    [vc presentViewController:ac animated:YES completion:nil];
}



#pragma mark - 工具菜单（root 提权 / Filza 脚本）

- (void)showToolsMenuForItem:(MTFileItem *)item {
    // 安卓 MT 风格工具面板；「更多工具」里保留旧的 root 命令 / 哈希 / 压缩 / 脚本
    NSArray *sel = self.multiSelectMode ? [self selectedItems] : nil;
    if (sel.count < 2) sel = @[item];
    __weak typeof(self) ws = self;
    UIWindow *win = self.window ?: [UIApplication sharedApplication].keyWindow;
    [MTToolsPanel showForItem:item items:sel window:win done:^{
        [ws reloadData];
    } legacy:^{
        [ws showLegacyToolsSheetForItem:item];
    }];
}

- (void)showLegacyToolsSheetForItem:(MTFileItem *)item {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"工具" message:item.name
                                                         preferredStyle:UIAlertControllerStyleActionSheet];
    NSString *rootTitle = MTRootHelperAvailable() ? @"以 root 运行命令…" : @"以 root 运行命令…（未装提权助手）";
    [ac addAction:[UIAlertAction actionWithTitle:rootTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self promptRootCommandForItem:item];
    }]];

    if (!item.isDirectory) {
        [ac addAction:[UIAlertAction actionWithTitle:@"计算 MD5" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self showHashForItem:item algorithm:@"md5"];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"计算 SHA1" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self showHashForItem:item algorithm:@"sha1"];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"计算 SHA256" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self showHashForItem:item algorithm:@"sha256"];
        }]];
        if ([MTFileStore isArchivePath:item.path]) {
            [ac addAction:[UIAlertAction actionWithTitle:@"查看压缩包" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                [self viewArchive:item];
            }]];
        }
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"压缩为 zip" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self compressItem:item];
    }]];

    NSArray<MTFilzaScript *> *scripts = [MTFilzaScript allScripts];
    if (scripts.count) {
        [ac addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"Filza 脚本（%lu）", (unsigned long)scripts.count]
                                             style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self showFilzaScriptsForItem:item];
        }]];
    } else {
        UIAlertAction *na = [UIAlertAction actionWithTitle:@"Filza 脚本（未安装）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *sa) {
            [MTAlertCenter showWithTitle:@"没有可用的脚本"
                                  message:[NSString stringWithFormat:@"把 .script 放进 %@ 后即可在此运行。", [MTFilzaScript scriptsDirectory]]];
        }];
        [ac addAction:na];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    UIViewController *vc = [self.delegate performSelector:@selector(topVC)];
    while (vc.presentedViewController) vc = vc.presentedViewController;
    ac.popoverPresentationController.sourceView = self;
    [vc presentViewController:ac animated:YES completion:nil];
}

- (void)showHashForItem:(MTFileItem *)item algorithm:(NSString *)alg {
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSData *data = [NSData dataWithContentsOfFile:item.path options:NSDataReadingMappedIfSafe error:NULL];
        NSString *hex = [MTFileStore hexDigestOfData:data algorithm:alg];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!hex.length) {
                [MTAlertCenter showWithTitle:@"计算失败" message:@"读不到这个文件（可能没有权限）。"];
                return;
            }
            [MTAlertCenter showWithTitle:[alg uppercaseString]
                                 message:[NSString stringWithFormat:@"%@\n\n%@", item.name, hex]];
            (void)ws;
        });
    });
}

- (NSString *)shellQuote:(NSString *)s {
    NSMutableString *m = [[NSMutableString alloc] initWithString:@"'"];
    for (NSInteger i = 0; i < (NSInteger)s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if (c == '\'') [m appendString:@"'\\''"];
        else [m appendFormat:@"%C", c];
    }
    [m appendString:@"'"];
    return m;
}

- (void)promptRootCommandForItem:(MTFileItem *)item {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"以 root 运行"
                                                                message:[NSString stringWithFormat:@"工作目录：%@\n命令输出会显示在结果面板。", item.path.stringByDeletingLastPathComponent]
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"例如 ls -la /var/jb";
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"运行" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *cmd = ac.textFields.firstObject.text;
        if (!cmd.length) return;
        NSString *cwd = item.path.stringByDeletingLastPathComponent;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSDictionary *r = MTShellRunAsRoot(cmd, cwd, 45);
            dispatch_async(dispatch_get_main_queue(), ^{
                [self showToolOutputTitle:@"root 命令结果"
                                  command:cmd
                                   result:r];
            });
        });
    }]];
    UIViewController *vc = [self.delegate performSelector:@selector(topVC)];
    while (vc.presentedViewController) vc = vc.presentedViewController;
    [vc presentViewController:ac animated:YES completion:nil];
}

- (void)showFilzaScriptsForItem:(MTFileItem *)item {
    NSArray<MTFilzaScript *> *scripts = [MTFilzaScript allScripts];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Filza 脚本" message:item.name
                                                         preferredStyle:UIAlertControllerStyleActionSheet];
    for (MTFilzaScript *s in scripts) {
        [ac addAction:[UIAlertAction actionWithTitle:s.name style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self runFilzaScript:s onItem:item];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    UIViewController *vc = [self.delegate performSelector:@selector(topVC)];
    while (vc.presentedViewController) vc = vc.presentedViewController;
    ac.popoverPresentationController.sourceView = self;
    [vc presentViewController:ac animated:YES completion:nil];
}

- (void)runFilzaScript:(MTFilzaScript *)script onItem:(MTFileItem *)item {
    NSMutableArray<NSString *> *answers = [NSMutableArray array];
    __block NSInteger idx = 0;
    __weak typeof(self) ws = self;
    void (^next)(void);
    next = ^{
        if (idx >= (NSInteger)script.inputs.count) {
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                NSDictionary *r = [script runOnPath:item.path inputs:answers];
                dispatch_async(dispatch_get_main_queue(), ^{
                    [ws showToolOutputTitle:[NSString stringWithFormat:@"脚本：%@", script.name]
                                  command:script.name
                                   result:r];
                });
            });
            return;
        }
        NSString *prompt = script.inputs[idx];
        UIAlertController *in = [UIAlertController alertControllerWithTitle:script.name message:prompt
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [in addTextFieldWithConfigurationHandler:nil];
        [in addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [in addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [answers addObject:in.textFields.firstObject.text ?: @""];
            idx++;
            next();
        }]];
        UIViewController *vc = [ws.delegate performSelector:@selector(topVC)];
        while (vc.presentedViewController) vc = vc.presentedViewController;
        [vc presentViewController:in animated:YES completion:nil];
    };
    if (script.warning.length) {
        UIAlertController *w = [UIAlertController alertControllerWithTitle:script.name message:script.warning
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [w addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [w addAction:[UIAlertAction actionWithTitle:@"执行" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { next(); }]];
        UIViewController *vc = [self.delegate performSelector:@selector(topVC)];
        while (vc.presentedViewController) vc = vc.presentedViewController;
        [vc presentViewController:w animated:YES completion:nil];
    } else {
        next();
    }
}

- (void)showToolOutputTitle:(NSString *)title command:(NSString *)cmd result:(NSDictionary *)r {
    NSString *out = r[@"output"] ?: @"";
    NSInteger st = [r[@"status"] integerValue];
    if (!out.length) out = @"（无输出）";
    UIViewController *vc = [self.delegate performSelector:@selector(topVC)];
    while (vc.presentedViewController) vc = vc.presentedViewController;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"%@（退出码 %ld）", title, (long)st]
                                                                message:out
                                                         preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) ws = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"拷贝输出" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [UIPasteboard generalPasteboard].string = out;
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:ac animated:YES completion:nil];
}

#pragma mark - 压缩包虚拟目录（zipv://<zipPath>#<inner>）

+ (NSString *)zipPathOfVirtual:(NSString *)virtualPath {
    if (![virtualPath hasPrefix:@"zipv://"]) return nil;
    NSString *rest = [virtualPath substringFromIndex:7];
    NSRange h = [rest rangeOfString:@"#"];
    return h.location == NSNotFound ? rest : [rest substringToIndex:h.location];
}

+ (NSString *)zipInnerOfVirtual:(NSString *)virtualPath {
    if (![virtualPath hasPrefix:@"zipv://"]) return @"";
    NSString *rest = [virtualPath substringFromIndex:7];
    NSRange h = [rest rangeOfString:@"#"];
    return h.location == NSNotFound ? @"" : [rest substringFromIndex:h.location + 1];
}

+ (NSString *)zipParentFallback {
    return @"/var/mobile/Documents/MTFile";
}

+ (NSString *)virtualParentOf:(NSString *)virtualPath {
    NSString *zip = [self zipPathOfVirtual:virtualPath];
    NSString *inner = [self zipInnerOfVirtual:virtualPath];
    if (!inner.length) return zip.stringByDeletingLastPathComponent;
    NSString *parent = inner.stringByDeletingLastPathComponent;
    return parent.length ? [NSString stringWithFormat:@"zipv://%@#%@", zip, parent]
                         : [NSString stringWithFormat:@"zipv://%@#", zip];
}

- (void)updateEmptyState {
    UILabel *l = (UILabel *)[self viewWithTag:9001];
    BOOL empty = self.deepSearch ? (self.filteredItems.count == 0) : (self.filteredItems.count <= 1);   // 只有 ".." 视为空
    if (!empty) { l.hidden = YES; return; }
    if (!l) {
        l = [[UILabel alloc] initWithFrame:CGRectZero];
        l.tag = 9001;
        l.textAlignment = NSTextAlignmentCenter;
        l.numberOfLines = 0;
        l.font = [UIFont systemFontOfSize:13];
        l.textColor = [MTTheme textDim];
        l.backgroundColor = [UIColor clearColor];
        [self addSubview:l];
    }
    if (self.deepSearch) l.text = @"没有匹配的文件\n（已搜索包含子目录的全部层级）";
    else l.text = [self.currentDirectory hasPrefix:@"zipv://"] ? @"压缩包内没有可读取的条目\n（可能已加密或为分卷压缩）"
                                                               : @"这里没有文件";
    l.frame = CGRectMake(16, CGRectGetMidY(self.bounds) - 30, self.bounds.size.width - 32, 60);
    l.hidden = NO;
    [self bringSubviewToFront:l];
}

- (void)cacheZipEntries:(NSString *)zipPath entries:(NSArray *)entries {
    self.mtZipCachePath = zipPath;
    self.mtZipCacheEntries = entries;
}

- (void)reloadVirtualZip {
    [self clearNewFileMarks];
    NSString *zip = [MTFilePaneView zipPathOfVirtual:self.currentDirectory];
    // inner 去掉前导/尾部斜杠，避免根目录拼出 "#/d" 后前缀带前导斜杠匹配失败
    NSString *inner = [[MTFilePaneView zipInnerOfVirtual:self.currentDirectory]
                       stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
    NSArray *entries;
    if (self.mtZipCachePath && [self.mtZipCachePath isEqualToString:zip] && self.mtZipCacheEntries.count) {
        entries = self.mtZipCacheEntries;   // 打开时已经读到的那份，别重读（重读可能并发/状态不同读空）
    } else {
        entries = MTArchiveListEntries(zip);
    }
    MTActivityLog(@"压缩包", [NSString stringWithFormat:@"%@ entries=%lu engine=%ld", zip.lastPathComponent, (unsigned long)entries.count, (long)MTArchiveEngine()]);
    NSMutableArray *diagLines = [NSMutableArray array];
    NSMutableArray *items = [NSMutableArray array];
    NSMutableSet *seenDirs = [NSMutableSet set];
    NSString *prefix = inner.length ? [inner stringByAppendingString:@"/"] : @"";
    prefix = [prefix stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    for (NSDictionary *e in entries) {
        NSString *name = e[@"name"];
        if (![name isKindOfClass:[NSString class]]) {
            [diagLines addObject:[NSString stringWithFormat:@"  (非字符串:%@)", NSStringFromClass([e class])]];
            continue;
        }
        if (prefix.length && ![name hasPrefix:prefix]) {
            [diagLines addObject:[NSString stringWithFormat:@"  跳过前缀:name=[%@](len%lu) prefix=[%@](len%lu)", name, (unsigned long)name.length, prefix, (unsigned long)prefix.length]];
            continue;
        }
        NSString *rel = [name substringFromIndex:prefix.length];
        if (!rel.length) {
            [diagLines addObject:[NSString stringWithFormat:@"  跳过空名:name=[%@]", name]];
            continue;
        }
        NSRange slash = [rel rangeOfString:@"/"];
        MTFileItem *vi;
        if (slash.location != NSNotFound) {
            NSString *d = [rel substringToIndex:slash.location];
            if (!d.length || [seenDirs containsObject:d]) continue;
            [seenDirs addObject:d];
            NSString *sub = inner.length ? [inner stringByAppendingFormat:@"/%@", d] : d;
            vi = [MTFileItem virtualItemWithName:d
                                            path:[NSString stringWithFormat:@"zipv://%@#%@", zip, sub]
                                     isDirectory:YES size:0];
        } else {
            NSString *sub = inner.length ? [inner stringByAppendingFormat:@"/%@", rel] : rel;
            vi = [MTFileItem virtualItemWithName:rel
                                            path:[NSString stringWithFormat:@"zipv://%@#%@", zip, sub]
                                     isDirectory:NO
                                            size:[e[@"size"] longLongValue]];
        }
        vi.modDate = e[@"mtime"];
        [items addObject:vi];
        if (diagLines.count < 8) [diagLines addObject:[NSString stringWithFormat:@"  ok:name=[%@] rel=[%@]", name, rel]];
    }
    [items sortUsingComparator:^NSComparisonResult(MTFileItem *a, MTFileItem *b) {
        if (a.isDirectory != b.isDirectory) return a.isDirectory ? NSOrderedAscending : NSOrderedDescending;
        return [a.name localizedStandardCompare:b.name];
    }];
    // 记着的内部路径可能已经失效（上次浏览位置残留），前缀一配不上就整目录空。
    // 这种情况下退回压缩包根目录重渲染一次，避免“明明有文件却空白”。
    if (!items.count && inner.length) {
        self.currentDirectory = [NSString stringWithFormat:@"zipv://%@#", zip];
        [self reloadVirtualZip];
        return;
    }
    self.items = items;
    [self applyFilterAndSort];
    [self.tableView reloadData];
    [self updateEmptyState];
    if (!items.count) {
        // 虚拟目录渲染不出条目：通知 VC 解压到临时目录，用普通文件目录浏览兜底（只回退一次）
        if (!self.mtZipFellBack && [self.delegate respondsToSelector:@selector(pane:fallbackZipToTemp:)]) {
            self.mtZipFellBack = YES;
            [self.delegate pane:self fallbackZipToTemp:zip];
        }
        static BOOL showed = NO;
        if (!showed) {
            showed = YES;
            NSString *diag = MTArchiveDebugInfo(zip);
            MTActivityLog(@"压缩包诊断", diag);
            NSString *detail = [diagLines componentsJoinedByString:@"\n"];
            [MTAlertCenter showWithTitle:@"压缩包内没有条目"
                                  message:[NSString stringWithFormat:@"%@\nentries=%lu inner='%@' prefix='%@'\n%@\n\n%@", zip.lastPathComponent, (unsigned long)entries.count, inner, prefix, detail, diag]];
        }
    }
    if (self.enterAnimated) { self.enterAnimated = NO; [self animateRowsIn]; }
    [self mtRestoreScrollForCurrentPath];
}

// ---- “我的 iPhone”：真实 File Provider 存储 + 各应用共享 Documents 的虚拟挂载 ----
static NSString *MTLocalStorageRoot(void) {
    static NSString *found; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *root = @"/var/mobile/Containers/Shared/AppGroup";
        MTWQGrantRoots();   // WQ 变体：先拿 App Group 容器的 token，否则列出来是空
        for (NSString *uuid in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:root error:NULL] ?: @[]) {
            NSString *dir = [root stringByAppendingPathComponent:uuid];
            NSDictionary *meta = [NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"]];
            if ([meta[@"MCMMetadataIdentifier"] isEqual:@"group.com.apple.FileProvider.LocalStorage"]) {
                found = [dir stringByAppendingPathComponent:@"File Provider Storage"];
                break;
            }
        }
    });
    return found;
}

static BOOL MTAppInfoBool(id proxy, NSString *key) {
    SEL sel = NSSelectorFromString(@"objectForInfoDictionaryKey:ofClass:");
    if (![proxy respondsToSelector:sel]) return NO;
    id v = ((id (*)(id, SEL, id, Class))objc_msgSend)(proxy, sel, key, [NSNumber class]);
    return [v isKindOfClass:[NSNumber class]] && [v boolValue];
}

// LSSupportsOpeningDocumentsInPlace 在 LaunchServices 的 Info.plist 副本里通常是 nil，
// 必须问 -supportsOpenInPlace（proxy 自己或对应 LSApplicationRecord），最后才回退 plist
static BOOL MTAppSupportsOpenInPlace(id proxy) {
    SEL sel = NSSelectorFromString(@"supportsOpenInPlace");
    if ([proxy respondsToSelector:sel]) return ((BOOL (*)(id, SEL))objc_msgSend)(proxy, sel);
    SEL recSel = NSSelectorFromString(@"correspondingApplicationRecord");
    id rec = [proxy respondsToSelector:recSel] ? ((id (*)(id, SEL))objc_msgSend)(proxy, recSel) : nil;
    if (rec && [rec respondsToSelector:sel]) return ((BOOL (*)(id, SEL))objc_msgSend)(rec, sel);
    return MTAppInfoBool(proxy, @"LSSupportsOpeningDocumentsInPlace");
}

// 文件 App 给共享目录用的显示名：应用有 iCloud 容器时用 FPAppMetadata 的自定义名
static NSString *MTAppFolderName(id proxy, NSString *bid) {
    Class meta = NSClassFromString(@"FPAppMetadata");
    SEL custom = NSSelectorFromString(@"_localizedCustomDisplayNameForAppProxy:");
    if (meta && [meta respondsToSelector:custom]) {
        id c = ((id (*)(id, SEL, id))objc_msgSend)((id)meta, custom, proxy);
        if ([c isKindOfClass:[NSString class]] && [c length]) return c;
    }
    SEL nameSel = NSSelectorFromString(@"localizedName");
    if ([proxy respondsToSelector:nameSel]) {
        id n = ((id (*)(id, SEL))objc_msgSend)(proxy, nameSel);
        if ([n isKindOfClass:[NSString class]] && [n length]) return n;
    }
    return bid;
}

// 取应用图标：先试 UIKit 私有接口，再试 LaunchServices 图标数据，最后扫包内 png
static UIImage *MTAppIconForProxy(id proxy) {
    NSString *bid = [proxy respondsToSelector:@selector(bundleIdentifier)] ? [proxy bundleIdentifier] : nil;
    // 别用 +[UIImage _applicationIconImageForBundleIdentifier:format:scale:]：
    // 它会拉 IconServices 的 CoreImage 共享上下文，部分机器上在 CI::GLContext 空指针崩
    // 2) LSApplicationProxy 图标数据（多个 variant 都试）
    SEL dataSel = NSSelectorFromString(@"iconDataForVariant:");
    if ([proxy respondsToSelector:dataSel]) {
        for (int v = 2; v >= 0; v--) {
            id d = ((id (*)(id, SEL, int))objc_msgSend)(proxy, dataSel, v);
            if ([d isKindOfClass:[NSData class]] && [(NSData *)d length]) {
                UIImage *img = [UIImage imageWithData:d];
                if (img) return img;
            }
        }
    }
    // 3) 包内的 AppIcon png（侧载应用通常还在）
    NSURL *bundle = [proxy respondsToSelector:@selector(bundleURL)] ? [proxy bundleURL] : nil;
    if ([bundle isKindOfClass:[NSURL class]]) {
        NSArray *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:bundle.path error:NULL] ?: @[];
        NSArray *preferred = @[@"AppIcon60x60@3x.png", @"AppIcon60x60@2x.png", @"AppIcon60x60.png",
                               @"Icon-60@3x.png", @"Icon-60@2x.png", @"Icon-60.png"];
        for (NSString *f in preferred) {
            if ([files containsObject:f]) {
                UIImage *img = [UIImage imageWithContentsOfFile:[bundle.path stringByAppendingPathComponent:f]];
                if (img) return img;
            }
        }
        for (NSString *f in files) {
            if ([f hasSuffix:@".png"] && [f hasPrefix:@"AppIcon"]) {
                UIImage *img = [UIImage imageWithContentsOfFile:[bundle.path stringByAppendingPathComponent:f]];
                if (img) return img;
            }
        }
    }
    return nil;
}

// 与“文件”App 相同规则：开了文件共享 + 原地打开，或文档浏览器；只列非空 Documents，同名只留一个
static NSArray<NSDictionary *> *MTSharedAppDocuments(void) {
    static NSArray *cache; static CFTimeInterval at = -100;
    if (cache && CACurrentMediaTime() - at < 3.0) return cache;
    NSMutableArray *out = [NSMutableArray array];
    @try {
        static dispatch_once_t onceTok;
        dispatch_once(&onceTok, ^{
            dlopen("/System/Library/Frameworks/MobileCoreServices.framework/MobileCoreServices", RTLD_LAZY);
            dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_LAZY);
        });
        Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
        id ws = [wsCls respondsToSelector:@selector(defaultWorkspace)] ? [(id)wsCls defaultWorkspace] : nil;
        MTWQGrantRoots();   // 上面 LS 枚举在 WQ 环境常为空，先补 App Group / 数据容器权限
        SEL allSel = NSSelectorFromString(@"allInstalledApplications");
        NSArray *apps = [ws respondsToSelector:allSel] ? ((id (*)(id, SEL))objc_msgSend)(ws, allSel) : nil;
        if (![apps isKindOfClass:[NSArray class]]) apps = @[];
        SEL shareSel = NSSelectorFromString(@"fileSharingEnabled");
        NSMutableDictionary *byName = [NSMutableDictionary dictionary];
        for (id p in apps) {
            BOOL shares = [p respondsToSelector:shareSel] && ((BOOL (*)(id, SEL))objc_msgSend)(p, shareSel);
            BOOL openInPlace = MTAppSupportsOpenInPlace(p);
            BOOL browser = MTAppInfoBool(p, @"UISupportsDocumentBrowser");
            if (!((shares && openInPlace) || browser)) continue;
            NSString *bid = [p respondsToSelector:@selector(bundleIdentifier)] ? [p bundleIdentifier] : nil;
            if (![bid isKindOfClass:[NSString class]] || !bid.length) continue;
            NSURL *data = [p respondsToSelector:@selector(dataContainerURL)] ? [p dataContainerURL] : nil;
            if (![data isKindOfClass:[NSURL class]]) continue;
            NSString *docs = [data.path stringByAppendingPathComponent:@"Documents"];
            // iOS 26/27：容器父目录的授权拿不到，但每个 App 自己的容器可以单独授权；
            // 不先 grant 的话 contentsOfDirectory 必失败，整个列表就成了空的
            NSArray *docList = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:docs error:NULL];
            if (!docList && (MTWQGrant(data.path) || MTWQGrant(docs)))
                docList = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:docs error:NULL];
            if (docList.count == 0) continue;
            NSString *name = MTAppFolderName(p, bid);
            NSDictionary *had = byName[name];
            if (!had || [bid compare:had[@"bid"]] == NSOrderedAscending) {
                NSMutableDictionary *md = [@{@"path": docs, @"name": name, @"bid": bid} mutableCopy];
                UIImage *icon = MTAppIconForProxy(p);
                if (icon) md[@"icon"] = icon;
                byName[name] = md;
            }
        }
        [out addObjectsFromArray:byName.allValues];
        [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"name"] localizedStandardCompare:b[@"name"]];
        }];
    } @catch (__unused NSException *e) {
    }
    cache = out; at = CACurrentMediaTime();
    return out;
}

// 记住离开某个目录时的竖向滚动位置，回来时还原（压缩包内目录同理）
- (void)mtSaveScrollForCurrentPath {
    if (!self.mtScrollMemory) self.mtScrollMemory = [NSMutableDictionary dictionary];
    if (self.mtScrollLastPath.length && ![self.mtScrollLastPath isEqualToString:self.currentDirectory]) {
        CGFloat y = self.tableView.contentOffset.y;
        if (y > 4) self.mtScrollMemory[self.mtScrollLastPath] = @(y);
    }
    self.mtScrollLastPath = self.currentDirectory;
}

- (void)mtRestoreScrollForCurrentPath {
    if (!self.mtScrollMemory) self.mtScrollMemory = [NSMutableDictionary dictionary];
    NSNumber *y = self.mtScrollMemory[self.currentDirectory];
    if (!y) return;
    __weak typeof(self) ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        CGFloat maxY = MAX(0, ws.tableView.contentSize.height - ws.tableView.bounds.size.height + ws.tableView.contentInset.bottom);
        CGFloat target = MIN(y.doubleValue, maxY);
        [ws.tableView setContentOffset:CGPointMake(0, target) animated:NO];
    });
}

- (void)reloadData {
    [self mtSaveScrollForCurrentPath];
    if ([self.currentDirectory hasPrefix:@"zipv://"]) {
        [self reloadVirtualZip];
        [self.delegate paneDidNavigate:self];
        return;
    }
    NSError *err = nil;
    // 必须走 MTFileStore：iCloud 未下载的占位是 .foo.txt.icloud（点开头），
    // 直接读目录再过滤隐藏文件会把它们整条丢掉（这就是灰行一直不出现的原因）
    NSMutableArray *items = [[MTFileStore contentsOfDirectory:self.currentDirectory error:&err] mutableCopy];
    if (!items) {
        self.mtLastListError = [NSString stringWithFormat:@"%@(%ld)", err.localizedDescription ?: @"读取失败", (long)err.code];
        self.items = @[];
        [self applyFilterAndSort];
        [self.tableView reloadData];
        [self mtRestoreScrollForCurrentPath];
        return;
    }
    if (self.hiddenFilesVisible) {
        NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:self.currentDirectory error:NULL];
        for (NSString *name in names) {
            if (![name hasPrefix:@"."] || [name hasSuffix:@".icloud"]) continue;   // 占位已由上面处理
            MTFileItem *item = [MTFileItem itemWithPath:[self.currentDirectory stringByAppendingPathComponent:name]];
            if (item) [items addObject:item];
        }
    }
    // “我的 iPhone”根：把各应用共享的 Documents 作为虚拟条目挂进同一份列表（物理上不在这个目录）
    NSString *lsRoot = MTLocalStorageRoot();
    if (lsRoot.length && [self.currentDirectory isEqualToString:lsRoot]) {
        for (NSDictionary *f in MTSharedAppDocuments()) {
            MTFileItem *it = [MTFileItem itemWithPath:f[@"path"]];
            if (!it) it = [MTFileItem new];
            it.path = f[@"path"];
            it.name = f[@"name"];
            it.isDirectory = YES;
            it.type = MTFileTypeFolder;
            it.appFolder = f[@"bid"];
            it.appIcon = f[@"icon"];
            [items addObject:it];
        }
    }
    [items sortUsingComparator:^NSComparisonResult(MTFileItem *a, MTFileItem *b) {
        if (a.isDirectory != b.isDirectory) return a.isDirectory ? NSOrderedAscending : NSOrderedDescending;
        return [a.name localizedStandardCompare:b.name];
    }];
    self.mtLastListError = nil;
    self.items = items;

    [self applyFilterAndSort];
    [self.tableView reloadData];
    [self updateEmptyState];
    if (self.enterAnimated) {
        self.enterAnimated = NO;
        [self animateRowsIn];
    }
    [self mtRestoreScrollForCurrentPath];
    [self.delegate paneDidNavigate:self];
}

- (void)setFilterType:(NSInteger)t { _filterType = t; [self applyFilterAndSort]; [self.tableView reloadData]; [self updateEmptyState]; }
- (void)setSortMode:(NSInteger)m {
    _sortMode = m;
    [self mtSaveSortPrefs];
    [self applyFilterAndSort];
    [self.tableView reloadData];
    [self updateEmptyState];
}
- (void)toggleHiddenFiles {
    _hiddenFilesVisible = !_hiddenFilesVisible;
    [self applyFilterAndSort];
    [self.tableView reloadData];
    [self updateEmptyState];
}

- (void)applyFilterAndSort {
    NSArray *src = self.deepSearch ? (self.deepResults ?: @[]) : self.items;
    if (!self.deepSearch && self.searchQuery.length) {
        src = [src filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"name CONTAINS[cd] %@", self.searchQuery]];
    }
    if (self.filterText.length) {
        NSString *ft = self.filterText;
        BOOL neg = NO, regex = NO;
        NSString *pat = ft;
        if ([ft hasPrefix:@"!/"]) { neg = YES; regex = YES; pat = [ft substringFromIndex:2]; }
        else if ([ft hasPrefix:@"/"]) { regex = YES; pat = [ft substringFromIndex:1]; }
        else if ([ft hasPrefix:@"!"]) { neg = YES; pat = [ft substringFromIndex:1]; }
        if (regex) {
            NSError *re = nil;
            NSRegularExpression *rege = [NSRegularExpression regularExpressionWithPattern:pat options:NSRegularExpressionCaseInsensitive error:&re];
            if (rege) {
                src = [src filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(MTFileItem *it, NSDictionary *b) {
                    NSRange r = [rege rangeOfFirstMatchInString:it.name ?: @"" options:0 range:NSMakeRange(0, (it.name ?: @"").length)];
                    BOOL hit = r.location != NSNotFound;
                    return neg ? !hit : hit;
                }]];
            }
        } else if (pat.length) {
            src = [src filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(MTFileItem *it, NSDictionary *b) {
                BOOL hit = [(it.name ?: @"") localizedCaseInsensitiveContainsString:pat];
                return neg ? !hit : hit;
            }]];
        }
    }
    if (self.filterType == 1) {
        src = [src filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(MTFileItem *it, NSDictionary *b) {
            return it.isDirectory;
        }]];
    } else if (self.filterType == 2) {
        src = [src filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(MTFileItem *it, NSDictionary *b) {
            return !it.isDirectory;
        }]];
    }
    BOOL desc = self.sortDesc;
    src = [src sortedArrayUsingComparator:^NSComparisonResult(MTFileItem *a, MTFileItem *b) {
        // 文件夹永远在前，倒序只影响同类内部的次序
        if (a.isDirectory != b.isDirectory) return a.isDirectory ? NSOrderedAscending : NSOrderedDescending;
        NSComparisonResult r = NSOrderedSame;
        if (self.sortMode == 0) {
            r = [a.name localizedStandardCompare:b.name];
        } else if (self.sortMode == 2) {
            NSDate *da = a.modDate, *db = b.modDate;
            r = (da && db) ? [db compare:da] : NSOrderedSame;
        } else if (self.sortMode == 3) {
            r = [a.path.pathExtension localizedStandardCompare:b.path.pathExtension];
            if (r == NSOrderedSame) r = [a.name localizedStandardCompare:b.name];
        } else {
            r = (a.size == b.size) ? [a.name localizedStandardCompare:b.name]
                                   : (a.size > b.size ? NSOrderedDescending : NSOrderedAscending);
        }
        if (desc && r != NSOrderedSame) return (r == NSOrderedAscending) ? NSOrderedDescending : NSOrderedAscending;
        return r;
    }];
    self.parentItem = [MTFileItem new];
    self.parentItem.name = @"..";
    self.parentItem.isDirectory = YES;
    self.parentItem.path = [self.currentDirectory hasPrefix:@"zipv://"]
        ? [MTFilePaneView virtualParentOf:self.currentDirectory]
        : [self.currentDirectory stringByDeletingLastPathComponent];
    self.filteredItems = [NSMutableArray array];
    if (!self.deepSearch) [self.filteredItems addObject:self.parentItem];   // 搜索结果里不放 ".."
    [self.filteredItems addObjectsFromArray:src];
}


#pragma mark - 文件图标（官方 Material 图标库）

+ (UIImage *)bundleIcon:(NSString *)name {
    NSString *path = [[NSBundle mainBundle] pathForResource:name ofType:@"png"];
    if (path) return [UIImage imageWithContentsOfFile:path];
    return [UIImage systemImageNamed:@"doc"];
}

+ (NSString *)iconResourceForItem:(MTFileItem *)item {
    // SF Symbols 实心填充变体（原版 MT 白色实心图标）
    switch (item.type) {
        case MTFileTypeFolder:     return @"folder.fill";
        case MTFileTypeText:       return @"doc.fill";
        case MTFileTypePlist:      return @"doc.text.fill";
        case MTFileTypeImage:      return @"photo.fill";
        case MTFileTypeAudio:      return @"music.note";
        case MTFileTypeVideo:      return @"film.fill";
        case MTFileTypeArchive:    return @"archivebox.fill";
        case MTFileTypeExecutable: return @"terminal.fill";
        default:                   return @"doc.fill";
    }
}

// 图标：黑色/灰色圆角正方形底 + 白色填充 glyph（MT 浅色主题样式）
#pragma mark - 应用图标（.app / UUID 数据容器）

static NSDictionary<NSString *, NSString *> *gMTBundlePathMap;    // bundleID -> .app 路径
static NSDictionary<NSString *, NSString *> *gMTContainerIDMap;   // 容器 UUID -> bundleID
static BOOL gMTAppMapsLoaded = NO;
static BOOL gMTDataContainersScanned = NO;

// LS 映射拿不到时兜底：直接读每个数据容器的元数据（AppGroup 也一起）
static void MTScanDataContainers(void) {
    if (gMTDataContainersScanned) return;
    gMTDataContainersScanned = YES;
    NSMutableDictionary *m = [gMTContainerIDMap mutableCopy] ?: [NSMutableDictionary dictionary];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *root in @[@"/var/mobile/Containers/Data/Application",
                             @"/var/containers/Data/Application",
                             @"/var/mobile/Containers/Shared/AppGroup"]) {
        for (NSString *uuid in [fm contentsOfDirectoryAtPath:root error:NULL]) {
            if (m[uuid]) continue;
            NSString *meta = [[root stringByAppendingPathComponent:uuid]
                              stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"];
            NSData *d = [NSData dataWithContentsOfFile:meta];
            if (!d) continue;
            NSDictionary *p = [NSPropertyListSerialization propertyListWithData:d options:NSPropertyListImmutable format:NULL error:NULL];
            NSString *ident = [p isKindOfClass:[NSDictionary class]] ? p[@"MCMMetadataIdentifier"] : nil;
            if ([ident isKindOfClass:[NSString class]] && ident.length) m[uuid] = ident;
        }
    }
    gMTContainerIDMap = [m copy];
}

// 刷新时清掉映射缓存，新装/卸载的 App 能立刻补上图标
static void MTResetAppMaps(void) {
    gMTAppMapsLoaded = NO;
    gMTDataContainersScanned = NO;   // 下次解析容器时重新扫一遍（新装 App 的 UUID 才会进映射）
    gMTBundlePathMap = nil;
    gMTContainerIDMap = nil;
}

static NSString *MTBundleIDFromAppPath(NSString *appPath) {
    if (!appPath.length) return nil;
    NSData *d = [NSData dataWithContentsOfFile:[appPath stringByAppendingPathComponent:@"Info.plist"]];
    if (!d) return nil;
    NSDictionary *info = [NSPropertyListSerialization propertyListWithData:d options:NSPropertyListImmutable format:NULL error:NULL];
    NSString *bid = [info isKindOfClass:[NSDictionary class]] ? info[@"CFBundleIdentifier"] : nil;
    return [bid isKindOfClass:[NSString class]] && bid.length ? bid : nil;
}

static void MTEnsureAppMaps(void) {
    if (gMTAppMapsLoaded) return;
    gMTAppMapsLoaded = YES;
    NSMutableDictionary *paths = [NSMutableDictionary dictionary];
    NSMutableDictionary *uuids = [NSMutableDictionary dictionary];
    @try {
        // 私有类在 MobileCoreServices / CoreServices 里，先 dlopen 再取类
        static dispatch_once_t onceTok;
        dispatch_once(&onceTok, ^{
            dlopen("/System/Library/Frameworks/MobileCoreServices.framework/MobileCoreServices", RTLD_LAZY);
            dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_LAZY);
        });
        Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
        id ws = [wsCls respondsToSelector:@selector(defaultWorkspace)] ? [(id)wsCls defaultWorkspace] : nil;
        NSArray *apps = [ws respondsToSelector:@selector(allApplications)] ? [ws allApplications] : nil;
        for (id p in apps) {
            if (![p respondsToSelector:@selector(bundleIdentifier)]) continue;
            NSString *bid = [p bundleIdentifier];
            if (![bid isKindOfClass:[NSString class]] || !bid.length) continue;
            NSString *bp = nil;
            if ([p respondsToSelector:@selector(bundleURL)]) {
                NSURL *u = [p bundleURL];
                if ([u isKindOfClass:[NSURL class]]) bp = u.path;
            }
            if (!bp.length && [p respondsToSelector:@selector(bundleContainerURL)]) {
                NSURL *u = [p bundleContainerURL];
                if ([u isKindOfClass:[NSURL class]]) bp = u.path;
            }
            if (bp.length) paths[bid] = bp;
            if ([p respondsToSelector:@selector(dataContainerURL)]) {
                NSURL *u = [p dataContainerURL];
                NSString *uid = [u isKindOfClass:[NSURL class]] ? u.path.lastPathComponent : nil;
                if (uid.length) uuids[uid] = bid;
            }
            if ([p respondsToSelector:@selector(groupContainerURLs)]) {
                NSDictionary *g = [p groupContainerURLs];
                if ([g isKindOfClass:[NSDictionary class]]) {
                    for (NSString *gid in g) {
                        NSURL *u = g[gid];
                        NSString *uid = [u isKindOfClass:[NSURL class]] ? u.path.lastPathComponent : nil;
                        if (uid.length) uuids[uid] = bid;
                    }
                }
            }
        }
    } @catch (__unused NSException *e) {
    }
    // 私有 API 不可用时：扫两个 Bundle 容器目录，按 Info.plist 反推 bundleID
    if (!paths.count) {
        NSFileManager *fm = [NSFileManager defaultManager];
        for (NSString *root in @[@"/var/containers/Bundle/Application",
                                @"/var/mobile/Containers/Bundle/Application"]) {
            for (NSString *uuid in [fm contentsOfDirectoryAtPath:root error:NULL]) {
                NSString *sub = [root stringByAppendingPathComponent:uuid];
                for (NSString *f in [fm contentsOfDirectoryAtPath:sub error:NULL]) {
                    if (![f.pathExtension.lowercaseString isEqualToString:@"app"]) continue;
                    NSString *app = [sub stringByAppendingPathComponent:f];
                    NSData *d = [NSData dataWithContentsOfFile:[app stringByAppendingPathComponent:@"Info.plist"]];
                    NSDictionary *info = d ? [NSPropertyListSerialization propertyListWithData:d options:NSPropertyListImmutable format:NULL error:NULL] : nil;
                    NSString *bid = [info isKindOfClass:[NSDictionary class]] ? info[@"CFBundleIdentifier"] : nil;
                    if (bid.length) {
                        paths[bid] = app;
                        uuids[uuid] = bid;
                    }
                }
            }
        }
    }
    gMTBundlePathMap = [paths copy];
    gMTContainerIDMap = [uuids copy];
}

// 从 .app 里取最大的一张图标
static UIImage *MTIconFromAppBundle(NSString *appPath) {
    if (!appPath.length) return nil;
    static NSCache *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [[NSCache alloc] init]; cache.countLimit = 128; });
    UIImage *hit = [cache objectForKey:appPath];
    if (hit) return hit;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDictionary *info = nil;
    NSData *pd = [NSData dataWithContentsOfFile:[appPath stringByAppendingPathComponent:@"Info.plist"]];
    if (pd) info = [NSPropertyListSerialization propertyListWithData:pd options:NSPropertyListImmutable format:NULL error:NULL];
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    if ([info isKindOfClass:[NSDictionary class]]) {
        NSArray *direct = info[@"CFBundleIconFiles"];
        if ([direct isKindOfClass:[NSArray class]]) [names addObjectsFromArray:direct];
        NSString *file = info[@"CFBundleIconFile"];
        if ([file isKindOfClass:[NSString class]]) [names addObject:file];
        for (NSString *key in @[@"CFBundleIcons", @"CFBundleIcons~ipad"]) {
            NSDictionary *icons = info[key];
            if (![icons isKindOfClass:[NSDictionary class]]) continue;
            NSDictionary *primary = icons[@"CFBundlePrimaryIcon"];
            if (![primary isKindOfClass:[NSDictionary class]]) continue;
            NSArray *files = primary[@"CFBundleIconFiles"];
            if ([files isKindOfClass:[NSArray class]]) [names addObjectsFromArray:files];
        }
    }
    UIImage *img = nil;
    for (NSString *n in [names reverseObjectEnumerator]) {
        if (![n isKindOfClass:[NSString class]] || !n.length) continue;
        for (NSString *suf in @[@"@3x", @"@2x", @""]) {
            NSString *p = [appPath stringByAppendingPathComponent:[n stringByAppendingString:suf]];
            if (![p.pathExtension length]) p = [p stringByAppendingPathExtension:@"png"];
            if (![fm fileExistsAtPath:p]) continue;
            img = [UIImage imageWithContentsOfFile:p];
            if (img) break;
        }
        if (img) break;
    }
    if (!img) {
        // 兜底：目录里名字带 AppIcon 的最大 png
        unsigned long long best = 0;
        for (NSString *f in [fm contentsOfDirectoryAtPath:appPath error:NULL]) {
            if (![f.lowercaseString containsString:@"appicon"] &&
                ![f.lowercaseString containsString:@"icon"]) continue;
            if (![@[@"png", @"jpg", @"jpeg"] containsObject:f.pathExtension.lowercaseString]) continue;
            NSString *p = [appPath stringByAppendingPathComponent:f];
            unsigned long long sz = [[fm attributesOfItemAtPath:p error:NULL][NSFileSize] unsignedLongLongValue];
            if (sz > best) { best = sz; img = [UIImage imageWithContentsOfFile:p]; }
        }
    }
    if (img) [cache setObject:img forKey:appPath];
    return img;
}

// Assets.car 里没有独立 png 的 App：只取 LaunchServices 的 iconData，不碰 UIKit 私有图标接口
static UIImage *MTAppIconForBundleID(NSString *bid) {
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
            break;
        }
    }
    return nil;
}

// 容器目录（UUID 名）→ bundleID：优先 LS 映射，其次读容器元数据 plist
static NSString *MTBundleIDForContainer(NSString *dir) {
    static NSCache *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [[NSCache alloc] init]; cache.countLimit = 512; });
    NSString *hit = [cache objectForKey:dir];
    if (hit) return hit.length ? hit : nil;
    MTEnsureAppMaps();
    NSString *uuid = dir.lastPathComponent;
    NSString *bid = gMTContainerIDMap[uuid];
    if (!bid.length) { MTScanDataContainers(); bid = gMTContainerIDMap[uuid]; }
    if (bid.length) { [cache setObject:bid forKey:dir]; return bid; }
    NSString *meta = [dir stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"];
    NSData *d = [NSData dataWithContentsOfFile:meta];
    if (!d) return nil;
    NSDictionary *m = [NSPropertyListSerialization propertyListWithData:d options:NSPropertyListImmutable format:NULL error:NULL];
    NSString *ident = [m isKindOfClass:[NSDictionary class]] ? m[@"MCMMetadataIdentifier"] : nil;
    if (![ident isKindOfClass:[NSString class]] || !ident.length) return nil;
    if (gMTBundlePathMap[ident]) return ident;
    // group.<bundleID> / 其它共享容器：逐段裁剪匹配已安装 App
    NSString *s = ident;
    if ([s hasPrefix:@"group."]) s = [s substringFromIndex:6];
    NSArray *parts = [s componentsSeparatedByString:@"."];
    for (NSUInteger keep = parts.count; keep >= 2; keep--) {
        NSString *cand = [[parts subarrayWithRange:NSMakeRange(0, keep)] componentsJoinedByString:@"."];
        if (gMTBundlePathMap[cand]) { [cache setObject:cand forKey:dir]; return cand; }
    }
    if ([ident containsString:@"."]) {   // 未安装到本机路径但标识有效：仍可尝试取图标
        [cache setObject:ident forKey:dir];
        return ident;
    }
    [cache setObject:@"" forKey:dir];   // 负缓存，避免每次滚动都读 plist
    return nil;
}

// 文件夹图标右下角贴一枚应用图标（.app 与数据容器共用）
static UIImage *MTBadgeIcon(UIImage *base, UIImage *badge, CGFloat s) {
    if (!base || !badge) return base;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(s, s), NO, [UIScreen mainScreen].scale);
    [base drawInRect:CGRectMake(0, 0, s, s)];
    CGFloat b = s * 0.60;
    CGRect br = CGRectMake(s - b - s * 0.02, s - b - s * 0.02, b, b);
    UIBezierPath *clip = [UIBezierPath bezierPathWithRoundedRect:br cornerRadius:b * 0.24];
    [clip addClip];
    // 等比填满小方块
    CGFloat ratio = badge.size.width / MAX(badge.size.height, 1);
    CGRect draw = br;
    if (ratio > 1) { draw.size.width = b * ratio; draw.origin.x = br.origin.x - (draw.size.width - b) / 2; }
    else if (ratio < 1) { draw.size.height = b / MAX(ratio, 0.01); draw.origin.y = br.origin.y - (draw.size.height - b) / 2; }
    [badge drawInRect:draw];
    [clip addClip];
    UIBezierPath *ring = [UIBezierPath bezierPathWithRoundedRect:br cornerRadius:b * 0.24];
    [[UIColor colorWithWhite:0.08 alpha:0.9] setStroke];
    ring.lineWidth = MAX(1.0 / [UIScreen mainScreen].scale, 1.0);
    [ring stroke];
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out ?: base;
}

+ (UIImage *)ipaAppIcon:(NSString *)ipaPath {
    static NSCache *ipaCache = nil;
    if (!ipaCache) { ipaCache = [[NSCache alloc] init]; ipaCache.countLimit = 64; }
    UIImage *cached = [ipaCache objectForKey:ipaPath];
    if (cached) return cached;
    NSData *d = MTZipReadEntryNamed(ipaPath, @"AppIcon60x60@2x.png");
    if (!d) d = MTZipReadEntryNamed(ipaPath, @"AppIcon60x60@3x.png");
    if (!d) d = MTZipReadEntryNamed(ipaPath, @"AppIcon60x60.png");
    if (!d) d = MTZipReadEntryNamed(ipaPath, @"AppIcon76x76@2x~ipad.png");
    UIImage *img = d ? [UIImage imageWithData:d] : nil;
    if (img) [ipaCache setObject:img forKey:ipaPath];
    return img;
}

+ (UIImage *)lockOverlay:(UIImage *)icon {
    if (!icon) return icon;
    CGSize sz = icon.size;
    UIGraphicsBeginImageContextWithOptions(sz, NO, 0);
    [icon drawAtPoint:CGPointZero];
    CGFloat b = sz.width * 0.42;                 // 右下角小锁
    CGRect br = CGRectMake(sz.width - b - sz.width * 0.02, sz.height - b - sz.height * 0.02, b, b);
    UIBezierPath *bg = [UIBezierPath bezierPathWithRoundedRect:br cornerRadius:b * 0.28];
    [[UIColor colorWithWhite:0 alpha:0.62] setFill];
    [bg fill];
    UIImage *lk = [[UIImage systemImageNamed:@"lock.fill"] imageWithTintColor:[UIColor whiteColor]
                                                              renderingMode:UIImageRenderingModeAlwaysOriginal];
    [lk drawInRect:CGRectInset(br, b * 0.2, b * 0.16)];
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out ?: icon;
}

// 图片文件用自身内容做图标（ImageIO 缩略图，避免整张大图解码）
static UIImage *MTVirtualImageThumb(NSString *vp) {
    static NSCache *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 120; });
    UIImage *hit = [cache objectForKey:vp];
    if (hit) return hit;
    NSRange h = [vp rangeOfString:@"#"];
    if (h.location == NSNotFound) return nil;
    NSString *zip = [vp substringToIndex:h.location];
    if ([zip hasPrefix:@"zipv://"]) zip = [zip substringFromIndex:7];
    NSString *inner = [[vp substringFromIndex:h.location + 1]
                       stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
    if (!inner.length) return nil;
    NSData *d = MTArchiveReadEntryAt(zip, inner);
    if (d.length < 16 || d.length > 20 * 1024 * 1024) return nil;   // 过大的图不为了图标去解
    UIImage *img = [UIImage imageWithData:d];
    if (!img) return nil;
    if (cache) [cache setObject:img forKey:vp];
    return img;
}

static UIImage *MTFileImageThumb(NSString *path, CGFloat s) {
    if (!path.length || s <= 0) return nil;
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
    if (!src) return nil;
    CGFloat px = s * [UIScreen mainScreen].scale;
    CGImageRef img = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)@{
        (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (id)kCGImageSourceThumbnailMaxPixelSize: @(MAX(px * 2, 64))});
    CFRelease(src);
    if (!img) return nil;
    UIImage *out = [UIImage imageWithCGImage:img];
    CGImageRelease(img);
    return out;
}

+ (UIImage *)iconForItem:(MTFileItem *)item {
    if (item.cloudOnly) {
        // 云文件仍用文件类型图标：拿真实文件名造一个临时条目走正常的类型/矢量图标分支
        // （不走缩略图，因为磁盘上只有 .name.icloud 占位，不是真图）
        NSString *dir = item.path.stringByDeletingLastPathComponent;
        NSString *target = [dir stringByAppendingPathComponent:(item.name.length ? item.name : item.path.lastPathComponent)];
        MTFileItem *tmp = [MTFileItem itemWithPath:target];
        if (!tmp) { tmp = [MTFileItem new]; tmp.path = target; tmp.name = item.name; }
        tmp.name = item.name.length ? item.name : tmp.name;
        tmp.cloudOnly = NO;
        tmp.isDirectory = NO;
        tmp.type = [MTFileStore typeForPath:target isDirectory:NO];
        return [MTFilePaneView iconForItem:tmp];
    }
    BOOL isDir = item.isDirectory;
    // 压缩包内的图片条目：直接从包里读数据生成缩略图（带缓存，滚动不重复解压）
    if (item.virtualItem && !isDir) {
        NSString *vp = item.path;
        NSRegularExpression *reImg = [NSRegularExpression regularExpressionWithPattern:@"\\.(png|jpe?g|gif|heic|heif|webp|bmp|tiff?|ico)$"
                                                                options:NSRegularExpressionCaseInsensitive error:NULL];
        if ([reImg numberOfMatchesInString:item.name options:0 range:NSMakeRange(0, item.name.length)]) {
            UIImage *thumb = MTVirtualImageThumb(vp);
            if (thumb) {
                CGFloat s = [MTTheme iconSize];
                UIGraphicsBeginImageContextWithOptions(CGSizeMake(s, s), NO, [UIScreen mainScreen].scale);
                UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, s, s) cornerRadius:s * 0.16];
                [p addClip];
                CGFloat ratio = thumb.size.width / MAX(thumb.size.height, 1);
                CGRect r = CGRectMake(0, 0, s, s);
                if (ratio > 1) { r.size.width = s * ratio; r.origin.x = (s - r.size.width) / 2; }
                else if (ratio < 1) { r.size.height = s / MAX(ratio, 0.01); r.origin.y = (s - r.size.height) / 2; }
                [thumb drawInRect:r];
                UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
                UIGraphicsEndImageContext();
                return out ?: thumb;
            }
        }
    }
    if (!isDir) {
        NSString *ext = item.path.pathExtension.lowercaseString;
        NSSet *imgExts = [NSSet setWithObjects:@"png", @"jpg", @"jpeg", @"gif", @"heic", @"heif",
                          @"webp", @"bmp", @"tif", @"tiff", @"ico", @"dng", @"raw", nil];
        if ([imgExts containsObject:ext]) {
            CGFloat s = [MTTheme iconSize];
            UIImage *thumb = MTFileImageThumb(item.path, s);
            if (thumb) {
                UIGraphicsBeginImageContextWithOptions(CGSizeMake(s, s), NO, [UIScreen mainScreen].scale);
                UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, s, s) cornerRadius:s * 0.16];
                [p addClip];
                CGFloat ratio = thumb.size.width / MAX(thumb.size.height, 1);
                CGRect r = CGRectMake(0, 0, s, s);
                if (ratio > 1) { r.size.width = s * ratio; r.origin.x = (s - r.size.width) / 2; }
                else if (ratio < 1) { r.size.height = s / MAX(ratio, 0.01); r.origin.y = (s - r.size.height) / 2; }
                [thumb drawInRect:r];
                UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
                UIGraphicsEndImageContext();
                return out ?: thumb;
            }
        }
    }
    if (!isDir && MTIsIPAPath(item.path)) {
        UIImage *appIcon = [MTFilePaneView ipaAppIcon:item.path];
        if (appIcon) {
            // 与其它图标同尺寸（40pt 起），圆角裁切
            CGFloat s = [MTTheme iconSize];
            UIGraphicsBeginImageContextWithOptions(CGSizeMake(s, s), NO, [UIScreen mainScreen].scale);
            UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, s, s) cornerRadius:s * 0.16];
            [p addClip];
            CGFloat ratio = appIcon.size.width / MAX(appIcon.size.height, 1);
            CGRect r = CGRectMake(0, 0, s, s);
            if (ratio > 1) { r.size.width = s * ratio; r.origin.x = (s - r.size.width) / 2; }
            [appIcon drawInRect:r];
            UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
            UIGraphicsEndImageContext();
            return out ?: appIcon;
        }
    }
    UIColor *bg = isDir ? [MTTheme folderIconColor] : [MTTheme fileIconColor];
    UIColor *glyphColor = isDir ? [MTTheme folderGlyphColor] : [MTTheme iconGlyphColor];
    // 代码类文件（vectorIconForItem 返回 code）背景改蓝
    if (!isDir && [[MTFilePaneView vectorIconForItem:item] isEqualToString:@"code"]) {
        bg = [UIColor colorWithRed:0.22 green:0.42 blue:0.78 alpha:1.0];   // #386AC7 蓝
    } else if (!isDir && item.type == MTFileTypeArchive) {
        bg = [UIColor colorWithRed:0.474 green:0.333 blue:0.282 alpha:1.0];   // #795548 棕（压缩包）
    } else if (!isDir && item.type == MTFileTypeAudio) {
        bg = [UIColor colorWithRed:0.898 green:0.224 blue:0.208 alpha:1.0];   // #E53935 红（音乐）
    }
    CGFloat s = [MTTheme iconSize];  // 图标块尺寸（设置可调）
    CGFloat r = s * 0.22;            // 圆角
    // 优先用安卓矢量图标（圆角方块底 + 白色填充，风格与原来一致）
    UIImage *glyph = nil;
    NSString *vname = [MTFilePaneView vectorIconForItem:item];
    if (vname) {
        CGFloat g = s * 0.58;
        glyph = [MTFileVectorIcon iconNamed:vname size:g color:glyphColor];
    }
    if (!glyph) {
        NSString *res = [MTFilePaneView iconResourceForItem:item];
        glyph = [UIImage systemImageNamed:res];
        if (!glyph) glyph = [UIImage systemImageNamed:@"doc.fill"];
        glyph = [glyph imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        glyph = [glyph imageWithTintColor:glyphColor];   // 填充色（深底上需 tint 才可见）
    }
    // 图标缓存 + 经典位图上下文（iOS16 上 UIGraphicsImageRenderer 会触发 CoreImage GL 上下文爆栈）
    static NSCache *iconCache = nil;
    if (!iconCache) { iconCache = [[NSCache alloc] init]; iconCache.countLimit = 512; }
    BOOL showLock = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_lock_icon"]
        ? [[NSUserDefaults standardUserDefaults] boolForKey:@"mt_lock_icon"] : YES;
    // 父级 ".." 与压缩包虚拟条目都不挂锁标
    BOOL isParentRow = [item.name isEqualToString:@".."];
    BOOL locked = showLock && !isParentRow && !item.virtualItem && [MTFileStore isReadOnlyPath:item.path];
    // 应用数据容器（UUID 乱码名）与 .app：右下角贴应用图标
    UIImage *badge = nil;
    NSString *badgeKey = @"";
    if (isDir && !isParentRow && !item.virtualItem) {
        NSString *ext = item.path.pathExtension.lowercaseString;
        if ([ext isEqualToString:@"app"]) {
            badge = MTIconFromAppBundle(item.path);
            if (!badge) {
                NSString *bid = MTBundleIDFromAppPath(item.path);
                if (bid.length) badge = MTAppIconForBundleID(bid);   // 只有 Assets.car 的 App
            }
            if (badge) badgeKey = item.path;
        } else {
            NSString *bid = MTBundleIDForContainer(item.path);
            if (bid.length) {
                MTEnsureAppMaps();
                NSString *appPath = gMTBundlePathMap[bid];
                badge = appPath.length ? MTIconFromAppBundle(appPath) : nil;
                if (!badge) badge = MTAppIconForBundleID(bid);   // Assets.car-only App
                if (badge) badgeKey = bid;
            }
        }
    }
    NSString *ck = [NSString stringWithFormat:@"%ld|%@|%.1f|%@|%@|%d|%@",
                    (long)item.type, item.name.pathExtension.lowercaseString, s, bg, glyphColor, locked, badgeKey.length ? badgeKey : @""];
    UIImage *cached = [iconCache objectForKey:ck];
    if (cached) return cached;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(s, s), NO, [UIScreen mainScreen].scale);
    UIBezierPath *box = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, s, s) cornerRadius:r];
    [bg setFill];
    [box fill];
    CGFloat g = s * 0.58;
    CGRect gf = CGRectMake((s - g) / 2.0, (s - g) / 2.0, g, g);
    [glyph drawInRect:gf];
    UIImage *result = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (result && locked) result = [MTFilePaneView lockOverlay:result];
    // 徽标最后画：即使有只读锁标也保证 App 图标可见
    if (result && badge) result = MTBadgeIcon(result, badge, s);
    if (result) [iconCache setObject:result forKey:ck];
    return result ?: glyph;
}

// 安卓矢量图标名（图片/音频/视频/压缩包返回 nil → 用 SF Symbols）
+ (NSString *)vectorIconForItem:(MTFileItem *)item {
    switch (item.type) {
        case MTFileTypeFolder:    return @"folder";
        case MTFileTypeText: {
            NSString *ext = item.name.pathExtension.lowercaseString;
            if ([ext isEqualToString:@"java"]) return @"java";
            if ([@[@"sh", @"bash", @"command", @"zsh"] containsObject:ext]) return @"script";
            if ([@[@"h", @"m", @"mm", @"c", @"cpp", @"cc", @"js", @"json", @"xml", @"css",
                   @"html", @"py", @"swift", @"go", @"rs", @"yml", @"yaml", @"conf", @"cfg",
                   @"ini", @"strings", @"rc", @"entitlements", @"plist"] containsObject:ext]) return @"code";
            if ([@[@"txt", @"log", @"md", @"rtf"] containsObject:ext]) return @"text";
            return @"unknown";
        }
        case MTFileTypePlist:      return @"code";
        case MTFileTypeExecutable: return @"script";
        case MTFileTypeArchive:    return @"archive";   // 新增压缩包图标（棕底白色 glyph）
        case MTFileTypeAudio:      return @"music";     // 新增音乐图标（红底白色 glyph）
        case MTFileTypeOther:      return @"unknown";
        default:                   return nil;   // 图片/视频保留 SF Symbols
    }
}

#pragma mark - UITableView

#pragma mark - 下拉刷新（黑色弧形 + 图标滑入）

- (void)setupMTRefresh {
    if (self.mtRefreshHeader) {
        CGFloat W = self.bounds.size.width;
        self.mtRefreshHeader.frame = CGRectMake(0, 0, W, 130);
        self.mtRefreshArc.frame = CGRectMake(0, 0, W, 130);
        return;
    }
    UIView *h = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.bounds.size.width, 130)];
    h.userInteractionEnabled = NO;
    h.backgroundColor = [UIColor clearColor];
    self.mtRefreshHeader = h;

    CAShapeLayer *arc = [CAShapeLayer layer];
    arc.fillColor = [UIColor colorWithWhite:0.035 alpha:1.0].CGColor;
    arc.frame = h.bounds;
    [h.layer addSublayer:arc];
    self.mtRefreshArc = arc;

    // 固定在 pane 顶部（不是 tableView 滚动坐标系内），不随手指一起被拖下来
    [self addSubview:h];
    [self bringSubviewToFront:h];
    [self updateMTRefresh:0];
}

- (CGFloat)refreshThreshold {
    NSNumber *v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_refresh_threshold"];
    CGFloat t = v ? [v floatValue] : 120.0;
    return MAX(60, MIN(300, t));
}

- (void)updateMTRefresh:(CGFloat)p {
    p = MAX(0, MIN(1, p));
    self.mtRefreshProgress = p;
    CGFloat W = MAX(self.bounds.size.width, 1);
    CGFloat threshold = [self refreshThreshold];
    CGFloat arcH = MAX(130, threshold * 0.5 + 24);
    self.mtRefreshHeader.frame = CGRectMake(0, 0, W, 130);
    self.mtRefreshArc.frame = CGRectMake(0, 0, W, arcH);

    // 阈值前一半：曲线从上面出来逐渐下探（半阈值处最低）；后一半：曲线向上收回
    CGFloat half = 0.5;
    CGFloat depth = (p <= half ? p : (1.0 - p)) * threshold;
    depth = MIN(depth, threshold * 0.5);
    if (depth < 0.5 || p <= 0.001) {
        self.mtRefreshArc.path = nil;
        return;
    }
    // 二次贝塞尔：控制点取 2×depth，曲线中点正好落在 depth，底部圆润（不是尖角/窄平底）
    UIBezierPath *b = [UIBezierPath bezierPath];
    [b moveToPoint:CGPointMake(0, 0)];
    [b addQuadCurveToPoint:CGPointMake(W, 0) controlPoint:CGPointMake(W * 0.5, depth * 2.0)];
    [b closePath];
    self.mtRefreshArc.path = b.CGPath;
}

- (void)playEntryAnimation {
    NSArray *cells = self.tableView.visibleCells;
    [cells enumerateObjectsUsingBlock:^(UITableViewCell *cell, NSUInteger i, BOOL *stop) {
        cell.alpha = 0;
        cell.transform = CGAffineTransformMakeTranslation(0, -10);
        [UIView animateWithDuration:0.26 delay:0.05 * i options:UIViewAnimationOptionCurveEaseOut animations:^{
            cell.alpha = 1;
            cell.transform = CGAffineTransformIdentity;
        } completion:nil];
    }];
}

- (void)beginMTRefresh {
    if (self.mtRefreshing) return;
    MTResetAppMaps();   // 让新装/卸载的 App 图标立刻生效
    self.mtRefreshing = YES;
    MTHapticLongPress();
    // 到阈值：曲线收回，随后重新加载
    [UIView animateWithDuration:0.15 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        [self updateMTRefresh:0];
    } completion:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self reloadData];
        [self.tableView layoutIfNeeded];
        [self.tableView setContentOffset:CGPointMake(0, -self.tableView.contentInset.top) animated:NO];
        [self playEntryAnimation];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.9 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            self.mtRefreshing = NO;
        });
    });
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (_animActive && scrollView.isDragging) {
        // 用户一拖动就结束入场，避免滚动过程中还在淡入
        _animActive = NO;
        _animToken++;
    }
    self.lastScrollTime = CFAbsoluteTimeGetCurrent();
    if (!self.mtRefreshHeader || self.mtRefreshing) return;
    CGFloat pull = -(scrollView.contentOffset.y + scrollView.contentInset.top);
    CGFloat threshold = [self refreshThreshold];
    [self updateMTRefresh:pull / threshold];
    if (pull >= threshold && !self.mtRefreshing) [self beginMTRefresh];   // 达到阈值立即刷新，不必松手
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    if (!self.mtRefreshHeader || self.mtRefreshing) return;
    if (self.mtRefreshProgress >= 1.0) [self beginMTRefresh];   // 兜底：松手时也已到阈值
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:NO];
    if (CFAbsoluteTimeGetCurrent() < self.suppressSelectUntil) return;   // 刚长按弹过菜单，忽略这次点击
    MTFileItem *item = self.filteredItems[indexPath.row];
    if (item == self.parentItem) {
        [self goUp];
        return;
    }
    if (self.multiSelectMode) {
        item.selected = !item.selected;
        [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
        // 取消到最后 0 个 → 自动退出多选
        if (![self selectedItems].count) {
            [self exitMultiSelect];
        }
        return;
    }
    if (item.virtualItem) {
        if (item.isDirectory) {
            [self pushHistory];
            self.currentDirectory = item.path;
            [self reloadData];
        } else {
            [self previewVirtualFile:item];
        }
        return;
    }
    if (item.cloudOnly) {
        [self cloudTogglePath:item.path name:item.name];
        return;
    }
    if (item.isDirectory) {
        [self pushHistory];
        [self.delegate pane:self didOpenDirectory:item.path];
    } else {
        [self.delegate pane:self didOpenItem:item];
    }
}

- (void)cloudTogglePath:(NSString *)path {
    MTFileItem *it = nil;
    for (MTFileItem *f in self.filteredItems) if ([f.path isEqualToString:path] && f.cloudOnly) { it = f; break; }
    [self cloudTogglePath:path name:it.name];
}

// 点击云文件：只在“下载/暂停/继续”之间切换，不自动打开
- (void)cloudTogglePath:(NSString *)path name:(NSString *)name {
    NSInteger st = [[MTCloudTask shared] stateForPath:path];
    if (st == 1 || st == 2) {
        [[MTCloudTask shared] toggleForPath:path name:name completion:nil];
        return;
    }
    __weak typeof(self) ws = self;
    [[MTCloudTask shared] toggleForPath:path name:name completion:^(NSString *err) {
        if (err.length) {
            [MTAlertCenter showWithTitle:@"下载失败" message:@"请手动在“文件”app内下载这个文件，然后再回来打开。"];
        }
        [ws refreshCloudRowForPath:path];
    }];
}

- (void)cloudTaskChanged:(NSString *)path {
    if (![self isViewLoadedOrVisible]) return;
    [self refreshCloudRowForPath:path];
}

- (BOOL)isViewLoadedOrVisible { return self.window != nil; }

- (void)refreshCloudRowForPath:(NSString *)path {
    NSInteger idx = NSNotFound;
    for (NSInteger i = 0; i < self.filteredItems.count; i++) {
        MTFileItem *f = self.filteredItems[i];
        if ([f.path isEqualToString:path]) { idx = i; break; }
    }
    // 下载完成：真实文件已落盘，整表重载（占位行要消失）
    if ([[MTCloudTask shared] stateForPath:path] == 3) {
        [self reloadData];
        return;
    }
    if (idx != NSNotFound) {
        NSIndexPath *ip = [NSIndexPath indexPathForRow:idx inSection:0];
        if ([self.tableView numberOfRowsInSection:0] > idx)
            [self.tableView reloadRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationNone];
    }
}

// iCloud 未下载：先请求下载，成功后再代开；失败按用户要求提示去「文件」App 手动下载
- (void)downloadCloudItemThenOpen:(MTFileItem *)item {
    if (self.cloudPending) return;
    self.cloudPending = item;
    [self.tableView reloadData];
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *err = nil;
        BOOL ok = [MTFileStore downloadCloudItem:item timeout:20 error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            ws.cloudPending = nil;
            if (!ok) {
                [MTAlertCenter showWithTitle:@"下载失败"
                                      message:@"请手动在“文件”app内下载这个文件，然后再回来打开。"];
                [ws.tableView reloadData];
                return;
            }
            NSString *target = [item.path stringByDeletingLastPathComponent];
            target = [target stringByAppendingPathComponent:item.name];
            [ws reloadData];
            MTFileItem *real = [MTFileItem itemWithPath:target];
            if (real) {
                if (real.isDirectory) { [ws pushHistory]; [ws.delegate pane:ws didOpenDirectory:target]; }
                else [ws.delegate pane:ws didOpenItem:real];
            }
        });
    });
}

@end
