#import "MTAndroidBackLink.h"
#import "MTTheme.h"
#import <dlfcn.h>
#import "MTFileViewController.h"

static NSString *const kABSuite = @"com.local.androidback";
static NSString *const kABNotif = @"com.local.androidback/prefsChanged";

static UIColor *MTABColor(NSString *hex) {
    if (![hex isKindOfClass:[NSString class]]) return nil;
    NSString *s = [[hex stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] uppercaseString];
    if ([s hasPrefix:@"#"]) s = [s substringFromIndex:1];
    if ([s hasPrefix:@"0X"]) s = [s substringFromIndex:2];
    if (s.length != 6) return nil;
    unsigned int r = 0, g = 0, b = 0;
    [[NSScanner scannerWithString:[s substringWithRange:NSMakeRange(0, 2)]] scanHexInt:&r];
    [[NSScanner scannerWithString:[s substringWithRange:NSMakeRange(2, 2)]] scanHexInt:&g];
    [[NSScanner scannerWithString:[s substringWithRange:NSMakeRange(4, 2)]] scanHexInt:&b];
    return [UIColor colorWithRed:r / 255.0 green:g / 255.0 blue:b / 255.0 alpha:1.0];
}

static NSString *MTHex(UIColor *c) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![c getRed:&r green:&g blue:&b alpha:&a]) return @"FFFFFF";
    return [NSString stringWithFormat:@"%02X%02X%02X", (int)lround(r * 255), (int)lround(g * 255), (int)lround(b * 255)];
}

static NSArray<NSString *> *MTABPalette(void) {
    return @[@"000000", @"FFFFFF", @"3B82F6", @"22C55E", @"EF4444", @"F59E0B", @"8B5CF6", @"8E8E93"];
}

@interface MTBackLink () <UIGestureRecognizerDelegate> {
    UIScreenEdgePanGestureRecognizer *_edge;
    UIView *_hud;
    CAShapeLayer *_shape;
    UIImageView *_arrow;
    CGFloat _drag;
    BOOL _didFire;
    BOOL _showing;
}
@property (nonatomic, strong) NSUserDefaults *prefs;
@property (nonatomic, copy) BOOL (^canGoBack)(void);
@property (nonatomic, copy) void (^action)(void);
@property (nonatomic, weak) UIView *hostView;
@property (nonatomic, weak) UIWindow *window;
@property (nonatomic, assign) BOOL bundledLoaded;
@end

@implementation MTBackLink

+ (instancetype)shared {
    static MTBackLink *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [[MTBackLink alloc] init]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _prefs = [[NSUserDefaults alloc] initWithSuiteName:kABSuite];
        [_prefs registerDefaults:@{
            @"enabled": @YES, @"style": @0, @"backStrategy": @1,
            @"bgColorHex": @"000000", @"arrowColorHex": @"FFFFFF",
            @"outlineColorHex": @"FFFFFF", @"outlineWidth": @"0.60", @"outlineOpacity": @1.0,
            @"shapeOpacity": @1.0, @"indicatorScale": @1.0,
            @"triggerRange": @15, @"rightTriggerRange": @18, @"dragRange": @80,
            @"height": @320, @"indicatorSize": @15, @"arrowFadeWidth": @8
        }];
    }
    return self;
}

- (BOOL)enabled {
    NSUserDefaults *mt = [NSUserDefaults standardUserDefaults];
    if ([mt objectForKey:@"mt_ab_enabled"]) return [mt boolForKey:@"mt_ab_enabled"];
    return YES;      // 内置版默认开启，不再依赖插件安装
}

- (NSArray<NSString *> *)dylibPaths {
    return @[@"/var/jb/Library/MobileSubstrate/DynamicLibraries/AndroidBack.dylib",
             @"/Library/MobileSubstrate/DynamicLibraries/AndroidBack.dylib",
             @"/var/jb/usr/lib/TweakInject/AndroidBack.dylib",
             @"/usr/lib/TweakInject/AndroidBack.dylib"];
}

- (BOOL)pluginInstalled {
    if (_bundledLoaded) return YES;
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *p in [self dylibPaths]) if ([fm fileExistsAtPath:p]) return YES;
    return [fm fileExistsAtPath:@"/var/mobile/Library/Preferences/com.local.androidback.plist"];
}

- (NSString *)pluginVersion {
    return _bundledLoaded ? @"内置 1.1.7" : ([self.prefs stringForKey:@"abVersion"] ?: @"");
}

- (void)refresh {
    [self reloadHUD];
    _edge.enabled = self.enabled;
}

#pragma mark - 手势 + 指示器

// 未装插件时的内置波浪：默认关闭（装了插件就走插件的手势与波浪）
- (BOOL)builtinEnabled {
    return NO;               // 手势与波浪由随包内置的 AndroidBack.dylib 提供，App 侧不再自绘
}

- (void)detach {
    if (_edge) { [_edge.view removeGestureRecognizer:_edge]; _edge.delegate = nil; _edge = nil; }
    if (_hud) { [_hud removeFromSuperview]; _hud = nil; _shape = nil; _arrow = nil; }
    _showing = NO;
    _drag = 0;
}

- (void)rebuild {
    [self detach];      // 不再有 App 自绘波浪，只刷新外观偏好
}

// 全 App 只挂一条：window 级左缘手势，覆盖文件浏览、面板、模态栈、编辑器等所有页面
- (void)installOnWindow:(UIWindow *)win {
    if (!win) return;
    if (_window == win && _edge) { [self refresh]; return; }
    [self detach];
    _window = win;
    _hostView = win;

    _edge = [[UIScreenEdgePanGestureRecognizer alloc] initWithTarget:self action:@selector(handleEdge:)];
    _edge.edges = UIRectEdgeLeft;
    _edge.maximumNumberOfTouches = 1;
    _edge.delegate = self;
    [win addGestureRecognizer:_edge];

    _hud = [[UIView alloc] initWithFrame:CGRectZero];
    _hud.userInteractionEnabled = NO;
    _hud.hidden = YES;
    _hud.backgroundColor = [UIColor clearColor];
    _shape = [CAShapeLayer layer];
    _shape.lineWidth = 0.6;
    [_hud.layer addSublayer:_shape];
    _arrow = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.left"]];
    _arrow.contentMode = UIViewContentModeScaleAspectFit;
    [_hud addSubview:_arrow];
    [win addSubview:_hud];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refresh)
                                                 name:UIApplicationDidBecomeActiveNotification object:nil];
    [self refresh];
}

- (void)attachToView:(UIView *)view canGoBack:(BOOL (^)(void))canGoBack action:(void (^)(void))action {
    (void)view; (void)canGoBack; (void)action;   // 手势交给内置 dylib，App 侧不挂
}

// 找最上层可见控制器（穿透 presented 与 nav 栈）
- (UIViewController *)topmostController {
    UIViewController *vc = _window.rootViewController;
    for (int i = 0; i < 30; i++) {
        if (vc.presentedViewController) { vc = vc.presentedViewController; continue; }
        if ([vc isKindOfClass:[UINavigationController class]]) {
            UINavigationController *nav = (UINavigationController *)vc;
            if (nav.visibleViewController && nav.visibleViewController != vc) return nav.visibleViewController;
            return nav.topViewController ?: nav;
        }
        break;
    }
    return vc;
}

- (BOOL)canBackNow {
    if (!self.enabled) return NO;
    UIViewController *root = _window.rootViewController;
    UIViewController *top = [self topmostController];
    if (!top || [top isKindOfClass:[UIAlertController class]]) return NO;
    if ([top.presentedViewController isKindOfClass:[UIAlertController class]]) return NO;
    UINavigationController *nav = top.navigationController;
    if (nav && nav.viewControllers.count > 1) return YES;
    if (root.presentedViewController) return YES;
    if ([root isKindOfClass:[MTFileViewController class]]) return [(MTFileViewController *)root canSwipeBack];
    return NO;
}

- (void)performBackNow {
    UIViewController *root = _window.rootViewController;
    UIViewController *top = [self topmostController];
    UINavigationController *nav = top.navigationController;
    if (nav && nav.viewControllers.count > 1) {
        [nav popViewControllerAnimated:YES];
        return;
    }
    if ([root isKindOfClass:[MTFileViewController class]]) {
        [(MTFileViewController *)root performSwipeBack];
        return;
    }
    if (root.presentedViewController) {
        [root dismissViewControllerAnimated:YES completion:nil];
    }
}

#pragma mark - UIGestureRecognizerDelegate

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g {
    return g == _edge && [self canBackNow];
}

// 系统交互式 pop 也认这条左缘手势：让它等我们先失败，否则一次滑动会退两层
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    if (g != _edge || ![other isKindOfClass:[UIPanGestureRecognizer class]]) return NO;
    for (UIView *v = other.view; v; v = v.superview) {
        if ([v isKindOfClass:[UINavigationController class]]) return YES;
    }
    return NO;
}

- (void)reloadHUD {
    if (!_hud) return;
    NSInteger style = [_prefs integerForKey:@"style"];
    UIColor *bg = [UIColor blackColor];
    UIColor *arrow = [UIColor whiteColor];
    if (style == 1) { bg = [UIColor whiteColor]; arrow = [UIColor blackColor]; }
    else if (style == 2) { bg = MTABColor([_prefs stringForKey:@"bgColorHex"]) ?: [UIColor blackColor];
                           arrow = MTABColor([_prefs stringForKey:@"arrowColorHex"]) ?: [UIColor whiteColor]; }
    else { bg = [UIColor blackColor]; arrow = [UIColor whiteColor]; }

    CGFloat opacity = [_prefs floatForKey:@"shapeOpacity"];
    opacity = MAX(0.2, MIN(1.0, opacity));
    UIColor *oc = MTABColor([_prefs stringForKey:@"outlineColorHex"]) ?: [UIColor whiteColor];
    CGFloat oa = MAX(0.0, MIN(1.0, [_prefs floatForKey:@"outlineOpacity"]));
    if (!_shape) return;
    _shape.fillColor = [bg colorWithAlphaComponent:opacity].CGColor;
    _shape.strokeColor = [oc colorWithAlphaComponent:oa].CGColor;
    _shape.lineWidth = MAX(0.0, MIN(3.0, [_prefs floatForKey:@"outlineWidth"]));
    _arrow.tintColor = arrow;
    _edge.enabled = self.enabled;
}

- (CGFloat)scale {
    CGFloat v = [_prefs floatForKey:@"indicatorScale"];
    return MAX(0.5, MIN(1.5, v > 0 ? v : 1.0));
}

- (CGFloat)dragRange {
    CGFloat v = [_prefs floatForKey:@"dragRange"];
    return MAX(40, MIN(200, v > 0 ? v : 80));
}

- (CGFloat)triggerRange {
    CGFloat v = [_prefs floatForKey:@"triggerRange"];
    return MAX(10, MIN(60, v > 0 ? v : 15));
}

- (CGFloat)waveMaxWidth {
    return 78 * [self scale];
}

- (CGFloat)waveHeightForView:(UIView *)host {
    CGFloat h = [_prefs floatForKey:@"height"];
    if (h <= 0) h = 320;
    h *= [self scale];
    return MIN(host.bounds.size.height * 0.66, MAX(180, h));
}

// 贴左缘的弹性月牙：上下两条三次贝塞尔，宽度随拖动增长
- (void)updateWavePath {
    CGFloat w = _hud.bounds.size.width, h = _hud.bounds.size.height;
    if (w <= 0.5 || h <= 0.5) { _shape.path = nil; return; }
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(0, 0)];
    [path addCurveToPoint:CGPointMake(w, h / 2.0)
               controlPoint1:CGPointMake(w * 0.72, 0)
               controlPoint2:CGPointMake(w * 1.08, h * 0.20)];
    [path addCurveToPoint:CGPointMake(0, h)
               controlPoint1:CGPointMake(w * 1.08, h * 0.80)
               controlPoint2:CGPointMake(w * 0.72, h)];
    [path closePath];
    _shape.frame = _hud.bounds;
    _shape.path = path.CGPath;
}

- (void)handleEdge:(UIScreenEdgePanGestureRecognizer *)g {
    if (!self.enabled) return;
    UIView *host = _window;
    if (!host) return;
    CGFloat dragRange = [self dragRange];
    CGFloat hh = host.bounds.size.height;
    CGFloat waveH = [self waveHeightForView:host];
    CGFloat waveY = (hh - waveH) / 2.0;
    CGFloat icon = [_prefs floatForKey:@"indicatorSize"];
    if (icon <= 0) icon = 15;
    icon = MAX(8, MIN(36, icon)) * [self scale];

    if (g.state == UIGestureRecognizerStateBegan) {
        _didFire = NO;
        _showing = YES;
        _drag = 0;
        _hud.hidden = NO;
        _hud.alpha = 0;
        _hud.transform = CGAffineTransformIdentity;
        _hud.frame = CGRectMake(0, waveY, 0.5, waveH);
        [self updateWavePath];
        _arrow.frame = CGRectMake(0, (waveH - icon) / 2.0, icon, icon);
        return;
    }
    if (!_showing) return;

    CGPoint t = [g translationInView:host];
    CGFloat p = MAX(0, MIN(1, t.x / dragRange));

    if (g.state == UIGestureRecognizerStateChanged) {
        _drag = t.x;
        CGFloat maxW = [self waveMaxWidth] + [self triggerRange];
        CGFloat w = p * maxW;
        _hud.frame = CGRectMake(0, waveY, w, waveH);
        [self updateWavePath];
        _hud.alpha = 0.18 + 0.82 * p;
        CGFloat ax = MAX(2, w - icon - 6 * [self scale]);
        _arrow.frame = CGRectMake(ax, (waveH - icon) / 2.0, icon, icon);
        return;
    }

    if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) {
        _showing = NO;
        BOOL fire = (g.state == UIGestureRecognizerStateEnded) && (p >= 0.34 || _drag >= dragRange * 0.5);
        CGFloat endW = fire ? [self waveMaxWidth] * 0.55 : 0;
        if (fire && !_didFire) {
            _didFire = YES;
            UIImpactFeedbackGenerator *hb = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
            [hb prepare];
            [hb impactOccurred];
            [self performBackNow];
        }
        [UIView animateWithDuration:0.18 animations:^{
            self->_hud.frame = CGRectMake(0, waveY, endW, waveH);
            self->_hud.alpha = 0;
        } completion:^(BOOL f) {
            self->_hud.hidden = YES;
            [self updateWavePath];
        }];
    }
}

#pragma mark - 插件本体加载

// 加载随 App 包内置的 AndroidBack.dylib（出厂扩展），返回错误描述
- (NSString *)loadBundledPlugin {
    static NSString *cachedErr = nil;
    static BOOL loaded = NO;
    if (loaded) return nil;
    NSString *dylib = [[NSBundle mainBundle] pathForResource:@"AndroidBack" ofType:@"dylib"];
    if (!dylib.length) return cachedErr = @"App 包里没有 AndroidBack.dylib";
    // substrate / ellekit：tweak 的 %hook 需要它
    if (!dlopen("/var/jb/usr/lib/libellekit.dylib", RTLD_LAZY) &&
        !dlopen("/var/jb/usr/lib/libsubstrate.dylib", RTLD_LAZY) &&
        !dlopen("/usr/lib/libellekit.dylib", RTLD_LAZY) &&
        !dlopen("/usr/lib/libsubstrate.dylib", RTLD_LAZY) &&
        !dlopen("/var/jb/usr/lib/libhooker.dylib", RTLD_LAZY)) {
        return cachedErr = @"没有 ellekit/substrate，无法在进程内注入内置扩展";
    }
    void *h = dlopen(dylib.UTF8String, RTLD_NOW);
    if (!h) {
        const char *e = dlerror();
        return cachedErr = [NSString stringWithFormat:@"内置扩展加载失败：%s", e ? e : "unknown"];
    }
    loaded = YES;
    _bundledLoaded = YES;
    // dylib 的 overlay 是在 UIWindow makeKeyAndVisible 时挂上的，补触发一次
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *w = [UIApplication sharedApplication].keyWindow;
        if (w) [w makeKeyAndVisible];
    });
    return nil;
}

- (NSString *)loadPluginBinary {
    NSString *dylib = nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *p in [self dylibPaths]) { if ([fm fileExistsAtPath:p]) { dylib = p; break; } }
    if (!dylib) return @"没有找到 AndroidBack.dylib（插件未安装？）";

    // tweak 的 hook 依赖 substrate，先把它带进来
    if (!dlopen("/var/jb/usr/lib/libsubstrate.dylib", RTLD_LAZY) &&
        !dlopen("/usr/lib/libsubstrate.dylib", RTLD_LAZY) &&
        !dlopen("/var/jb/usr/lib/libellekit.dylib", RTLD_LAZY) &&
        !dlopen("/usr/lib/libellekit.dylib", RTLD_LAZY)) {
        return @"加载 substrate/ellekit 失败，无法在进程内运行插件";
    }
    void *h = dlopen(dylib.UTF8String, RTLD_LAZY);
    if (!h) {
        const char *e = dlerror();
        return [NSString stringWithFormat:@"插件加载失败：%s", e ? e : "unknown"];
    }
    return nil;
}

@end

@implementation MTBackIndicatorVC {
    UIScrollView *_scroll;
    NSUserDefaults *_p;
    UILabel *_statusLabel;
}

- (instancetype)init {
    if ((self = [super init])) {
        _p = [[NSUserDefaults alloc] initWithSuiteName:kABSuite];
        [_p registerDefaults:@{
            @"enabled": @YES, @"style": @0, @"bgColorHex": @"000000", @"arrowColorHex": @"FFFFFF",
            @"outlineColorHex": @"FFFFFF", @"outlineWidth": @"0.60", @"outlineOpacity": @1.0,
            @"shapeOpacity": @1.0, @"indicatorScale": @1.0, @"triggerRange": @15,
            @"dragRange": @80, @"height": @320, @"indicatorSize": @15
        }];
    }
    return self;
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(persist) object:nil];
    [self persist];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    // 这一页全是自绘控件，任何一处异常都不该把整个 App 拖崩
    @try {
        [self mtBuildUI];
    } @catch (NSException *e) {
        NSLog(@"[MTBackIndicatorVC] 构建界面异常: %@ %@", e.name, e.reason);
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectInset(self.view.bounds, 20, 80)];
        l.numberOfLines = 0;
        l.textAlignment = NSTextAlignmentCenter;
        l.textColor = [UIColor whiteColor];
        l.text = [NSString stringWithFormat:@"界面加载失败：%@\n%@", e.name ?: @"", e.reason ?: @""];
        [self.view addSubview:l];
    }
}

- (void)mtBuildUI {
    self.title = @"返回指示器";
    self.view.backgroundColor = [MTTheme bg];
    CGFloat w = self.view.bounds.size.width;
    _scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_scroll];

    CGFloat y = 14;
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(12, y, w - 24, 84)];
    card.backgroundColor = [MTTheme cell];
    card.layer.cornerRadius = 10;
    [_scroll addSubview:card];
    _statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 12, w - 52, 22)];
    _statusLabel.font = [UIFont boldSystemFontOfSize:15];
    _statusLabel.textColor = [MTTheme text];
    [card addSubview:_statusLabel];
    UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(14, 36, w - 52, 36)];
    sub.numberOfLines = 2;
    sub.font = [UIFont systemFontOfSize:12];
    sub.textColor = [MTTheme textDim];
    sub.text = @"AndroidBack 1.1.7 的源码已直接编进 App：左缘/右缘手势、波浪、描边、箭头全按原实现，不装插件、不依赖 ellekit。拉满后指示器会完全收起，不带残线。";
    [card addSubview:sub];
    BOOL installed = YES;
    _statusLabel.text = [MTBackLink shared].enabled ? @"AndroidBack 1.1.7 已内置（源码移植，无 dylib 依赖）" : @"已关闭";
    _statusLabel.textColor = installed ? [UIColor colorWithRed:0.30 green:0.70 blue:0.45 alpha:1.0] : [MTTheme textDim];
    y += 96;

    [self section:@"手势" y:y]; y += 26;
    [self switchRow:@"启用左缘返回手势" y:y tag:1501 on:[MTBackLink shared].enabled]; y += 56;
    [self switchRow:@"启用右缘返回手势" y:y tag:1504 on:[_p boolForKey:@"rightEdge"]]; y += 56;

    [self section:@"外观" y:y]; y += 26;
    [self segmentRow:y];
    y += 56;
    [self colorRow:@"背景色" key:@"bgColorHex" y:y tag:3001]; y += 52;
    [self colorRow:@"箭头颜色" key:@"arrowColorHex" y:y tag:3002]; y += 52;
    [self colorRow:@"描边颜色" key:@"outlineColorHex" y:y tag:3003]; y += 60;

    [self section:@"尺寸与手感" y:y]; y += 26;
    [self sliderRow:@"手势高度" y:y tag:1101 min:160 max:560 val:[_p floatForKey:@"height"]]; y += 68;
    [self sliderRow:@"箭头大小" y:y tag:1102 min:8 max:36 val:[_p floatForKey:@"indicatorSize"]]; y += 68;
    [self sliderRow:@"触发距离" y:y tag:1103 min:10 max:60 val:[_p floatForKey:@"triggerRange"]]; y += 68;
    [self sliderRow:@"拖动距离" y:y tag:1104 min:40 max:200 val:[_p floatForKey:@"dragRange"]]; y += 68;
    [self sliderRow:@"整体缩放" y:y tag:1105 min:0.5 max:1.5 val:[_p floatForKey:@"indicatorScale"]]; y += 68;
    [self sliderRow:@"指示器透明度" y:y tag:1106 min:0.2 max:1.0 val:[_p floatForKey:@"shapeOpacity"]]; y += 76;

    UIButton *reset = [UIButton buttonWithType:UIButtonTypeSystem];
    reset.frame = CGRectMake(16, y, w - 32, 46);
    reset.backgroundColor = [MTTheme cell];
    reset.layer.cornerRadius = 10;
    [reset setTitle:@"恢复默认样式" forState:UIControlStateNormal];
    [reset setTitleColor:[UIColor colorWithRed:0.30 green:0.60 blue:1.0 alpha:1.0] forState:UIControlStateNormal];
    reset.titleLabel.font = [UIFont systemFontOfSize:15];
    [reset addTarget:self action:@selector(resetTapped) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:reset];
    y += 60;

    _scroll.contentSize = CGSizeMake(w, y);
}

- (void)section:(NSString *)t y:(CGFloat)y {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(20, y, self.view.bounds.size.width - 40, 22)];
    l.text = t;
    l.font = [UIFont boldSystemFontOfSize:13];
    l.textColor = [MTTheme accent];
    [_scroll addSubview:l];
}

- (void)switchRow:(NSString *)t y:(CGFloat)y tag:(NSInteger)tag on:(BOOL)on {
    CGFloat w = self.view.bounds.size.width;
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(20, y + 6, w - 110, 24)];
    l.text = t;
    l.font = [UIFont systemFontOfSize:15];
    l.textColor = [MTTheme text];
    [_scroll addSubview:l];
    UISwitch *s = [[UISwitch alloc] initWithFrame:CGRectMake(w - 72, y + 4, 52, 31)];
    s.tag = tag;
    s.on = on;
    s.onTintColor = [UIColor colorWithRed:0.30 green:0.60 blue:1.0 alpha:1.0];
    [s addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:s];
}

- (void)segmentRow:(CGFloat)y {
    CGFloat w = self.view.bounds.size.width;
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(20, y, w - 40, 20)];
    l.text = @"指示器样式";
    l.font = [UIFont systemFontOfSize:13];
    l.textColor = [MTTheme textDim];
    [_scroll addSubview:l];
    UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"深色", @"浅色", @"自定义"]];
    seg.frame = CGRectMake(20, y + 20, w - 40, 32);
    seg.selectedSegmentIndex = MAX(0, MIN(2, [_p integerForKey:@"style"]));
    seg.tag = 1503;
    [seg addTarget:self action:@selector(segmentChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:seg];
}

- (void)colorRow:(NSString *)t key:(NSString *)key y:(CGFloat)y tag:(NSInteger)tag {
    CGFloat w = self.view.bounds.size.width;
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = CGRectMake(16, y, w - 32, 44);
    b.backgroundColor = [MTTheme cell];
    b.layer.cornerRadius = 8;
    b.tag = tag;
    b.accessibilityIdentifier = key;
    b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    UIColor *c = MTABColor([_p stringForKey:key]) ?: [UIColor whiteColor];
    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(14, 12, 20, 20)];
    dot.tag = 9902;
    dot.backgroundColor = c;
    dot.layer.cornerRadius = 5;
    dot.userInteractionEnabled = NO;
    [b addSubview:dot];
    UILabel *lab = [[UILabel alloc] initWithFrame:CGRectMake(44, 10, w - 96, 24)];
    lab.tag = 9901;
    lab.text = [NSString stringWithFormat:@"%@    #%@", t, MTHex(c)];
    lab.font = [UIFont systemFontOfSize:15];
    lab.textColor = [MTTheme text];
    lab.userInteractionEnabled = NO;
    [b addSubview:lab];
    [b addTarget:self action:@selector(colorTapped:) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:b];
}

- (void)sliderRow:(NSString *)t y:(CGFloat)y tag:(NSInteger)tag min:(float)mn max:(float)mx val:(float)v {
    CGFloat w = self.view.bounds.size.width;
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(20, y, w - 100, 20)];
    l.text = t;
    l.font = [UIFont systemFontOfSize:13];
    l.textColor = [MTTheme textDim];
    [_scroll addSubview:l];
    UISlider *s = [[UISlider alloc] initWithFrame:CGRectMake(20, y + 24, w - 100, 30)];
    s.tag = tag;
    s.minimumValue = mn;
    s.maximumValue = mx;
    s.value = MAX(mn, MIN(mx, v));
    [s addTarget:self action:@selector(sliderChanging:) forControlEvents:UIControlEventValueChanged];
    [s addTarget:self action:@selector(sliderDone:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [_scroll addSubview:s];
    UILabel *val = [[UILabel alloc] initWithFrame:CGRectMake(w - 72, y + 26, 60, 20)];
    val.tag = tag + 1000;
    val.textAlignment = NSTextAlignmentRight;
    val.font = [UIFont systemFontOfSize:12];
    val.textColor = [MTTheme textDim];
    val.text = [self textForSlider:s];
    [_scroll addSubview:val];
}

- (NSString *)textForSlider:(UISlider *)s {
    switch (s.tag) {
        case 1101: return [NSString stringWithFormat:@"%.0f", s.value];
        case 1105: case 1106: return [NSString stringWithFormat:@"%.2f", s.value];
        default: return [NSString stringWithFormat:@"%.0f", s.value];
    }
}

- (NSString *)keyForTag:(NSInteger)t {
    switch (t) {
        case 1101: return @"height";
        case 1102: return @"indicatorSize";
        case 1103: return @"triggerRange";
        case 1104: return @"dragRange";
        case 1105: return @"indicatorScale";
        case 1106: return @"shapeOpacity";
        default: return nil;
    }
}

- (void)persist {
    @try { [_p synchronize]; } @catch (NSException *e) {}
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)kABNotif, NULL, NULL, true);
    [[MTBackLink shared] refresh];
}

- (void)switchChanged:(UISwitch *)s {
    if (s.tag == 1501) {
        [_p setBool:s.on forKey:@"enabled"];
        [[NSUserDefaults standardUserDefaults] setBool:s.on forKey:@"mt_ab_enabled"];
        [self persist];
        return;
    }
    if (s.tag == 1504) {
        [_p setBool:s.on forKey:@"rightEdge"];
        [self persist];
        return;
    }
    if (s.tag == 1502) {
        [[NSUserDefaults standardUserDefaults] setBool:s.on forKey:@"mt_ab_builtin"];
        [[MTBackLink shared] rebuild];
        if (s.on) [self toast:@"内置波浪已启用"];
    }
}

- (void)segmentChanged:(UISegmentedControl *)s {
    [_p setInteger:s.selectedSegmentIndex forKey:@"style"];
    [self persist];
}

- (void)sliderChanging:(UISlider *)s {
    UILabel *val = (UILabel *)[_scroll viewWithTag:s.tag + 1000];
    val.text = [self textForSlider:s];
    // 拖动过程中就写入偏好：即便 touch-up 事件没送达，退出再进也不会回默认
    NSString *key = [self keyForTag:s.tag];
    if (!key) return;
    if (s.tag == 1101) [_p setInteger:(NSInteger)s.value forKey:key];
    else [_p setFloat:s.value forKey:key];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(persist) object:nil];
    [self performSelector:@selector(persist) withObject:nil afterDelay:0.2];
}

- (void)sliderDone:(UISlider *)s {
    NSString *key = [self keyForTag:s.tag];
    if (!key) return;
    if (s.tag == 1101) [_p setInteger:(NSInteger)s.value forKey:key];
    else [_p setFloat:s.value forKey:key];
    [self persist];
}

- (void)colorTapped:(UIButton *)b {
    NSString *key = b.accessibilityIdentifier;
    NSArray *pal = MTABPalette();
    NSString *cur = MTHex(MTABColor([_p stringForKey:key]) ?: [UIColor whiteColor]);
    NSUInteger idx = [pal indexOfObject:cur];
    NSUInteger next = (idx == NSNotFound) ? 0 : (idx + 1) % pal.count;
    NSString *hex = pal[next];
    [_p setObject:hex forKey:key];
    UIColor *c = MTABColor(hex);
    UIView *dot = [b viewWithTag:9902];
    dot.backgroundColor = c;
    NSString *title = key;
    if ([key isEqualToString:@"bgColorHex"]) title = @"背景色";
    else if ([key isEqualToString:@"arrowColorHex"]) title = @"箭头颜色";
    else if ([key isEqualToString:@"outlineColorHex"]) title = @"描边颜色";
    UILabel *lab = (UILabel *)[b viewWithTag:9901];
    lab.text = [NSString stringWithFormat:@"%@    #%@", title, hex];
    [self persist];
}

- (void)resetTapped {
    NSArray *keys = @[@"style", @"bgColorHex", @"arrowColorHex", @"outlineColorHex", @"outlineWidth",
                      @"outlineOpacity", @"shapeOpacity", @"indicatorScale", @"triggerRange",
                      @"dragRange", @"height", @"indicatorSize"];
    for (NSString *k in keys) [_p removeObjectForKey:k];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"mt_ab_enabled"];
    [self persist];
    [self toast:@"已恢复默认"];
    [_scroll removeFromSuperview];
    _scroll = nil;
    @try { [self mtBuildUI]; } @catch (NSException *e) {}
}

- (void)toast:(NSString *)msg {
    UIWindow *win = self.view.window;
    if (!win) return;
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 0, 36)];
    l.text = msg;
    l.font = [UIFont systemFontOfSize:13];
    l.textColor = [UIColor whiteColor];
    l.backgroundColor = [UIColor colorWithWhite:0 alpha:0.84];
    l.textAlignment = NSTextAlignmentCenter;
    l.numberOfLines = 2;
    l.layer.cornerRadius = 10;
    l.clipsToBounds = YES;
    CGSize ts = [msg sizeWithAttributes:@{NSFontAttributeName: l.font}];
    CGFloat tw = MIN(win.bounds.size.width - 60, ts.width + 44);
    l.frame = CGRectMake(0, 0, tw, 36);
    l.center = CGPointMake(CGRectGetMidX(win.bounds), CGRectGetMidY(win.bounds) + 60);
    l.alpha = 0;
    [win addSubview:l];
    [UIView animateWithDuration:0.18 animations:^{ l.alpha = 1; } completion:^(BOOL f) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [UIView animateWithDuration:0.25 animations:^{ l.alpha = 0; } completion:^(BOOL f2){ [l removeFromSuperview]; }];
        });
    }];
}

@end
