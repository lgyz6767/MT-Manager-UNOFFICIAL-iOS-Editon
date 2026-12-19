// AndroidBack v1.1.0 —— 安卓风格波浪返回指示器 + 全局侧滑返回（Dopamine rootless / arm64 / iOS 15.8）
//
// 本版核心变化：
//   - 返回逻辑重写为"多策略"：默认【系统手势驱动】策略（学习实测 90% 有效的 leftPan 插件：
//     复用 UINavigationController 的系统交互转场 _UINavigationInteractiveTransition，
//     调用其 handleNavigationTransition: 驱动 pop，对文件 App / Filza 等内部 nav 也生效），
//     另提供【标准】策略（窗口解析 + pop/dismiss/webView）与【激进】策略（额外触发左导航按钮 action）。
//   - 右缘改用 UIScreenEdgePanGestureRecognizer（即时识别）+ 独立右缘触发条宽度，修复 Safari/LocalSend/Discord 右滑无效。
//   - 外观：指示器波浪曲线外圈描边（自定义颜色/透明度/粗细，0.01 精度）；波浪背景透明度；
//     指示器整体缩放；箭头大小独立可调；松手/返回播放"曲线变平"缩回动画（非直接淡化）；箭头淡入淡出时机提前。
//   - 行为：黑白名单（AltList 应用列表 + 黑/白名单模式）；SpringBoard 内不弹"再返回一次退出"；
//     退出提示支持液态玻璃样式（NSClassFromString 弱调用 LGFramework，未安装则自绘近似玻璃，无依赖）；
//     日志开关 + 复制日志 + Filza 跳转；8 语言本地化（跟随系统，不在 8 语言内用英文）。
//   - 多语言文案：tweak 内 toast 用 ABLoc(key)（与设置面板共用同一套 key 与语言判断）。

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <notify.h>

#define kPrefsSuite         @"com.local.androidback"
#define kPrefsChangedNotif  @"com.local.androidback/prefsChanged"
#define kLogPath            @"/var/mobile/Documents/AndroidBack.log"

#import <objc/message.h>

// 运行时调用私有/动态方法（避免 ARC 静态检查）
static void ABMsgSendVoid(id obj, SEL sel, id arg) {
    ((void (*)(id, SEL, id))objc_msgSend)(obj, sel, arg);
}

// LiquidAss 0.1.1 引擎玻璃视图接口（仅编译期类型；运行时 NSClassFromString 弱获取，无安装依赖）
@interface LGLiveBackdropView : UIView
- (instancetype)initWithFrame:(CGRect)frame groupName:(NSString *)groupName;
- (instancetype)initWithFrame:(CGRect)frame groupName:(NSString *)groupName filterType:(NSString *)filterType;
- (void)applyFilters;
@end

@interface ABSharedToast : NSObject
+ (void)showInWindow:(UIWindow *)window message:(NSString *)message glass:(BOOL)glass;
@end

// ─────────────────────────── 本地化（8 语言，跟随系统，fallback 英文）───────────────────────────

static NSString *ABLangCode(void) {
    static NSString *code = nil;
    if (!code) {
        NSString *pref = [[NSLocale preferredLanguages] firstObject] ?: @"en";
        NSString *lower = pref.lowercaseString;
        if ([lower hasPrefix:@"zh-hans"] || [lower hasPrefix:@"zh-cn"] || [lower hasPrefix:@"zh-sg"]) code = @"zh-Hans";
        else if ([lower hasPrefix:@"zh"] || [lower hasPrefix:@"zh-hant"] || [lower hasPrefix:@"zh-tw"] || [lower hasPrefix:@"zh-hk"]) code = @"zh-Hant";
        else if ([lower hasPrefix:@"ja"]) code = @"ja";
        else if ([lower hasPrefix:@"ko"]) code = @"ko";
        else if ([lower hasPrefix:@"fr"]) code = @"fr";
        else if ([lower hasPrefix:@"de"]) code = @"de";
        else if ([lower hasPrefix:@"es"]) code = @"es";
        else code = @"en";
    }
    return code;
}

static NSString *ABLoc(NSString *key) {
    static NSDictionary *table = nil;
    if (!table) {
        table = @{
            @"TOAST_EXIT": @{
                @"en": @"Swipe again to exit", @"zh-Hans": @"再滑一次退出应用", @"zh-Hant": @"再滑一次退出應用",
                @"ja": @"もう一度スワイプで終了", @"ko": @"한 번 더 밀어서 종료", @"fr": @"Balayez à nouveau pour quitter",
                @"de": @"Nochmal wischen zum Beenden", @"es": @"Desliza de nuevo para salir"
            },
        };
    }
    NSDictionary *lang = table[key];
    if (!lang) return key;
    NSString *v = lang[ABLangCode()];
    return v ?: lang[@"en"];
}

// ─────────────────────────── 日志 ───────────────────────────

static BOOL gLogging = NO;
static NSFileHandle *gLogHandle = nil;

static void ABLog(NSString *fmt, ...) {
    if (!gLogging) return;
    va_list args; va_start(args, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);
    NSLog(@"[AndroidBack] %@", msg);
    @try {
        if (!gLogHandle) {
            [[NSFileManager defaultManager] createDirectoryAtPath:@"/var/mobile/Documents"
                                     withIntermediateDirectories:YES attributes:nil error:NULL];
            if (![[NSFileManager defaultManager] fileExistsAtPath:kLogPath]) {
                [[NSFileManager defaultManager] createFileAtPath:kLogPath contents:nil attributes:nil];
            }
            gLogHandle = [NSFileHandle fileHandleForWritingAtPath:kLogPath];
            [gLogHandle seekToEndOfFile];
        }
        NSString *line = [NSString stringWithFormat:@"%@ [AndroidBack] %@\n",
                          [NSDateFormatter localizedStringFromDate:[NSDate date]
                                                         dateStyle:NSDateFormatterShortStyle
                                                         timeStyle:NSDateFormatterMediumStyle], msg];
        [gLogHandle writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
    } @catch (NSException *e) {}
}

// ─────────────────────────── 配置 ───────────────────────────

static BOOL gEnabled    = YES;
static BOOL gRightEdge  = NO;
static BOOL gHaptic     = YES;
static BOOL gExitOnRoot = YES;
static BOOL gGlassToast = NO;          // 退出提示：液态玻璃样式
static CGFloat gToastOffsetX = 0;       // 退出提示 toast 自定义偏移（pt，可负）
static CGFloat gToastOffsetY = 0;
static NSInteger gStyle = 0;           // 0=黑色 1=白色 2=自定义
static NSInteger gBackStrategy = 1;    // 0=标准 1=系统手势驱动（激进，默认） 2=激进+ 3=leftPan 同款转场驱动
static BOOL gPredictiveBack = NO;      // 预测性返回：滑动时预览返回目标页（Android 风格）
static NSString *gBgHex = @"000000";
static NSString *gArrowHex = @"FFFFFF";
static NSString *gOutlineHex = @"FFFFFF";  // 指示器波浪曲线外圈描边颜色
static CGFloat gOutlineWidth = 0.60;       // 描边粗细 pt（0=关闭，0.01 精度）
static CGFloat gOutlineOpacity = 1.0;      // 描边透明度
static CGFloat gShapeOpacity = 1.0;        // 波浪背景透明度
static CGFloat gIndicatorScale = 1.0;      // 指示器整体大小倍数
static CGFloat gTriggerRange = 15;         // 左触发条宽度
static CGFloat gRightTriggerRange = 18;    // 右触发条宽度
static CGFloat gDragRange = 80;            // 拖动满幅距离
static CGFloat gHeight = 320;              // 指示器高度
static CGFloat gIndicatorSize = 15;        // 箭头大小
static CGFloat gArrowFadeWidth = 8;        // 箭头淡入/淡出宽度阈值（时机）
static const CGFloat kMinWidth  = 20;      // 返回所需最小指示器宽度
static const CGFloat kMaxWidth  = 34;      // 指示器最大宽度
static const CGFloat kIgnoreTop = 120;     // 顶部忽略高度（竖屏）

static BOOL gKeyboardVisible = NO;
static BOOL gBacking = NO;                 // 拖拽进行中
static __weak UINavigationController *gActiveNav = nil;
static UIWindow *gOverlay = nil;           // overlay 窗口

// 黑白名单
static NSInteger gFilterMode = 0;          // 0=黑名单 1=白名单
static NSSet<NSString *> *gAppList = nil;

static BOOL ABIsSpringBoard(void) {
    return [[[NSBundle mainBundle] bundleIdentifier] isEqualToString:@"com.apple.springboard"];
}

static BOOL ABAppAllowed(void) {
    if (gFilterMode == 0 && !gAppList.count) return YES;   // 黑名单且未配置 → 全部放行
    NSString *bid = [[NSBundle mainBundle] bundleIdentifier] ?: @"";
    if (gFilterMode == 1) return gAppList.count && [gAppList containsObject:bid];
    return ![gAppList containsObject:bid];
}

static void ABReloadPrefs(void) {
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:kPrefsSuite];
    [d registerDefaults:@{
        @"enabled": @YES, @"rightEdge": @YES, @"haptic": @YES, @"exitOnRoot": @YES,
        @"glassToast": @NO, @"style": @0, @"backStrategy": @1,
        @"bgColorHex": @"000000", @"arrowColorHex": @"FFFFFF",
        @"outlineColorHex": @"FFFFFF", @"outlineWidth": @"0.60", @"outlineOpacity": @1.0,
        @"shapeOpacity": @1.0, @"indicatorScale": @1.0,
        @"triggerRange": @15, @"rightTriggerRange": @18, @"dragRange": @80,
        @"height": @320, @"indicatorSize": @15, @"arrowFadeWidth": @8,
        @"filterMode": @0, @"selectedApplications": @[], @"logging": @NO,
        @"exitToastX": @0, @"exitToastY": @0, @"predictiveBack": @NO
    }];
    gEnabled = [d boolForKey:@"enabled"];
    gRightEdge = [d boolForKey:@"rightEdge"];
    gHaptic = [d boolForKey:@"haptic"];
    gExitOnRoot = [d boolForKey:@"exitOnRoot"];
    gGlassToast = [d boolForKey:@"glassToast"];
    gStyle = MAX(0, MIN(2, [[d stringForKey:@"style"] integerValue]));
    gBackStrategy = MAX(0, MIN(3, [[d stringForKey:@"backStrategy"] integerValue]));
    gPredictiveBack = [d boolForKey:@"predictiveBack"];
    gBgHex = [d stringForKey:@"bgColorHex"] ?: @"000000";
    gArrowHex = [d stringForKey:@"arrowColorHex"] ?: @"FFFFFF";
    gOutlineHex = [d stringForKey:@"outlineColorHex"] ?: @"FFFFFF";
    gOutlineWidth = MAX(0, MIN(3.0, [[d stringForKey:@"outlineWidth"] floatValue]));
    gOutlineOpacity = MAX(0, MIN(1, [d floatForKey:@"outlineOpacity"]));
    gShapeOpacity = MAX(0.2, MIN(1, [d floatForKey:@"shapeOpacity"]));
    gIndicatorScale = MAX(0.5, MIN(1.5, [d floatForKey:@"indicatorScale"]));
    gTriggerRange = MAX(10, MIN(60, [d floatForKey:@"triggerRange"]));
    gRightTriggerRange = MAX(10, MIN(60, [d floatForKey:@"rightTriggerRange"]));
    gDragRange = MAX(40, MIN(200, [d floatForKey:@"dragRange"]));
    gHeight = MAX(160, MIN(560, [d floatForKey:@"height"]));
    gIndicatorSize = MAX(8, MIN(36, [d floatForKey:@"indicatorSize"]));
    gArrowFadeWidth = MAX(4, MIN(24, [d floatForKey:@"arrowFadeWidth"]));
    gFilterMode = MAX(0, MIN(1, [[d stringForKey:@"filterMode"] integerValue]));
    gToastOffsetX = [d floatForKey:@"exitToastX"];
    gToastOffsetY = [d floatForKey:@"exitToastY"];
    gAppList = [NSSet setWithArray:[d arrayForKey:@"selectedApplications"] ?: @[]];
    gLogging = [d boolForKey:@"logging"];
    if (!gLogging && gLogHandle) { @try { [gLogHandle closeFile]; } @catch (NSException *e) {} gLogHandle = nil; }
    ABLog(@"prefs reloaded (strategy=%ld style=%ld rightEdge=%d filter=%ld apps=%lu)",
          (long)gBackStrategy, (long)gStyle, gRightEdge, (long)gFilterMode, (unsigned long)gAppList.count);
}

static void ABPrefsChanged(CFNotificationCenterRef center, void *observer,
                           CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{ ABReloadPrefs(); });
}

static UIColor *ABColorFromHex(NSString *hex) {
    if (![hex isKindOfClass:[NSString class]]) return nil;
    NSString *s = [[hex stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] uppercaseString];
    if ([s hasPrefix:@"#"]) s = [s substringFromIndex:1];
    if ([s hasPrefix:@"0X"]) s = [s substringFromIndex:2];
    if (s.length != 6) return nil;
    unsigned int r, g, b;
    [[NSScanner scannerWithString:[s substringWithRange:NSMakeRange(0, 2)]] scanHexInt:&r];
    [[NSScanner scannerWithString:[s substringWithRange:NSMakeRange(2, 2)]] scanHexInt:&g];
    [[NSScanner scannerWithString:[s substringWithRange:NSMakeRange(4, 2)]] scanHexInt:&b];
    return [UIColor colorWithRed:r/255.0 green:g/255.0 blue:b/255.0 alpha:1.0];
}

static UIColor *ABBgColor(void) {
    switch (gStyle) {
        case 1: return [UIColor whiteColor];
        case 2: { UIColor *c = ABColorFromHex(gBgHex); return c ?: [UIColor blackColor]; }
        default: return [UIColor blackColor];
    }
}

static UIColor *ABArrowColor(void) {
    switch (gStyle) {
        case 1: return [UIColor blackColor];
        case 2: { UIColor *c = ABColorFromHex(gArrowHex); return c ?: [UIColor whiteColor]; }
        default: return [UIColor whiteColor];
    }
}

static void ABHaptic(NSInteger style) {
    if (!gHaptic) return;
    UIImpactFeedbackGenerator *g = [[UIImpactFeedbackGenerator alloc] initWithStyle:(UIImpactFeedbackStyle)style];
    [g prepare];
    [g impactOccurred];
}

// ─────────────────────────── 指示器视图（波浪 + 描边 + 箭头）───────────────────────────

@interface ABIndicatorView : UIView
@property (nonatomic) BOOL isLeft;
@property (nonatomic) CGFloat startY;
@property (nonatomic) CGFloat indicatorWidth;
@property (nonatomic, strong) CAShapeLayer *shapeLayer;
@property (nonatomic, strong) CAShapeLayer *shapeOutlineLayer;
@property (nonatomic, strong) CAShapeLayer *arrowLayer;
@property (nonatomic, strong) CADisplayLink *retractLink;
@property (nonatomic, copy) void (^retractCb)(void);
@property (nonatomic) NSInteger retractSteps;
@property (nonatomic) NSInteger retractTotal;
@property (nonatomic) CGFloat retractStartWidth;
- (void)updateWithDragX:(CGFloat)dx;
- (void)resetIndicator;
- (void)animateRetractWithDuration:(CGFloat)dur completion:(void (^)(void))cb;
@end

@implementation ABIndicatorView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = YES;

        self.shapeLayer = [CAShapeLayer layer];
        [self.layer addSublayer:self.shapeLayer];

        self.shapeOutlineLayer = [CAShapeLayer layer];
        self.shapeOutlineLayer.fillColor = [UIColor clearColor].CGColor;
        self.shapeOutlineLayer.lineJoin = kCALineJoinRound;
        self.shapeOutlineLayer.zPosition = 1;   // 始终在波浪填充层之上，描边清晰可见
        [self.layer addSublayer:self.shapeOutlineLayer];

        self.arrowLayer = [CAShapeLayer layer];
        self.arrowLayer.fillColor = [UIColor clearColor].CGColor;
        self.arrowLayer.lineWidth = 2.6;
        self.arrowLayer.lineCap = kCALineCapRound;
        self.arrowLayer.lineJoin = kCALineJoinRound;
        [self.layer addSublayer:self.arrowLayer];

        // 双保险手势：边缘即时识别（左/右缘）+ 全屏 pan 兜底
        UIScreenEdgePanGestureRecognizer *edgeL = [[UIScreenEdgePanGestureRecognizer alloc]
                                                   initWithTarget:self action:@selector(ab_edgePan:)];
        edgeL.edges = UIRectEdgeLeft;
        edgeL.minimumNumberOfTouches = 1;
        edgeL.maximumNumberOfTouches = 1;
        [self addGestureRecognizer:edgeL];

        UIScreenEdgePanGestureRecognizer *edgeR = [[UIScreenEdgePanGestureRecognizer alloc]
                                                   initWithTarget:self action:@selector(ab_edgePan:)];
        edgeR.edges = UIRectEdgeRight;
        edgeR.minimumNumberOfTouches = 1;
        edgeR.maximumNumberOfTouches = 1;
        [self addGestureRecognizer:edgeR];

        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(ab_pan:)];
        pan.minimumNumberOfTouches = 1;
        pan.maximumNumberOfTouches = 1;
        [self addGestureRecognizer:pan];
    }
    return self;
}

// 波浪路径（Flashback 几何）：edgeCurvature=100 / centerCurvature=40，随 gIndicatorScale 整体缩放
- (UIBezierPath *)curvePath {
    UIBezierPath *path = [UIBezierPath bezierPath];
    CGFloat scale = gIndicatorScale;
    CGFloat h = gHeight * scale;
    CGFloat w = MIN(self.indicatorWidth, kMaxWidth * scale);
    CGFloat y = self.startY;
    CGFloat ec = 100 * scale, cc = 40 * scale;

    CGPoint start, center, end, c1, c2, c3, c4;
    if (self.isLeft) {
        start  = CGPointMake(0, y - h/2);
        center = CGPointMake(w, y);
        end    = CGPointMake(0, y + h/2);
        c1 = CGPointMake(0, start.y + ec);
        c2 = CGPointMake(w, center.y - cc);
        c3 = CGPointMake(w, center.y + cc);
        c4 = CGPointMake(0, end.y - ec);
    } else {
        CGFloat bw = self.bounds.size.width;
        start  = CGPointMake(bw, y - h/2);
        center = CGPointMake(bw - w, y);
        end    = CGPointMake(bw, y + h/2);
        c1 = CGPointMake(bw, start.y + ec);
        c2 = CGPointMake(bw - w, center.y - cc);
        c3 = CGPointMake(bw - w, center.y + cc);
        c4 = CGPointMake(bw, end.y - ec);
    }
    [path moveToPoint:start];
    [path addCurveToPoint:center controlPoint1:c1 controlPoint2:c2];
    [path addCurveToPoint:end controlPoint1:c3 controlPoint2:c4];
    [path moveToPoint:end];
    return path;
}

- (void)drawCurve {
    // 宽度归零时曲线会退化成一整条贴边的竖线（描边后就是那条白色残线），直接清掉
    if (self.indicatorWidth <= 0.01) {
        self.shapeLayer.path = NULL;
        self.shapeOutlineLayer.path = NULL;
        self.arrowLayer.opacity = 0;
        self.arrowLayer.path = NULL;
        return;
    }
    UIBezierPath *path = [self curvePath];
    self.shapeLayer.fillColor = ABBgColor().CGColor;
    self.shapeLayer.opacity = gShapeOpacity;
    self.shapeLayer.path = path.CGPath;

    // 波浪曲线外圈描边（自定义颜色/透明度/粗细）
    if (gOutlineWidth > 0.001) {
        UIColor *oc = ABColorFromHex(gOutlineHex);
        self.shapeOutlineLayer.strokeColor = (oc ?: [UIColor whiteColor]).CGColor;
        self.shapeOutlineLayer.lineWidth = gOutlineWidth * 2.0;
        self.shapeOutlineLayer.opacity = gOutlineOpacity;
        self.shapeOutlineLayer.path = path.CGPath;
    } else {
        self.shapeOutlineLayer.path = NULL;
    }
}

// 箭头：颜色可调；淡入淡出时机由 gArrowFadeWidth 控制（宽度超过阈值全显，低于则线性淡化）
- (void)drawArrow {
    CGFloat w = self.indicatorWidth;
    CGFloat opacity = 0;
    if (w > 0) opacity = MIN(1.0, w / MAX(1.0, gArrowFadeWidth));
    self.arrowLayer.opacity = opacity;
    if (opacity <= 0) { self.arrowLayer.path = NULL; return; }

    CGFloat cx = self.isLeft ? w/2.0 : self.bounds.size.width - w/2.0;
    CGFloat cy = self.startY;
    CGFloat s = gIndicatorSize / 2.0;

    UIBezierPath *p = [UIBezierPath bezierPath];
    if (self.isLeft) {
        [p moveToPoint:CGPointMake(cx - s*0.5, cy - s)];
        [p addLineToPoint:CGPointMake(cx + s*0.55, cy)];
        [p addLineToPoint:CGPointMake(cx - s*0.5, cy + s)];
    } else {
        [p moveToPoint:CGPointMake(cx + s*0.5, cy - s)];
        [p addLineToPoint:CGPointMake(cx - s*0.55, cy)];
        [p addLineToPoint:CGPointMake(cx + s*0.5, cy + s)];
    }
    self.arrowLayer.strokeColor = ABArrowColor().CGColor;
    self.arrowLayer.frame = self.bounds;
    self.arrowLayer.path = p.CGPath;
}

- (void)updateWithDragX:(CGFloat)dx {
    CGFloat scale = gIndicatorScale;
    self.indicatorWidth = MIN(kMaxWidth * scale, kMaxWidth * scale * fabs(dx) / gDragRange);
    [self drawCurve];
    [self drawArrow];
}

- (void)resetIndicator {
    [self stopRetract];
    self.indicatorWidth = 0;
    self.shapeLayer.path = NULL;
    self.shapeOutlineLayer.path = NULL;
    self.arrowLayer.opacity = 0;
    self.arrowLayer.path = NULL;
    self.alpha = 1;
}

- (void)stopRetract {
    if (self.retractLink) {
        [self.retractLink invalidate];
        self.retractLink = nil;
        self.retractCb = nil;
    }
}

// 缩回动画：曲线逐帧变平（非直接淡化），结束时回调；带超时兜底（CADisplayLink 异常时强制完成）
- (void)animateRetractWithDuration:(CGFloat)dur completion:(void (^)(void))cb {
    [self stopRetract];
    self.retractStartWidth = self.indicatorWidth;
    if (self.retractStartWidth <= 0.01) { if (cb) cb(); return; }
    self.retractSteps = 0;
    self.retractTotal = (NSInteger)(dur * 60.0);
    if (self.retractTotal < 1) self.retractTotal = 1;
    self.retractCb = cb;
    self.retractLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(ab_retractTick)];
    [self.retractLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    __weak ABIndicatorView *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((dur + 0.6) * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        ABIndicatorView *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (strongSelf.retractLink) {           // 动画仍卡着 → 强制收尾
            [strongSelf stopRetract];
            strongSelf.indicatorWidth = 0;
            [strongSelf drawCurve];
            [strongSelf drawArrow];
            if (strongSelf.retractCb) { void (^c)(void) = strongSelf.retractCb; strongSelf.retractCb = nil; c(); }
        }
    });
}

- (void)ab_retractTick {
    self.retractSteps++;
    CGFloat w = self.retractStartWidth * (1.0 - (CGFloat)self.retractSteps / (CGFloat)self.retractTotal);
    if (w <= 0) w = 0;
    self.indicatorWidth = w;
    [self drawCurve];
    [self drawArrow];
    if (w <= 0) {
        [self stopRetract];
        if (self.retractCb) { void (^cb)(void) = self.retractCb; self.retractCb = nil; cb(); }
    }
}

@end

// ─────────────────────────── 返回目标解析与执行（多策略）───────────────────────────

static UIViewController *ABTopViewController(UIViewController *root) {
    UIViewController *top = root;
    while (top.presentedViewController) top = top.presentedViewController;
    if ([top isKindOfClass:[UITabBarController class]]) {
        top = ((UITabBarController *)top).selectedViewController ?: top;
    }
    if ([top isKindOfClass:[UINavigationController class]]) {
        top = ((UINavigationController *)top).topViewController ?: top;
    }
    return top;
}

static UIWindow *ABResolveWindow(void) {
    UIApplication *app = [UIApplication sharedApplication];
    NSArray<UIWindow *> *wins = app.windows;
    UIWindow *fallback = nil;
    for (UIWindow *w in wins) {
        if (w.isKeyWindow) return w;
        if (!fallback && w.rootViewController && w.windowLevel == UIWindowLevelNormal) fallback = w;
    }
    if (fallback) return fallback;
    for (UIWindow *w in wins) { if (w.rootViewController) return w; }
    return nil;
}

static BOOL ABTryBackOnNav(UINavigationController *nav) {
    if (!nav) return NO;
    if (nav.viewControllers.count > 1) {
        [nav popViewControllerAnimated:YES];
        ABLog(@"pop via nav (%@ count=%lu)", nav, (unsigned long)nav.viewControllers.count);
        return YES;
    }
    return NO;
}

// 策略 2 核心：从系统边缘手势的 target 里取 _UINavigationInteractiveTransition，驱动系统 pop 转场
static void ABDriveSystemTransition(UINavigationController *nav, UIPanGestureRecognizer *pan) {
    if (!nav || !pan) return;
    @try {
        id transition = nil;
        NSArray *targets = [nav.interactivePopGestureRecognizer valueForKey:@"targets"];
        if ([targets isKindOfClass:[NSArray class]] && targets.count) {
            id t = [targets[0] valueForKey:@"_target"];
            if (t) transition = t;
        }
        if (!transition) transition = [nav valueForKey:@"_interactiveTransition"];
        if (transition && [transition respondsToSelector:@selector(handleNavigationTransition:)]) {
            ABMsgSendVoid(transition, @selector(handleNavigationTransition:), pan);
            ABLog(@"drive system transition (state=%ld)", (long)pan.state);
            return;
        }
    } @catch (NSException *e) {
        ABLog(@"drive system transition exception: %@", e);
    }
    // 降级
    if (nav.viewControllers.count > 1) [nav popViewControllerAnimated:YES];
    else if (nav.presentedViewController) [nav dismissViewControllerAnimated:YES completion:nil];
}

static BOOL ABTryBackOnTop(UIViewController *top) {
    if (!top) return NO;
    UINavigationController *nav = top.navigationController;
    if (nav && nav.viewControllers.count > 1) {
        [nav popViewControllerAnimated:YES];
        ABLog(@"pop via top.navigationController");
        return YES;
    }
    if ([top isKindOfClass:[UINavigationController class]] && ((UINavigationController *)top).viewControllers.count > 1) {
        [(UINavigationController *)top popViewControllerAnimated:YES];
        ABLog(@"pop via nav top");
        return YES;
    }
    // 文件 App 的文档选择/浏览控制器（UIDocumentPickerViewController）
    if ([top isKindOfClass:NSClassFromString(@"UIDocumentPickerViewController")] ||
        [top isKindOfClass:NSClassFromString(@"UIDocumentBrowserViewController")]) {
        @try {
            [top dismissViewControllerAnimated:YES completion:nil];
            ABLog(@"dismiss document picker/browser");
            return YES;
        } @catch (NSException *e) {}
    }
    if (top.presentingViewController && ![top isKindOfClass:[UIAlertController class]]) {
        [top dismissViewControllerAnimated:YES completion:nil];
        ABLog(@"dismiss presented (%@)", top);
        return YES;
    }
    if ([top respondsToSelector:@selector(webView)]) {
        @try {
            id wv = [top valueForKey:@"webView"];
            if (wv && [wv respondsToSelector:@selector(canGoBack)] && [wv canGoBack]) { [wv goBack]; ABLog(@"webView goBack"); return YES; }
        } @catch (NSException *e) {}
    }
    // WKWebView 类兜底（Safari 等 WebKit 容器顶层）
    if ([top.view isKindOfClass:NSClassFromString(@"WKWebView")]) {
        @try {
            id wv = top.view;
            if ([wv respondsToSelector:@selector(canGoBack)] && [wv canGoBack]) { [wv goBack]; ABLog(@"WKWebView goBack"); return YES; }
        } @catch (NSException *e) {}
    }
    return NO;
}

static void ABDoBack(void) {
    UIApplication *app = [UIApplication sharedApplication];

    // 1) 键盘可见：先收键盘
    if (gKeyboardVisible) {
        [app sendAction:@selector(endEditing:) to:nil from:nil forEvent:nil];
        ABLog(@"keyboard visible, dismiss keyboard only");
        return;
    }

    // 1.5) MT 管理器联动：手势与波浪仍由插件负责，返回动作交给 App
    //      （文件目录返回上级 / 侧栏、面板、设置、编辑器等最上层视图，编辑器未保存由 App 询问）
    if ([[[NSBundle mainBundle] bundleIdentifier] isEqualToString:@"com.lgyz.mtfile"]) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFSTR("com.lgyz.mt.mtback"), NULL, NULL, true);
        ABLog(@"hand back to MT app");
        return;
    }

    // 2) SpringBoard 不执行退出提示
    if (ABIsSpringBoard()) {
        ABLog(@"springboard: ignore root-exit");
        return;
    }

    // 3) 活跃导航栈（hook 维护）
    if (gActiveNav && gActiveNav.viewControllers.count > 1) {
        if (ABTryBackOnNav(gActiveNav)) return;
    }

    // 4) 窗口解析兜底：遍历所有 window（文件 App 等存在多 window / key 非主窗口的情况）
    UIWindow *keyW = app.keyWindow ?: ABResolveWindow();
    BOOL tried = NO;
    for (UIWindow *w in app.windows) {
        if (!w || !w.rootViewController) continue;
        if (![w isKindOfClass:[UIWindow class]]) continue;
        if (w == gOverlay) continue;                 // 跳过自己的 overlay
        if (w.windowLevel > UIWindowLevelStatusBar) continue;
        tried = YES;
        UIViewController *top = ABTopViewController(w.rootViewController);
        if (ABTryBackOnTop(top)) return;
        // 容器嵌套兜底（navigationController 在更深层级）
        if (top.navigationController && top.navigationController.viewControllers.count > 1) {
            [top.navigationController popViewControllerAnimated:YES];
            ABLog(@"pop via nested nav");
            return;
        }
    }
    if (!tried) ABLog(@"no usable window (windows=%lu)", (unsigned long)app.windows.count);

    UIViewController *fallbackTop = keyW && keyW.rootViewController ? ABTopViewController(keyW.rootViewController) : nil;

    // 5) 返回按钮 action（文件 App/Filza 等自定义返回按钮兜底；策略>=1 均触发）
    if (gBackStrategy >= 1) {
        UIViewController *aggTop = fallbackTop;
        if (aggTop) {
            UIBarButtonItem *cand = nil;
            if (aggTop.navigationItem.leftBarButtonItem) {
                cand = aggTop.navigationItem.leftBarButtonItem;
            } else if (aggTop.navigationItem.backBarButtonItem) {
                cand = aggTop.navigationItem.backBarButtonItem;
            } else {
                for (UIBarButtonItem *b in aggTop.navigationItem.leftBarButtonItems) {
                    if (b.target && b.action) { cand = b; break; }
                }
            }
            if (cand && cand.target && cand.action) {
                @try {
                    ABMsgSendVoid(cand.target, cand.action, cand);
                    ABLog(@"trigger back button action (%@)", cand);
                    return;
                } @catch (NSException *e) {}
            }
        }
    }

    ABLog(@"reached root (top=%@)", fallbackTop);

    // 6) 根页面：双击边缘退出（SpringBoard 已在 2 拦截）
    if (!gExitOnRoot) return;
    static const void *kExitTimeKey = &kExitTimeKey;
    id owner = fallbackTop ?: keyW;
    NSDate *last = objc_getAssociatedObject(owner, kExitTimeKey);
    if (last && [[NSDate date] timeIntervalSinceDate:last] < 2.0) {
        objc_setAssociatedObject(owner, kExitTimeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ABHaptic(UIImpactFeedbackStyleHeavy);
        @try {
            [[UIControl new] sendAction:@selector(suspend) to:[UIApplication sharedApplication] forEvent:nil];
        } @catch (NSException *e) {}
    } else {
        objc_setAssociatedObject(owner, kExitTimeKey, [NSDate date], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [ABSharedToast showInWindow:keyW message:ABLoc(@"TOAST_EXIT") glass:gGlassToast];
        ABHaptic(UIImpactFeedbackStyleLight);
    }
}

// ─────────────────────────── 退出提示 Toast（灰色 / 液态玻璃）───────────────────────────

@implementation ABSharedToast

+ (void)showInWindow:(UIWindow *)window message:(NSString *)message glass:(BOOL)glass {
    UIView *host = window;
    UIView *toast;
    UILabel *label;

    if (glass) {
        // 液态玻璃 toast：优先弱调用 LiquidAss 0.1.1 引擎的 LGLiveBackdropView
        // （与 LiquidAssCustom 同款：NSClassFromString + initWithFrame:groupName:filterType:，
        //  全程 @try；引擎未安装则自绘近似玻璃，无任何外部依赖）
        toast = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 240, 44)];
        toast.backgroundColor = [UIColor clearColor];
        toast.layer.cornerRadius = 22;
        if (@available(iOS 13.0, *)) toast.layer.cornerCurve = kCACornerCurveContinuous;
        toast.layer.masksToBounds = YES;

        BOOL glassInjected = NO;
        Class glassCls = NSClassFromString(@"LGLiveBackdropView");
        if (glassCls) {
            @try {
                LGLiveBackdropView *glass = [(LGLiveBackdropView *)[glassCls alloc]
                                              initWithFrame:toast.bounds groupName:nil
                                                 filterType:@"dylv.liquidglass.banner"];
                if (glass) {
                    glass.userInteractionEnabled = NO;
                    glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                    [toast insertSubview:glass atIndex:0];
                    // 玻璃形状跟随圆角（引擎私有 setter，缺省忽略）
                    SEL shapeRect = NSSelectorFromString(@"setLgShapeRect:");
                    if ([glass respondsToSelector:shapeRect])
                        ((void (*)(id, SEL, CGRect))objc_msgSend)(glass, shapeRect, toast.bounds);
                    SEL shapeRadius = NSSelectorFromString(@"setLgShapeCornerRadius:");
                    if ([glass respondsToSelector:shapeRadius])
                        ((void (*)(id, SEL, CGFloat))objc_msgSend)(glass, shapeRadius, 22);
                    if ([glass respondsToSelector:@selector(applyFilters)]) [glass applyFilters];
                    glassInjected = YES;
                }
            } @catch (NSException *e) {
                ABLog(@"glass toast engine exception: %@", e);
            }
        }
        if (!glassInjected) {
            // 自绘近似玻璃：系统模糊 + 半透明白 + 顶部高光
            UIVisualEffectView *ve = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
            ve.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            ve.frame = toast.bounds;
            [toast insertSubview:ve atIndex:0];
            UIView *tint = [[UIView alloc] initWithFrame:toast.bounds];
            tint.backgroundColor = [UIColor colorWithWhite:1 alpha:0.14];
            tint.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [toast insertSubview:tint aboveSubview:ve];
        }

        // 顶部高光描边（玻璃质感，玻璃之上）
        CAGradientLayer *rim = [CAGradientLayer layer];
        rim.frame = toast.bounds;
        rim.cornerRadius = 22;
        rim.colors = @[(id)[UIColor colorWithWhite:1 alpha:0.55].CGColor,
                       (id)[UIColor colorWithWhite:1 alpha:0.08].CGColor];
        rim.locations = @[@0, @1];
        rim.startPoint = CGPointMake(0.5, 0); rim.endPoint = CGPointMake(0.5, 1);
        CAShapeLayer *m = [CAShapeLayer layer];
        m.path = [UIBezierPath bezierPathWithRoundedRect:toast.bounds cornerRadius:22].CGPath;
        m.fillColor = [UIColor blackColor].CGColor;
        rim.mask = m;
        [toast.layer addSublayer:rim];
    } else {
        toast = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 240, 44)];
        toast.backgroundColor = [UIColor colorWithWhite:0.12 alpha:0.92];
        toast.layer.cornerRadius = 22;
    }

    label = [UILabel new];
    label.text = message;
    label.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    label.textColor = glass ? [UIColor labelColor] : [UIColor whiteColor];
    label.textAlignment = NSTextAlignmentCenter;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [toast addSubview:label];

    toast.translatesAutoresizingMaskIntoConstraints = NO;
    [host addSubview:toast];
    [NSLayoutConstraint activateConstraints:@[
        [toast.centerXAnchor constraintEqualToAnchor:host.centerXAnchor constant:gToastOffsetX],
        [toast.topAnchor constraintEqualToAnchor:host.safeAreaLayoutGuide.topAnchor constant:12 + gToastOffsetY],
        [toast.widthAnchor constraintEqualToConstant:240],
        [toast.heightAnchor constraintEqualToConstant:44],
        [label.centerXAnchor constraintEqualToAnchor:toast.centerXAnchor],
        [label.centerYAnchor constraintEqualToAnchor:toast.centerYAnchor]
    ]];

    toast.transform = CGAffineTransformMakeTranslation(0, -80);
    toast.alpha = 0;
    [UIView animateWithDuration:0.35 delay:0.0 usingSpringWithDamping:0.7 initialSpringVelocity:0.5
                        options:UIViewAnimationOptionCurveEaseOut
                     animations:^{ toast.transform = CGAffineTransformIdentity; toast.alpha = 1; }
                     completion:nil];
    [UIView animateWithDuration:0.3 delay:2.0 options:UIViewAnimationOptionCurveEaseIn
                     animations:^{ toast.alpha = 0; toast.transform = CGAffineTransformMakeTranslation(0, -40); }
                     completion:^(BOOL finished) { [toast removeFromSuperview]; }];
}

@end

// ─────────────────────────── Overlay 窗口与指示器根 VC ───────────────────────────

@interface ABOverlayWindow : UIWindow
@end

@interface ABBackViewController : UIViewController
@property (nonatomic, strong) ABIndicatorView *indicatorView;
@end

@implementation ABOverlayWindow

- (BOOL)canBecomeKey { return NO; }
- (BOOL)isKeyWindow  { return NO; }

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (!gEnabled || !ABAppAllowed()) return nil;
    if (gBacking) return [super hitTest:point withEvent:event];
    BOOL portrait = [UIScreen mainScreen].bounds.size.height > [UIScreen mainScreen].bounds.size.width;
    CGFloat ignoreTop = portrait ? kIgnoreTop : 0;
    if (point.y < ignoreTop) return nil;
    BOOL inLeft  = point.x <= gTriggerRange;
    BOOL inRight = gRightEdge && point.x >= self.bounds.size.width - gRightTriggerRange;
    if (inLeft || inRight) return [super hitTest:point withEvent:event];
    return nil;
}

@end

@implementation ABBackViewController

- (void)loadView {
    ABIndicatorView *v = [[ABIndicatorView alloc] initWithFrame:[UIScreen mainScreen].bounds];
    v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.view = v;
    self.indicatorView = v;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskAll;
}

@end

// ─────────────────────────── 指示器手势处理（edge pan 即时识别 + pan 兜底）───────────────────────────

@implementation ABIndicatorView (Pan)

// ── 策略 3（leftPan 同款）状态：正在驱动的系统交互转场 ──
static id gLPTransition = nil;
static UINavigationController *gLPNav = nil;

// 预测性返回预览层（加到 key window，随手指平移）
static UIView *gPrevPreview = nil;

static UINavigationController *ABFindBackNav(void) {
    if (gActiveNav && gActiveNav.viewControllers.count > 1) return gActiveNav;
    UIApplication *app = [UIApplication sharedApplication];
    for (UIWindow *w in app.windows) {
        if (w == gOverlay || !w.rootViewController || w.windowLevel > UIWindowLevelStatusBar) continue;
        UIViewController *vc = w.rootViewController;
        while (vc) {
            UINavigationController *nav = nil;
            if ([vc isKindOfClass:[UINavigationController class]]) nav = (UINavigationController *)vc;
            else nav = vc.navigationController;
            if (nav && nav.viewControllers.count > 1) return nav;
            vc = vc.presentedViewController;
        }
    }
    return nil;
}

static id ABTransitionForNav(UINavigationController *nav) {
    if (!nav) return nil;
    @try {
        id t = nil;
        NSArray *targets = [nav.interactivePopGestureRecognizer valueForKey:@"targets"];
        if ([targets isKindOfClass:[NSArray class]] && targets.count) {
            id target = [targets[0] valueForKey:@"_target"];
            if (target && [target respondsToSelector:@selector(handleNavigationTransition:)]) t = target;
        }
        if (!t) {
            id alt = [nav valueForKey:@"_interactiveTransition"];
            if (alt && [alt respondsToSelector:@selector(handleNavigationTransition:)]) t = alt;
        }
        return t;
    } @catch (NSException *e) { return nil; }
}

// leftPan 同款：全程把我们的手势喂给系统交互转场（began 启动 / changed 跟随 / ended 完成或取消）
static void ABLPBegin(UIPanGestureRecognizer *pan) {
    gLPNav = ABFindBackNav();
    gLPTransition = gLPNav ? ABTransitionForNav(gLPNav) : nil;
    if (gLPTransition) {
        @try { ABMsgSendVoid(gLPTransition, @selector(handleNavigationTransition:), pan); }
        @catch (NSException *e) { ABLog(@"LP begin exc %@", e); }
    }
}
static void ABLPUpdate(UIPanGestureRecognizer *pan) {
    if (!gLPTransition) return;
    @try { ABMsgSendVoid(gLPTransition, @selector(handleNavigationTransition:), pan); }
    @catch (NSException *e) {}
}
static void ABLPEnd(UIPanGestureRecognizer *pan, BOOL back) {
    if (!gLPTransition) return;
    @try {
        if (back) {
            ABMsgSendVoid(gLPTransition, @selector(handleNavigationTransition:), pan);
            SEL fin = NSSelectorFromString(@"finishInteractiveTransition");
            if ([gLPTransition respondsToSelector:fin])
                ((void (*)(id, SEL))objc_msgSend)(gLPTransition, fin);
        } else {
            SEL can = NSSelectorFromString(@"cancelInteractiveTransition");
            if ([gLPTransition respondsToSelector:can])
                ((void (*)(id, SEL))objc_msgSend)(gLPTransition, can);
        }
    } @catch (NSException *e) { ABLog(@"LP end exc %@", e); }
    gLPTransition = nil; gLPNav = nil;
}

// 预测性返回预览
static void ABShowPredictivePreview(UIViewController *prev) {
    if (!gPredictiveBack || !prev) return;
    UIWindow *keyW = [UIApplication sharedApplication].keyWindow;
    if (!keyW) return;
    ABRemovePredictivePreview();
    UIView *snap = [prev.view snapshotViewAfterScreenUpdates:NO];
    if (!snap) return;
    gPrevPreview = [[UIView alloc] initWithFrame:keyW.bounds];
    gPrevPreview.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    snap.frame = keyW.bounds;
    snap.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [gPrevPreview addSubview:snap];
    gPrevPreview.frame = CGRectOffset(keyW.bounds, -keyW.bounds.size.width * 0.28, 0);
    gPrevPreview.alpha = 0;
    [keyW addSubview:gPrevPreview];
    [UIView animateWithDuration:0.12 animations:^{ gPrevPreview.alpha = 1; }];
}
static void ABUpdatePredictivePreview(CGFloat dx) {
    if (!gPrevPreview) return;
    CGRect f = gPrevPreview.frame;
    f.origin.x = -f.size.width * 0.28 + dx * 0.75;
    gPrevPreview.frame = f;
}
static void ABRemovePredictivePreview(void) {
    if (!gPrevPreview) return;
    UIView *v = gPrevPreview; gPrevPreview = nil;
    [UIView animateWithDuration:0.15 animations:^{ v.alpha = 0; }
                     completion:^(BOOL f) { [v removeFromSuperview]; }];
}

- (void)ab_gestureBeganAt:(CGPoint)loc pan:(UIPanGestureRecognizer *)pan {
    if (!gEnabled || !ABAppAllowed()) return;
    gBacking = YES;
    self.startY = loc.y;
    self.isLeft = loc.x < self.bounds.size.width / 2;
    [self resetIndicator];
    self.alpha = 1;
    ABHaptic(UIImpactFeedbackStyleLight);
    ABLog(@"gesture began side=%@ y=%.0f strategy=%ld", self.isLeft ? @"L" : @"R", loc.y, (long)gBackStrategy);
    if (gBackStrategy == 3 && pan) ABLPBegin(pan);
    if (gPredictiveBack) {
        UINavigationController *nav = ABFindBackNav();
        UIViewController *prev = nil;
        if (nav && nav.viewControllers.count > 1) prev = nav.viewControllers[nav.viewControllers.count - 2];
        if (!prev && gActiveNav && gActiveNav.viewControllers.count > 1) prev = gActiveNav.viewControllers[gActiveNav.viewControllers.count - 2];
        ABShowPredictivePreview(prev);
    }
}

- (void)ab_gestureChangedWithDX:(CGFloat)dx pan:(UIPanGestureRecognizer *)pan {
    if (!gBacking) return;
    CGFloat effective = self.isLeft ? dx : -dx;
    if (effective < 0) effective = 0;
    [self updateWithDragX:effective];
    if (gBackStrategy == 3 && pan) ABLPUpdate(pan);
    ABUpdatePredictivePreview(dx);
}

- (void)ab_gestureEndedBack:(BOOL)back pan:(UIPanGestureRecognizer *)pan {
    gBacking = NO;
    if (back) {
        ABHaptic(UIImpactFeedbackStyleMedium);
        ABLog(@"gesture ended → back");
        if (gBackStrategy == 3 && pan) {
            ABLPEnd(pan, YES);
        } else {
            // 立即执行返回（不依赖动画 completion），缩回动画并行播放，返回永不丢
            ABDoBack();
        }
        [self animateRetractWithDuration:0.15 completion:^{ [self resetIndicator]; }];
    } else {
        ABLog(@"gesture ended → cancel");
        if (gBackStrategy == 3 && pan) ABLPEnd(pan, NO);
        [self animateRetractWithDuration:0.25 completion:^{ [self resetIndicator]; }];
    }
    ABRemovePredictivePreview();
}

- (void)ab_gestureCancelled {
    gBacking = NO;
    if (gLPTransition) ABLPEnd(nil, NO);
    ABRemovePredictivePreview();
    [self animateRetractWithDuration:0.25 completion:^{ [self resetIndicator]; }];
}

- (void)ab_edgePan:(UIScreenEdgePanGestureRecognizer *)edge {
    CGPoint loc = [edge locationInView:self];
    CGFloat dx = [edge translationInView:self].x;
    switch (edge.state) {
        case UIGestureRecognizerStateBegan:
            [self ab_gestureBeganAt:loc pan:edge];
            break;
        case UIGestureRecognizerStateChanged:
            [self ab_gestureChangedWithDX:dx pan:edge];
            break;
        case UIGestureRecognizerStateEnded:
            [self ab_gestureEndedBack:self.indicatorWidth >= kMinWidth pan:edge];
            break;
        case UIGestureRecognizerStateCancelled:
        case UIGestureRecognizerStateFailed:
            [self ab_gestureCancelled];
            break;
        default: break;
    }
}

- (void)ab_pan:(UIPanGestureRecognizer *)pan {
    CGPoint loc = [pan locationInView:self];
    CGFloat dx = [pan translationInView:self].x;
    switch (pan.state) {
        case UIGestureRecognizerStateBegan:
            [self ab_gestureBeganAt:loc pan:pan];
            break;
        case UIGestureRecognizerStateChanged:
            [self ab_gestureChangedWithDX:dx pan:pan];
            break;
        case UIGestureRecognizerStateEnded:
            [self ab_gestureEndedBack:self.indicatorWidth >= kMinWidth pan:pan];
            break;
        case UIGestureRecognizerStateCancelled:
        case UIGestureRecognizerStateFailed:
            [self ab_gestureCancelled];
            break;
        default: break;
    }
}

@end

// ─────────────────────────── 策略 2：导航栈内驱动系统转场 ───────────────────────────

@interface _UINavigationInteractiveTransition : NSObject
- (void)handleNavigationTransition:(UIPanGestureRecognizer *)pan;
@end

@interface ABNavPanDelegate : NSObject <UIGestureRecognizerDelegate>
@end
@implementation ABNavPanDelegate
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr shouldReceiveTouch:(UITouch *)touch {
    // 全屏手势但仅当触摸从左右边缘开始
    CGPoint p = [touch locationInView:gr.view];
    return p.x <= gTriggerRange || (gRightEdge && p.x >= gr.view.bounds.size.width - gRightTriggerRange);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return NO;
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gr {
    UIPanGestureRecognizer *p = (UIPanGestureRecognizer *)gr;
    CGPoint v = [p velocityInView:p.view];
    return fabs(v.x) > fabs(v.y);
}

// 策略 2 手势回调：驱动系统导航交互转场；非标准导航容器（Safari/Discord/LocalSend 等自定义容器）
// 退化为通用 ABDoBack()（窗口解析 pop/dismiss/webView goBack），保证右滑在这些 App 也有效
- (void)abNavPan:(UIPanGestureRecognizer *)pan {
    if (!gEnabled || !ABAppAllowed()) return;
    UINavigationController *nav = (UINavigationController *)pan.view.nextResponder;
    if (pan.state == UIGestureRecognizerStateBegan) {
        ABHaptic(UIImpactFeedbackStyleLight);
    }
    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled || pan.state == UIGestureRecognizerStateFailed) {
        if (![nav isKindOfClass:[UINavigationController class]]) {
            // 自定义容器：直接走通用返回解析（窗口解析 + webView goBack 兜底）
            ABDoBack();
            return;
        }
        CGFloat dx = [pan translationInView:pan.view].x;
        CGFloat vx = [pan velocityInView:pan.view].x;
        if (fabs(dx) > 60 || fabs(vx) > 500) {
            ABDriveSystemTransition(nav, pan);
        } else {
            [nav popViewControllerAnimated:NO]; // 回弹取消转场
        }
    } else if ([nav isKindOfClass:[UINavigationController class]]) {
        ABDriveSystemTransition(nav, pan);
    }
}
@end

static ABNavPanDelegate *gNavPanDelegate = nil;

static void ABInstallNavGesture(UINavigationController *nav) {
    // 策略 3 走 overlay 手势直驱系统转场，无需 nav 层附加手势
    if (gBackStrategy == 3 || gBackStrategy < 1 || !nav) return;
    static const void *kInstalledKey = &kInstalledKey;
    if (objc_getAssociatedObject(nav, kInstalledKey)) return;
    objc_setAssociatedObject(nav, kInstalledKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    // 保留系统边缘返回手势作为兜底（不主动禁用）；策略 2 手势作为增量补充
    if (!gNavPanDelegate) gNavPanDelegate = [ABNavPanDelegate new];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:gNavPanDelegate action:@selector(abNavPan:)];
    pan.delegate = gNavPanDelegate;
    pan.maximumNumberOfTouches = 1;
    [nav.view addGestureRecognizer:pan];
    objc_setAssociatedObject(nav, @"abNavPan", pan, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// ─────────────────────────── 全局挂载 ───────────────────────────

static void ABAttachToWindow(UIWindow *appWindow) {
    if (gOverlay) {
        if (!gOverlay.windowScene && appWindow.windowScene) gOverlay.windowScene = appWindow.windowScene;
        return;
    }
    ABOverlayWindow *overlay = [[ABOverlayWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    if (appWindow.windowScene) overlay.windowScene = appWindow.windowScene;
    overlay.windowLevel = UIWindowLevelStatusBar + 1;
    overlay.rootViewController = [ABBackViewController new];
    overlay.hidden = NO;
    gOverlay = overlay;
    ABLog(@"overlay window attached");
}


// ─────────────────────────── App 内安装入口（不再依赖 substrate/ellekit）───────────────────────────

static void ABInstallIntoWindow(UIWindow *appWindow) {
    ABAttachToWindow(appWindow);
}

void MTAndroidBackInstall(UIWindow *appWindow) {
    ABReloadPrefs();
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL,
                                    ABPrefsChanged, (CFStringRef)kPrefsChangedNotif,
                                    NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    [[NSNotificationCenter defaultCenter] addObserverForName:UIKeyboardWillShowNotification
                                                      object:nil queue:nil usingBlock:^(NSNotification *n) { gKeyboardVisible = YES; }];
    [[NSNotificationCenter defaultCenter] addObserverForName:UIKeyboardWillHideNotification
                                                      object:nil queue:nil usingBlock:^(NSNotification *n) { gKeyboardVisible = NO; }];
    ABLog(@"内置 AndroidBack v1.1.7 安装到 %@", appWindow);
    ABInstallIntoWindow(appWindow);
}

// 窗口重建/旋转后补挂
void MTAndroidBackAttachIfNeeded(UIWindow *appWindow) {
    if (!appWindow) return;
    ABAttachToWindow(appWindow);
}

BOOL MTAndroidBackIsAttached(void) {
    return gOverlay != nil;
}
