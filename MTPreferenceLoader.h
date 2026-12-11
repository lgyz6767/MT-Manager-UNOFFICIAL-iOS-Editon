#import <UIKit/UIKit.h>

// PreferenceLoader 模拟器：扫描越狱机上已安装的 tweak 偏好 bundle（Root.plist），
// 把 PSGroupSpecifier / PSSwitchSpecifier / PSSliderSpecifier / PSListSpecifier …
// 映射成 MTFile 自己的控件，并按组件（bundle）→设置分组（group）挂到侧栏。

@interface MTPSection : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *footer;
@property (nonatomic, copy) NSString *ident;
@property (nonatomic, strong) NSArray<NSDictionary *> *rows;
@end

@interface MTPBundleInfo : NSObject
@property (nonatomic, copy) NSString *bundleID;
@property (nonatomic, copy) NSString *label;
@property (nonatomic, copy) NSString *domain;      // 实际写入的 NSUserDefaults suite
@property (nonatomic, copy) NSString *path;        // 偏好 bundle 路径
@property (nonatomic, copy) NSString *rootPlist;   // 入口 plist 文件名
@property (nonatomic, strong) NSArray<MTPSection *> *sections;
@property (nonatomic, copy) NSString *source;      // 扫描来源，排查用
@end

@interface MTPreferenceLoader : NSObject
+ (NSArray<MTPBundleInfo *> *)bundles;                 // 只读已安装的
+ (NSArray<NSDictionary *> *)sidebarGroups;            // [{title, items:[{title,id,icon,bundle}]}]
+ (UIViewController *)pageForBundle:(NSString *)bundleID section:(NSString *)ident;
+ (NSString *)diagnose;                                // 扫描路径 / 数量
@end

@interface MTPreferencePageController : UIViewController
- (instancetype)initWithBundle:(MTPBundleInfo *)info section:(NSString *)ident;
- (instancetype)initWithBundlePath:(NSString *)bundlePath plist:(NSString *)plist title:(NSString *)title domain:(NSString *)domain;
@end
