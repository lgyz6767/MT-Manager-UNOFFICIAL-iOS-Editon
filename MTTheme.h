#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, MTThemeMode) {
    MTThemeModeBlue  = 0,   // 跟随系统深浅色（原蓝色主题位；兼容旧存储值）
    MTThemeModeMT    = 1,   // MT 黑色主题
    MTThemeModeLight = 2,   // 浅色主题（MT 默认白底）
    MTThemeModeGlass = 3,   // 液态玻璃（毛玻璃）
    MTThemeModeMTBlack = 4, // MT 黑（默认主题：MT 黑套调过的底栏 #2B2B2B / 文件夹图标 #191919）
};

@interface MTTheme : NSObject
+ (void)setMode:(MTThemeMode)mode;
+ (MTThemeMode)mode;
+ (MTThemeMode)rawMode;   // 原始选择（设置页显示用）
+ (UIColor *)bg;
+ (UIColor *)panel;
+ (UIColor *)cell;
+ (UIColor *)cellSelected;
+ (UIColor *)separator;
+ (UIColor *)text;
+ (UIColor *)textDim;
+ (UIColor *)accent;
+ (UIColor *)accentDim;
+ (UIColor *)danger;
+ (UIColor *)fabColor;          // MT 品牌红 #EE2222（四主题统一，Phase2 FAB 用）
+ (UIColor *)listDividerColor;
+ (CGFloat)panelRadius;   // 面板圆角（设置项 mt_corner_radius）  // 文件列表行底细分割线（MT=#303030，其他主题沿用 separator）
+ (UIColor *)sheetCard;         // 浮层卡片底（侧栏账号面板等）
+ (UIColor *)sheetText;         // 浮层卡片主文字
+ (UIColor *)sheetIcon;         // 浮层卡片图标
+ (UIColor *)sheetChevron;      // 浮层卡片右侧箭头
+ (UIColor *)sheetSeparator;    // 浮层卡片行分隔线
+ (UIColor *)syncDimColor;      // 同步图标非同步方向箭头色（自定义）
+ (UIColor *)sidebarTopColor;   // 侧栏顶部栏色（自定义）
+ (CGFloat)uiScale;                // 全局 UI 缩放（DPI：自适应 / 自定义）
+ (UIColor *)folderIconColor;   // 文件夹图标色（浅色=MT深灰、深色=蓝）
+ (UIColor *)folderGlyphColor;  // 文件夹内部图形色（MT=浅灰）
+ (UIColor *)fileIconColor;     // 文件图标色（浅色=MT蓝灰、深色=白）
+ (UIColor *)iconGlyphColor;    // 图标内白色填充
+ (UIColor *)topBarColor;       // 顶栏/底栏背景（浅色=黑，MT 原版）
+ (UIColor *)topBarTextColor;
+ (UIColor *)bottomBarColor;
+ (UIColor *)bottomBarTextColor;   // 顶栏文字（黑底白字）
+ (CGFloat)shadowStrength;
+ (CGFloat)shadowDepth;
+ (CGFloat)shadowBlur;      // 副栏内阴影强度（设置可调）
+ (CGFloat)fontSize;            // 文件名字体大小（设置可调）
+ (CGFloat)rowHeight;           // 列表行高（设置可调）
+ (CGFloat)fontSize;            // 列表字体大小（设置可调，默认 15）
+ (CGFloat)iconSize;            // 图标大小（设置可调，默认 44）
+ (CGFloat)titleOffset;         // 标题/副标题左右偏移（设置可调，默认 0）
+ (BOOL)shareLogEnabled;        // 分享日志开关（文件标记）
+ (BOOL)isGlass;
@end
