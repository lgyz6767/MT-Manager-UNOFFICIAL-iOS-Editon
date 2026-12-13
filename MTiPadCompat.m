//
//  MTiPadCompat.m
//  MTFile
//
//  iPad 适配兜底：弹出框锚点。
//
//  在 iPad 上，ActionSheet 样式的 UIAlertController、UIActivityViewController 以及
//  modalPresentationStyle = Popover 的控制器都是以 popover 形式弹出的，必须给出
//  sourceView / barButtonItem 之一，否则 UIKit 直接抛异常崩溃。代码里有二十多处
//  ActionSheet，不是每处都设了锚点；这里在 presentViewController 入口统一兜底：
//
//    1. 完全没设锚点 → 锚到用户最后一次按下的位置（长按文件弹菜单时就指向那一行）；
//       没有可用的触摸点时放在发起者视图正中，不带箭头。
//    2. 设了 sourceView 却没设 sourceRect（默认 CGRectZero，箭头会指向视图左上角）
//       → 触摸点落在该视图里就改用触摸点，否则用视图中心。
//
//  iPhone 上这些控制器不是 popover，逻辑不会生效。
//

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "MTiPadCompat.h"

#pragma mark - 固定 frame 页面的伸缩兜底

static UIViewAutoresizing MTAxisMask(CGFloat origin, CGFloat size, CGFloat total, BOOL isX) {
    if (total <= 0 || size <= 0) return UIViewAutoresizingNone;
    CGFloat maxV = origin + size, mid = origin + size / 2.0;
    UIViewAutoresizing flexSize  = isX ? UIViewAutoresizingFlexibleWidth : UIViewAutoresizingFlexibleHeight;
    UIViewAutoresizing flexLead  = isX ? UIViewAutoresizingFlexibleLeftMargin : UIViewAutoresizingFlexibleTopMargin;
    UIViewAutoresizing flexTrail = isX ? UIViewAutoresizingFlexibleRightMargin : UIViewAutoresizingFlexibleBottomMargin;
    if (origin <= 40 && maxV >= total - 40) return flexSize;          // 贴两边：整行/整屏
    if (fabs(mid - total / 2.0) <= 1.0) return flexLead | flexTrail;  // 居中的卡片/标题
    if (origin >= total / 2.0) return flexLead;                       // 右（下）半边：贴右（底）
    if (maxV > total / 2.0) return flexSize;                          // 从左边跨过中线：伸缩
    return UIViewAutoresizingNone;                                    // 左（上）半边的小控件
}

static void MTAutoresizeImpl(UIView *container, BOOL vertical, int depth) {
    if (!container || depth > 4) return;
    CGSize sz = container.bounds.size;
    for (UIView *v in container.subviews) {
        if (v.autoresizingMask == UIViewAutoresizingNone) {
            CGRect f = v.frame;
            UIViewAutoresizing m = MTAxisMask(f.origin.x, f.size.width, sz.width, YES);
            // 滚动容器里的内容高度和视口无关，只做水平方向
            if (vertical && ![container isKindOfClass:[UIScrollView class]])
                m |= MTAxisMask(f.origin.y, f.size.height, sz.height, NO);
            v.autoresizingMask = m;
        }
        Class c = [v class];
        if (c == [UIView class] || c == [UIScrollView class]) MTAutoresizeImpl(v, vertical, depth + 1);
    }
}

void MTAutoresizeForResize(UIView *container, BOOL vertical) {
    container.autoresizesSubviews = YES;
    MTAutoresizeImpl(container, vertical, 0);
}

#pragma mark - 记录最后一次触摸位置

// 只观察、不参与识别：touchesBegan 记下坐标后立刻判失败，不影响任何其他手势和控件
@interface MTTouchPointRecorder : UIGestureRecognizer <UIGestureRecognizerDelegate>
@end

static __weak UIWindow *gLastTouchWindow = nil;
static CGPoint gLastTouchPoint;            // 窗口坐标
static CFTimeInterval gLastTouchTime = 0;

@implementation MTTouchPointRecorder

- (instancetype)init {
    if ((self = [super initWithTarget:nil action:nil])) {
        self.cancelsTouchesInView = NO;
        self.delaysTouchesBegan = NO;
        self.delaysTouchesEnded = NO;
        self.delegate = self;
    }
    return self;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *t = touches.anyObject;
    if (t.window) {
        gLastTouchWindow = t.window;
        gLastTouchPoint = [t locationInView:t.window];
        gLastTouchTime = CACurrentMediaTime();
    }
    self.state = UIGestureRecognizerStateFailed;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}

- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)preventedGestureRecognizer { return NO; }
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)preventingGestureRecognizer { return NO; }

@end

static void MTInstallRecorderOnWindow(UIWindow *win) {
    if (!win) return;
    for (UIGestureRecognizer *g in win.gestureRecognizers)
        if ([g isKindOfClass:[MTTouchPointRecorder class]]) return;
    [win addGestureRecognizer:[[MTTouchPointRecorder alloc] init]];
}

// 触摸点（窗口坐标）换算到 view 坐标；太旧（> 3 秒）或不在 view 里就返回 NO
static BOOL MTRecentTouchInView(UIView *view, CGPoint *outPoint) {
    UIWindow *tw = gLastTouchWindow;
    if (!view || !view.window || !tw) return NO;
    if (CACurrentMediaTime() - gLastTouchTime > 3.0) return NO;
    CGPoint p = [view convertPoint:gLastTouchPoint fromCoordinateSpace:tw.coordinateSpace];
    if (!CGRectContainsPoint(view.bounds, p)) return NO;
    if (outPoint) *outPoint = p;
    return YES;
}

#pragma mark - presentViewController 兜底

static BOOL MTNeedsPopoverAnchor(UIViewController *vc) {
    if ([vc isKindOfClass:[UIAlertController class]])
        return ((UIAlertController *)vc).preferredStyle == UIAlertControllerStyleActionSheet;
    if ([vc isKindOfClass:[UIActivityViewController class]]) return YES;
    return vc.modalPresentationStyle == UIModalPresentationPopover;
}

static void MTFixPopoverAnchor(UIViewController *presenter, UIViewController *vc) {
    if (UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPad) return;
    if (!MTNeedsPopoverAnchor(vc)) return;
    UIPopoverPresentationController *ppc = vc.popoverPresentationController;
    if (!ppc || ppc.barButtonItem) return;
    if (@available(iOS 16.0, *)) { if (ppc.sourceItem) return; }

    CGPoint p;
    if (ppc.sourceView) {
        // 调用方给了 sourceView：只在没给 sourceRect 时补一个，别覆盖原有意图
        if (!CGRectEqualToRect(ppc.sourceRect, CGRectZero)) return;
        UIView *sv = ppc.sourceView;
        if (MTRecentTouchInView(sv, &p)) {
            ppc.sourceRect = CGRectMake(p.x, p.y, 1, 1);
        } else {
            ppc.sourceRect = CGRectMake(CGRectGetMidX(sv.bounds), CGRectGetMidY(sv.bounds), 1, 1);
            ppc.permittedArrowDirections = 0;
        }
        return;
    }

    UIView *host = presenter.viewIfLoaded.window ? presenter.view : nil;
    if (!host) host = gLastTouchWindow ?: UIApplication.sharedApplication.keyWindow;
    if (!host) return;
    ppc.sourceView = host;
    if (MTRecentTouchInView(host, &p)) {
        ppc.sourceRect = CGRectMake(p.x, p.y, 1, 1);
    } else {
        ppc.sourceRect = CGRectMake(CGRectGetMidX(host.bounds), CGRectGetMidY(host.bounds), 1, 1);
        ppc.permittedArrowDirections = 0;
    }
}

static IMP gOrigPresent = NULL;

static void MTPresentHook(UIViewController *self, SEL _cmd, UIViewController *vc, BOOL animated, void (^completion)(void)) {
    @try { MTFixPopoverAnchor(self, vc); } @catch (NSException *e) {}
    ((void (*)(id, SEL, id, BOOL, id))gOrigPresent)(self, _cmd, vc, animated, completion);
}

// 构造器跑在 UIApplicationMain 之前，这时不去问 idiom；钩子本身在运行时才判断是不是 iPad
__attribute__((constructor)) static void MTiPadCompatInstall(void) {
    Method m = class_getInstanceMethod([UIViewController class], @selector(presentViewController:animated:completion:));
    if (m) gOrigPresent = method_setImplementation(m, (IMP)MTPresentHook);

    // 每个变成 key 的窗口（主窗口、引导窗口、弹窗窗口……）都挂一个触摸记录器
    [[NSNotificationCenter defaultCenter] addObserverForName:UIWindowDidBecomeKeyNotification object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *n) {
        if (UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPad) return;
        MTInstallRecorderOnWindow(n.object);
    }];
}
