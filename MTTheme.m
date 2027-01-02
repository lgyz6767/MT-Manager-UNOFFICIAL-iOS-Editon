#import "MTTheme.h"

@implementation MTTheme

static MTThemeMode _mode = MTThemeModeMTBlack;   // 默认主题：MT 黑

+ (void)setMode:(MTThemeMode)mode { _mode = mode; }
+ (BOOL)systemDark {
#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 130000
    if (@available(iOS 13.0, *)) {
        return UITraitCollection.currentTraitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    }
#endif
    return YES;
}
+ (MTThemeMode)mode {
    if (_mode == MTThemeModeBlue) return [self systemDark] ? MTThemeModeMT : MTThemeModeLight;   // 跟随系统
    return _mode;
}
+ (MTThemeMode)rawMode { return _mode; }

+ (UIColor *)c:(float)r g:(float)g b:(float)b a:(float)a {
    return [UIColor colorWithRed:r green:g blue:b alpha:a];
}

// MT 黑预设：用户导出的自定义配色固化进默认主题，不依赖 NSUserDefaults
static NSDictionary *MTMTBlackPreset(void) {
    static NSDictionary *d;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        d = @{@"bottomBar":  @[@(0.16862745f), @(0.16862745f), @(0.16862745f), @1.0f],   // #2B2B2B
              @"folderIcon": @[@(0.09803921f), @(0.09803921f), @(0.09803921f), @1.0f],   // #191919
              @"topBarText": @[@(1.0f), @(1.0f), @(1.0f), @1.0f]};
    });
    return d;
}

+ (UIColor *)custom:(NSString *)key {
    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"mt_theme_custom_enabled"]) {
        NSDictionary *d = [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"mt_theme_custom"];
        NSArray *v = d[key];
        if (v.count == 4) {
            return [self c:[v[0] floatValue] g:[v[1] floatValue] b:[v[2] floatValue] a:[v[3] floatValue]];
        }
    }
    if ([self mode] == MTThemeModeMTBlack) {
        NSArray *v = MTMTBlackPreset()[key];
        if (v.count == 4) {
            return [self c:[v[0] floatValue] g:[v[1] floatValue] b:[v[2] floatValue] a:[v[3] floatValue]];
        }
    }
    return nil;
}


+ (UIColor *)bg {
    UIColor *cc = [self custom:@"bg"];
    if (cc) return cc;
    switch ([self mode]) {
        case MTThemeModeGlass: return [self c:0.96 g:0.97 b:0.98 a:0.62];  // 半透明浅色
        case MTThemeModeLight: return [self c:0.933 g:0.933 b:0.945 a:1.0]; // #EEEEF1 浅灰页底
        case MTThemeModeMT:
        case MTThemeModeMTBlack: return [self c:0.118 g:0.118 b:0.118 a:1.0]; // #1E1E1E
        default:               return [self c:0.070 g:0.078 b:0.094 a:1.0]; // #12141B
    }
}
+ (UIColor *)panel {
    UIColor *cc = [self custom:@"panel"];
    if (cc) return cc;
    switch ([self mode]) {
        case MTThemeModeGlass: return [self c:1.0 g:1.0 b:1.0 a:0.0];      // 透明（露出模糊层）
        case MTThemeModeLight: return [self c:1.0 g:1.0 b:1.0 a:1.0];       // 纯白卡片
        case MTThemeModeMT:
        case MTThemeModeMTBlack: return [self c:0.149 g:0.149 b:0.149 a:1.0]; // #262626
        default:               return [self c:0.086 g:0.094 b:0.114 a:1.0]; // #16181D
    }
}
+ (UIColor *)cell {
    UIColor *cc = [self custom:@"cell"];
    if (cc) return cc;
    switch ([self mode]) {
        case MTThemeModeGlass: return [self c:1.0 g:1.0 b:1.0 a:0.0];      // 透明
        case MTThemeModeLight: return [self c:1.0 g:1.0 b:1.0 a:1.0];       // 纯白卡片
        case MTThemeModeMT:
        case MTThemeModeMTBlack: return [self c:0.165 g:0.165 b:0.165 a:1.0]; // #2A2A2A
        default:               return [self c:0.110 g:0.122 b:0.149 a:1.0]; // #1C1F26
    }
}
+ (UIColor *)cellSelected {
    UIColor *cc = [self custom:@"cellSelected"];
    if (cc) return cc;
    switch ([self mode]) {
        case MTThemeModeLight: return [self c:0.831 g:0.910 b:1.0 a:1.0]; // #D4E8FF 官方浅蓝选中
        case MTThemeModeMT:
        case MTThemeModeMTBlack: return [self c:0.220 g:0.220 b:0.220 a:1.0];
        default:               return [self c:0.180 g:0.220 b:0.290 a:1.0];
    }
}
+ (UIColor *)separator {
    UIColor *cc = [self custom:@"separator"];
    if (cc) return cc;
    switch ([self mode]) {
        case MTThemeModeLight: return [self c:0.0 g:0.0 b:0.0 a:0.12];
        case MTThemeModeMT:
        case MTThemeModeMTBlack: return [self c:0.320 g:0.320 b:0.320 a:0.55]; // 半透明分割线
        default:               return [self c:0.200 g:0.220 b:0.260 a:0.35];
    }
}
+ (UIColor *)text {
    UIColor *cc = [self custom:@"text"];
    if (cc) return cc;
    switch ([self mode]) {
        case MTThemeModeLight: return [self c:0.110 g:0.110 b:0.118 a:1.0]; // #1C1C1E
        case MTThemeModeMT:
        case MTThemeModeMTBlack: return [self c:1.0 g:1.0 b:1.0 a:1.0]; // 纯白
        default:               return [self c:0.902 g:0.910 b:0.922 a:1.0]; // #E6E8EB
    }
}
+ (UIColor *)textDim {
    UIColor *cc = [self custom:@"textDim"];
    if (cc) return cc;
    switch ([self mode]) {
        case MTThemeModeLight: return [self c:0.557 g:0.557 b:0.576 a:1.0]; // #8E8E93
        case MTThemeModeMT:
        case MTThemeModeMTBlack: return [self c:0.62 g:0.62 b:0.62 a:1.0]; // #9E9E9E
        default:               return [self c:0.560 g:0.590 b:0.640 a:1.0];
    }
}
+ (UIColor *)accent {
    UIColor *cc = [self custom:@"accent"];
    if (cc) return cc;
    switch ([self mode]) {
        case MTThemeModeLight: return [self c:0.122 g:0.435 b:0.922 a:1.0]; // #1F6FEB
        case MTThemeModeMT:
        case MTThemeModeMTBlack: return [self c:1.0 g:1.0 b:1.0 a:1.0]; // 纯白 accent
        default:               return [self c:0.300 g:0.620 b:0.910 a:1.0]; // #4C9EE8
    }
}
+ (UIColor *)accentDim {
    UIColor *cc = [self custom:@"accentDim"];
    if (cc) return cc;
    switch ([self mode]) {
        case MTThemeModeLight: return [self c:0.878 g:0.925 b:0.996 a:1.0]; // 浅蓝底
        case MTThemeModeMT:
        case MTThemeModeMTBlack: return [self c:0.35 g:0.35 b:0.35 a:1.0]; // 中缝色
        default:               return [self c:0.180 g:0.400 b:0.620 a:1.0];
    }
}
+ (UIColor *)danger {
    UIColor *cc = [self custom:@"danger"];
    if (cc) return cc;
    return [self c:0.910 g:0.380 b:0.360 a:1.0];
}
+ (UIColor *)fabColor {   // MT 品牌红 #EE2222，四套主题统一（Phase2 FAB 控件用，本阶段仅定义色值 A8）
    return [self c:0.933 g:0.133 b:0.133 a:1.0];
}
+ (CGFloat)panelRadius {
    NSNumber *n = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_corner_radius"];
    CGFloat r = n ? [n floatValue] : 10.0;
    return MAX(0, MIN(24, r));
}

+ (UIColor *)listDividerColor {   // 文件列表行底 1px 细分割线：MT=#303030；其他主题沿用各自 separator (A5)
    UIColor *cc = [self custom:@"listDivider"];
    if (cc) return cc;
    if ([self mode] == MTThemeModeMT || [self mode] == MTThemeModeMTBlack) return [self c:0.188 g:0.188 b:0.188 a:1.0]; // #303030
    if ([self mode] == MTThemeModeLight) return [self c:0.898 g:0.898 b:0.910 a:1.0]; // #E5E5E8 全宽细线
    return [self separator];
}
+ (UIColor *)syncDimColor {   // 同步主文件夹图标：非同步方向箭头（自定义主题可调）
    UIColor *cc = [self custom:@"syncDim"];
    if (cc) return cc;
    if ([self mode] == MTThemeModeLight) return [self c:0.72 g:0.72 b:0.74 a:1.0];
    return [self c:0.45 g:0.45 b:0.45 a:1.0];
}
// 浮层卡片（侧栏账号面板一类自绘弹层）：深色主题是深灰卡，浅色主题是白卡
+ (UIColor *)sheetCard {
    UIColor *cc = [self custom:@"sheetCard"];
    if (cc) return cc;
    switch ([self mode]) {
        case MTThemeModeGlass:   return [self c:1.0 g:1.0 b:1.0 a:0.55];
        case MTThemeModeLight:   return [self c:1.0 g:1.0 b:1.0 a:1.0];
        default:                 return [self c:0.165 g:0.165 b:0.165 a:1.0];   // #2A2A2A
    }
}
+ (UIColor *)sheetText {
    UIColor *cc = [self custom:@"sheetText"];
    if (cc) return cc;
    return [self mode] == MTThemeModeLight ? [self c:0.110 g:0.110 b:0.118 a:1.0] : [self c:0.92 g:0.92 b:0.92 a:1.0];
}
+ (UIColor *)sheetIcon {
    UIColor *cc = [self custom:@"sheetIcon"];
    if (cc) return cc;
    return [self mode] == MTThemeModeLight ? [self c:0.243 g:0.243 b:0.255 a:1.0] : [self c:0.88 g:0.88 b:0.88 a:1.0];
}
+ (UIColor *)sheetChevron {
    UIColor *cc = [self custom:@"sheetChevron"];
    if (cc) return cc;
    return [self mode] == MTThemeModeLight ? [self c:0.76 g:0.76 b:0.78 a:1.0] : [self c:0.52 g:0.52 b:0.52 a:1.0];
}
+ (UIColor *)sheetSeparator {
    UIColor *cc = [self custom:@"sheetSeparator"];
    if (cc) return cc;
    return [self mode] == MTThemeModeLight ? [self c:0.0 g:0.0 b:0.0 a:0.08] : [self c:1.0 g:1.0 b:1.0 a:0.08];
}

+ (UIColor *)sidebarTopColor {   // 侧栏顶部栏：默认 30,30,30 (#1E1E1E)，自定义主题可单独覆盖
    UIColor *cc = [self custom:@"sidebarTop"];
    if (cc) return cc;
    return [self c:30.0/255.0 g:30.0/255.0 b:30.0/255.0 a:1.0];
}
+ (UIColor *)folderIconColor {
    UIColor *cc = [self custom:@"folderIcon"];
    if (cc) return cc;
    if ([self mode] == MTThemeModeMT || [self mode] == MTThemeModeMTBlack) return [self c:0.039 g:0.039 b:0.039 a:1.0]; // #0A0A0A
    if ([self mode] == MTThemeModeLight) return [self c:0.243 g:0.243 b:0.255 a:1.0]; // #3E3E41 官方深灰文件夹底
    return [self c:0.145 g:0.145 b:0.145 a:1.0]; // #252525 黑色圆角方底
}
+ (UIColor *)fileIconColor {
    UIColor *cc = [self custom:@"fileIcon"];
    if (cc) return cc;
    if ([self mode] == MTThemeModeLight) return [self c:0.678 g:0.678 b:0.702 a:1.0]; // #ADADB3 浅色下文件灰底
    return [self c:0.620 g:0.620 b:0.620 a:1.0]; // #9E9E9E 灰色圆角方底
}
+ (UIColor *)folderGlyphColor {
    return [self iconGlyphColor];
}
+ (UIColor *)iconGlyphColor {
    UIColor *cc = [self custom:@"glyph"];
    if (cc) return cc;
    return [self c:1.0 g:1.0 b:1.0 a:1.0];       // 白色填充图标
}
+ (UIColor *)topBarColor {
    UIColor *cc = [self custom:@"topBar"];
    if (cc) return cc;
    // MT 原版：浅色主题顶栏/底栏是深色（黑），深色主题同背景
    switch ([self mode]) {
        case MTThemeModeLight:
            return [self c:0.169 g:0.169 b:0.169 a:1.0]; // #2B2B2B 官方深灰顶栏
        case MTThemeModeGlass:
            return [self c:0.075 g:0.075 b:0.078 a:1.0]; // #131314 近黑
        case MTThemeModeMT:
        case MTThemeModeMTBlack:
            return [self c:0.118 g:0.118 b:0.118 a:1.0]; // 同 bg #1E1E1E
        default:
            return [self c:0.118 g:0.125 b:0.145 a:1.0]; // 蓝色主题深底
    }
}
+ (UIColor *)bottomBarColor {
    UIColor *cc = [self custom:@"bottomBar"];
    if (cc) return cc;
    if ([self mode] == MTThemeModeLight) return [self c:1.0 g:1.0 b:1.0 a:1.0];  // 官方浅色底栏是白底
    return [self bg];
}

+ (UIColor *)bottomBarTextColor {
    UIColor *cc = [self custom:@"bottomBarText"];
    if (cc) return cc;
    return [self accent];
}

+ (UIColor *)topBarTextColor {
    UIColor *cc = [self custom:@"topBarText"];
    if (cc) return cc;
    switch ([self mode]) {
        case MTThemeModeLight:
        case MTThemeModeGlass:
        case MTThemeModeMT:
        case MTThemeModeMTBlack:
            return [self c:1.0 g:1.0 b:1.0 a:1.0];       // 黑底白字
        default:
            return [self c:0.902 g:0.910 b:0.922 a:1.0];
    }
}
+ (CGFloat)shadowStrength {   // 兼容旧键：旧强度并入深度
    NSNumber *v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_shadow_depth"];
    if (!v) v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_shadow_strength"];
    CGFloat d = v ? [v floatValue] : 0.32;
    return MAX(0, MIN(1, d));
}

+ (CGFloat)shadowDepth {   // 阴影深度（不透明度）
    NSNumber *v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_shadow_depth"];
    CGFloat d = v ? [v floatValue] : 0.32;
    return MAX(0, MIN(1, d));
}

+ (CGFloat)shadowBlur {   // 阴影扩散度（渐变宽度）
    NSNumber *v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_shadow_blur"];
    CGFloat d = v ? [v floatValue] : 16.0;
    return MAX(2, MIN(80, d));
}
// 全局 UI 缩放：自适应（默认，按屏宽/375）/ 自定义 DPI（320 为基准）
+ (CGFloat)uiScale {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSNumber *ad = [d objectForKey:@"mt_dpi_adaptive"];
    BOOL adaptive = ad ? [ad boolValue] : YES;   // 默认开启自适应
    if (adaptive) {
        // iPad：屏宽/375 会直接顶到 1.5 倍；iPad 的 1pt 物理尺寸本来就比 iPhone 大，按 1.0 走
        if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad) return 1.0;
        CGFloat w = [UIScreen mainScreen].bounds.size.width;
        CGFloat s = w / 375.0;
        return MAX(0.85, MIN(1.5, s));
    }
    NSNumber *cv = [d objectForKey:@"mt_dpi_custom"];
    CGFloat dpi = cv ? [cv floatValue] : 320.0;
    return MAX(0.6, MIN(1.8, dpi / 320.0));
}

+ (CGFloat)fontSize {
    NSNumber *v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_font_size"];
    CGFloat base = v ? [v floatValue] : 15;
    return MAX(10, MIN(40, base * [self uiScale]));
}
+ (CGFloat)rowHeight {
    NSNumber *v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_row_height"];
    CGFloat base = v ? [v floatValue] : 52;
    return MAX(30, MIN(140, base * [self uiScale]));
}
+ (CGFloat)iconSize {
    NSNumber *v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_icon_size"];
    CGFloat d = v ? [v floatValue] : 44.0;
    return MAX(20, MIN(110, d * [self uiScale]));
}
+ (CGFloat)titleOffset {
    NSNumber *v = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_title_offset"];
    return v ? MAX(-80, MIN(80, [v floatValue])) : 0;
}
+ (BOOL)shareLogEnabled {
    // 日志开关以文件存在与否为准（分享扩展进程读不到主 app 的 NSUserDefaults）
    return [[NSFileManager defaultManager] fileExistsAtPath:@"/var/mobile/Documents/MTFile/.sharelog"];
}
+ (BOOL)isGlass { return [self mode] == MTThemeModeGlass; }

@end
