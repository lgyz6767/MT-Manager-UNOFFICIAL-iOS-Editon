#import <Foundation/Foundation.h>

// 老系统兼容层（iOS 12 及更早，含 iOS 6 32 位）
// 目的：让同一份源码既能在 iOS 15/16 SDK 下编（arm64），也能在 iOS 11.4 SDK 下编 armv7 6.0；
// 同时保证 iOS 13 才有的“外观类”接口在 12/6 上不抛 unrecognized selector。

#ifdef __OBJC__
#import <UIKit/UIKit.h>
#endif

// MARK: - 编译期占位（仅老 SDK 生效）

#if __IPHONE_OS_VERSION_MAX_ALLOWED < 130000
__attribute__((weak_import)) @interface UIScene : NSObject
@property (nonatomic, readonly) NSInteger activationState;
@property (nonatomic, readonly) id coordinateSpace;
@end
__attribute__((weak_import)) @interface UIWindowScene : UIScene
@property (nonatomic, readonly) NSArray *windows;
@end
__attribute__((weak_import)) @interface UIMenu : NSObject
@end
__attribute__((weak_import)) @interface UICommand : NSObject
@end
__attribute__((weak_import)) @interface UIContextMenuInteraction : NSObject
@end
static const NSInteger UISceneActivationStateForegroundActive = 0;
static const NSInteger UISceneActivationStateBackground = 1;
#define UIUserInterfaceStyleUnspecified 0
#define UIUserInterfaceStyleLight 1
#define UIUserInterfaceStyleDark 2
#define UITableViewStyleInsetGrouped UITableViewStyleGrouped
#define UIBarButtonSystemItemClose UIBarButtonSystemItemCancel
#define UIBlurEffectStyleSystemMaterial UIBlurEffectStyleDark
#define UIBlurEffectStyleSystemThinMaterial UIBlurEffectStyleDark
#define UIBlurEffectStyleSystemUltraThinMaterial UIBlurEffectStyleDark
#define UIBlurEffectStyleSystemChromeMaterial UIBlurEffectStyleDark
static NSString *const kCACornerCurveContinuous = @"continuous";
static NSString *const kCACornerCurveCircular = @"circular";

@interface UIWindow (MTLegacyCompile)
@property (nonatomic) NSInteger overrideUserInterfaceStyle;
@end
@interface UITraitCollection (MTLegacyCompile)
@property (nonatomic, readonly) NSInteger userInterfaceStyle;
+ (instancetype)currentTraitCollection;
@end
@interface UIApplication (MTLegacyCompile)
@property (nonatomic, readonly) NSArray *connectedScenes;
@end
@interface UIWindow (MTLegacyWindowScene)
@property (nonatomic, readonly) UIWindowScene *windowScene;
@end
@interface CALayer (MTLegacyCompile)
@property (nonatomic, copy) NSString *cornerCurve;
@end
@interface UISegmentedControl (MTLegacyCompile)
@property (nonatomic, strong) UIColor *selectedSegmentTintColor;
@end
@interface UIColor (MTLegacyCompile)
+ (UIColor *)systemBackgroundColor;
+ (UIColor *)secondarySystemBackgroundColor;
+ (UIColor *)tertiarySystemBackgroundColor;
+ (UIColor *)systemGroupedBackgroundColor;
+ (UIColor *)secondarySystemGroupedBackgroundColor;
+ (UIColor *)systemLabelColor;
+ (UIColor *)secondaryLabelColor;
+ (UIColor *)tertiaryLabelColor;
+ (UIColor *)systemFillColor;
+ (UIColor *)separatorColor;
+ (UIColor *)systemGrayColor;
+ (UIColor *)systemGray2Color;
+ (UIColor *)systemGray3Color;
+ (UIColor *)systemGray4Color;
+ (UIColor *)systemGray5Color;
+ (UIColor *)systemGray6Color;
+ (UIColor *)systemRedColor;
+ (UIColor *)systemGreenColor;
+ (UIColor *)systemBlueColor;
+ (UIColor *)systemOrangeColor;
+ (UIColor *)systemYellowColor;
+ (UIColor *)systemTealColor;
+ (UIColor *)systemPurpleColor;
+ (UIColor *)systemPinkColor;
+ (UIColor *)systemIndigoColor;
+ (UIColor *)systemMintColor;
+ (UIColor *)systemBrownColor;
+ (UIColor *)labelColor;
@end
@interface UIFont (MTLegacyCompile)
+ (UIFont *)monospacedSystemFontOfSize:(CGFloat)size weight:(CGFloat)weight;
+ (UIFont *)monospacedDigitSystemFontOfSize:(CGFloat)size weight:(CGFloat)weight;
@end
@interface UIImage (MTLegacyCompile)
+ (UIImage *)systemImageNamed:(NSString *)name;
+ (UIImage *)systemImageNamed:(NSString *)name withConfiguration:(id)cfg;
@end
#endif

#if __IPHONE_OS_VERSION_MAX_ALLOWED < 140000
__attribute__((weak_import)) @interface UTType : NSObject
+ (instancetype)typeWithFilenameExtension:(NSString *)ext;
@property (nonatomic, readonly) NSString *identifier;
@end
__attribute__((weak_import)) @interface UIColorPickerViewController : UIViewController
@property (nonatomic, weak) id delegate;
@property (nonatomic, strong) UIColor *selectedColor;
@end
@protocol UIColorPickerViewControllerDelegate <NSObject>
@end
#endif

// iOS 6 没有 UIVisualEffectView，用到的地方一律走这个判断
static inline BOOL MTVisualEffectAvailable(void) {
    return ([UIVisualEffectView class] != nil);
}