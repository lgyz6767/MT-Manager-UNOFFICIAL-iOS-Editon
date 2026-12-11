//
//  MTTutorial.h
//  MT 管理器 — 引导教程引擎
//
//  三步走：autoTutorialID 决定开屏要不要自动弹；presentChooserFrom 是「使用教程」三选一；
//  start:host: 真正跑一遍。宿主只需要提供两个能力：
//    1) 某个「锚点」在屏幕上的位置（用来挖洞高亮）
//    2) 执行一个动作（开侧栏 / 关侧栏 / 进 iCloud 目录…）
//

#import <UIKit/UIKit.h>

@protocol MTTutorialHost <NSObject>
/// 锚点在 window 坐标系里的矩形；找不到返回 CGRectNull（那一帧就不挖洞，整屏压暗）
- (CGRect)mtTutorialRectForAnchor:(NSString *)anchor;
@optional
/// 进某一步之前让宿主准备界面：openSidebar / closeSidebar / goICloud / goRoot / openMarket
- (void)mtTutorialPerform:(NSString *)action;
@end

@interface MTTutorial : NSObject

+ (BOOL)isRunning;

/// 开屏自动教程：返回教程 ID（newbie / upgrade_112），不需要弹则 nil
+ (NSString *)autoTutorialID;
/// 自动教程弹过一次就记账（newbie → welcome_done，upgrade_112 → upgrade112_done）
+ (void)markAutoShown:(NSString *)tid;
/// 记录本机已见过的版本号，供下次判断「从 1.0 升级到 1.2」
+ (void)noteLaunchedVersion;

/// 「使用教程」入口：三选一
+ (void)presentChooserFrom:(UIViewController *)vc host:(id<MTTutorialHost>)host;
+ (void)start:(NSString *)tid host:(id<MTTutorialHost>)host;

@end