#import "MTCompat.h"
#import <objc/runtime.h>

// iOS 12 及更早（含 iOS 6）的运行时兜底：
// 把 iOS 13+ 才有的“外观/取色/取图”类方法补成降级实现，避免 unrecognized selector 崩溃。
// 只在原类确实没有该方法时补，现代系统上完全不动。

#define MTSHIM(TYPE, NAME, BODY) \
    static TYPE MTShim_##NAME(id self_, SEL _cmd) { (void)self_; (void)_cmd; BODY }

MTSHIM(UIImage *, imgNil, { return nil; })
MTSHIM(UIImage *, imgCfgNil, { return nil; })

static UIFont *MTShim_mono(id s, SEL c, CGFloat size, CGFloat weight) {
    (void)s; (void)c; (void)weight;
    UIFont *f = [UIFont fontWithName:@"Courier" size:size];
    return f ?: [UIFont systemFontOfSize:size];
}

static UIColor *MTC(UIColor *c) { return c; }

static UIColor *MTShim_colorWhite11(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithWhite:0.11 alpha:1]; }
static UIColor *MTShim_colorWhite16(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithWhite:0.16 alpha:1]; }
static UIColor *MTShim_colorWhite20(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithWhite:0.20 alpha:1]; }
static UIColor *MTShim_colorWhite22(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithWhite:0.22 alpha:1]; }
static UIColor *MTShim_colorWhite28(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithWhite:0.28 alpha:1]; }
static UIColor *MTShim_colorWhite35(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithWhite:0.35 alpha:1]; }
static UIColor *MTShim_colorWhite45(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithWhite:0.45 alpha:1]; }
static UIColor *MTShim_colorWhite55(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithWhite:0.55 alpha:1]; }
static UIColor *MTShim_colorWhite90(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithWhite:0.90 alpha:1]; }
static UIColor *MTShim_colorWhite100(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithWhite:1.0 alpha:1]; }
static UIColor *MTShim_colorFill(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithWhite:1.0 alpha:0.14]; }
static UIColor *MTShim_colorSep(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithWhite:1.0 alpha:0.22]; }
static UIColor *MTShim_red(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithRed:1.00 green:0.27 blue:0.23 alpha:1]; }
static UIColor *MTShim_green(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithRed:0.20 green:0.78 blue:0.35 alpha:1]; }
static UIColor *MTShim_blue(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithRed:0.04 green:0.52 blue:1.00 alpha:1]; }
static UIColor *MTShim_orange(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithRed:1.00 green:0.58 blue:0.00 alpha:1]; }
static UIColor *MTShim_yellow(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithRed:1.00 green:0.80 blue:0.00 alpha:1]; }
static UIColor *MTShim_teal(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithRed:0.19 green:0.69 blue:0.78 alpha:1]; }
static UIColor *MTShim_purple(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithRed:0.69 green:0.32 blue:0.87 alpha:1]; }
static UIColor *MTShim_pink(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithRed:1.00 green:0.18 blue:0.33 alpha:1]; }
static UIColor *MTShim_indigo(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithRed:0.35 green:0.34 blue:0.84 alpha:1]; }
static UIColor *MTShim_mint(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithRed:0.00 green:0.78 blue:0.75 alpha:1]; }
static UIColor *MTShim_brown(id s, SEL c) { (void)s; (void)c; return [UIColor colorWithRed:0.64 green:0.52 blue:0.37 alpha:1]; }

static NSInteger MTShim_style(id s, SEL c) { (void)s; (void)c; return 2; }
static void MTShim_setStyle(id s, SEL c, NSInteger v) { (void)s; (void)c; (void)v; }
static NSInteger MTShim_traitStyle(id s, SEL c) { (void)s; (void)c; return 2; }
static NSArray *MTShim_emptyArray(id s, SEL c) { (void)s; (void)c; return @[]; }
static id MTShim_nilObject(id s, SEL c) { (void)s; (void)c; return nil; }
static void MTShim_setCornerCurve(id s, SEL c, id v) { (void)s; (void)c; (void)v; }
static id MTShim_getCornerCurve(id s, SEL c) { (void)s; (void)c; return @"circular"; }

static void MTAdd(Class cls, SEL sel, IMP imp, const char *types) {
    if (!cls || !sel) return;
    if ([cls instancesRespondToSelector:sel]) return;
    class_addMethod(cls, sel, imp, types);
}
static void MTAddMeta(Class cls, SEL sel, IMP imp, const char *types) {
    if (!cls || !sel) return;
    if ([cls respondsToSelector:sel]) return;
    class_addMethod(object_getClass(cls), sel, imp, types);
}


// 编译器内置的 @available 运行时（compiler-rt 的 ___isPlatformVersionAtLeast）。
// 本工具链没带 iOS 的 libclang_rt，而我们把部署目标降到 12.0 后 @available 会真的生成调用，
// 这里补一个等价实现：platform 1 = iOS。
int __isPlatformVersionAtLeast(unsigned int platform, unsigned int major,
                               unsigned int minor, unsigned int subminor) {
    if (platform != 1) return 1;   // 非 iOS 平台不参与判断，按“满足”处理
    NSOperatingSystemVersion v = [[NSProcessInfo processInfo] operatingSystemVersion];
    if ((unsigned long)v.majorVersion != major) return (unsigned long)v.majorVersion > major;
    if ((unsigned long)v.minorVersion != minor) return (unsigned long)v.minorVersion > minor;
    return (unsigned long)v.patchVersion >= subminor;
}

@interface MTLegacyShim : NSObject
@end

@implementation MTLegacyShim

+ (void)load {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // —— 图标：iOS 13 之前没有 SF Symbols，返回 nil（按钮只剩文字，不崩）——
        MTAddMeta([UIImage class], @selector(systemImageNamed:), (IMP)MTShim_imgNil, "@@:@");
        MTAddMeta([UIImage class], @selector(systemImageNamed:withConfiguration:), (IMP)MTShim_imgCfgNil, "@@:@@");

        // —— 等宽字体：退到 Courier ——
        MTAddMeta([UIFont class], @selector(monospacedSystemFontOfSize:weight:), (IMP)MTShim_mono, "@@:dd");
        MTAddMeta([UIFont class], @selector(monospacedDigitSystemFontOfSize:weight:), (IMP)MTShim_mono, "@@:dd");

        // —— 系统语义色：按深色 UI 给近似值 ——
        struct { const char *sel; IMP imp; } colors[] = {
            {"systemBackgroundColor", (IMP)MTShim_colorWhite11},
            {"secondarySystemBackgroundColor", (IMP)MTShim_colorWhite16},
            {"tertiarySystemBackgroundColor", (IMP)MTShim_colorWhite20},
            {"systemGroupedBackgroundColor", (IMP)MTShim_colorWhite11},
            {"secondarySystemGroupedBackgroundColor", (IMP)MTShim_colorWhite16},
            {"systemLabelColor", (IMP)MTShim_colorWhite100},
            {"labelColor", (IMP)MTShim_colorWhite100},
            {"secondaryLabelColor", (IMP)MTShim_colorWhite90},
            {"tertiaryLabelColor", (IMP)MTShim_colorWhite55},
            {"systemFillColor", (IMP)MTShim_colorFill},
            {"separatorColor", (IMP)MTShim_colorSep},
            {"systemGrayColor", (IMP)MTShim_colorWhite55},
            {"systemGray2Color", (IMP)MTShim_colorWhite45},
            {"systemGray3Color", (IMP)MTShim_colorWhite35},
            {"systemGray4Color", (IMP)MTShim_colorWhite28},
            {"systemGray5Color", (IMP)MTShim_colorWhite22},
            {"systemGray6Color", (IMP)MTShim_colorWhite20},
            {"systemRedColor", (IMP)MTShim_red},
            {"systemGreenColor", (IMP)MTShim_green},
            {"systemBlueColor", (IMP)MTShim_blue},
            {"systemOrangeColor", (IMP)MTShim_orange},
            {"systemYellowColor", (IMP)MTShim_yellow},
            {"systemTealColor", (IMP)MTShim_teal},
            {"systemPurpleColor", (IMP)MTShim_purple},
            {"systemPinkColor", (IMP)MTShim_pink},
            {"systemIndigoColor", (IMP)MTShim_indigo},
            {"systemMintColor", (IMP)MTShim_mint},
            {"systemBrownColor", (IMP)MTShim_brown},
        };
        for (size_t i = 0; i < sizeof(colors) / sizeof(colors[0]); i++) {
            MTAddMeta([UIColor class], sel_registerName(colors[i].sel), colors[i].imp, "@@:");
        }
        (void)MTC;

        // —— 深色模式相关：老系统一律按深色处理，setter 空实现 ——
        MTAdd([UIWindow class], @selector(overrideUserInterfaceStyle), (IMP)MTShim_style, "q@:");
        MTAdd([UIWindow class], @selector(setOverrideUserInterfaceStyle:), (IMP)MTShim_setStyle, "v@:q");
        MTAdd([UITraitCollection class], @selector(userInterfaceStyle), (IMP)MTShim_traitStyle, "q@:");
        MTAdd([UISegmentedControl class], @selector(selectedSegmentTintColor), (IMP)MTShim_colorWhite20, "@@:");
        MTAdd([UISegmentedControl class], @selector(setSelectedSegmentTintColor:), (IMP)MTShim_setStyle, "v@:@");

        // —— 圆角曲线：老 CALayer 没有这个属性，直接忽略 ——
        MTAdd([CALayer class], @selector(cornerCurve), (IMP)MTShim_getCornerCurve, "@@:");
        MTAdd([CALayer class], @selector(setCornerCurve:), (IMP)MTShim_setCornerCurve, "v@:@");

        // —— 多场景：老系统没有 UIScene，返回空集合，调用方自然走空分支 ——
        MTAdd([UIApplication class], @selector(connectedScenes), (IMP)MTShim_emptyArray, "@@:");
        MTAdd([UIWindow class], @selector(windowScene), (IMP)MTShim_nilObject, "@@:");
    });
}

@end