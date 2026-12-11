#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@class MTFileItem;

@interface MTCompressCenter : NSObject
+ (instancetype)shared;

// 打开「创建压缩文件」面板
- (void)startTaskNamed:(NSString *)name format:(NSString *)format dest:(NSString *)dest level:(NSInteger)level
               password:(NSString *)password volumeMB:(NSInteger)volumeMB deleteSource:(BOOL)deleteSource
                  items:(NSArray<MTFileItem *> *)items;
- (void)refreshHUD;
- (NSArray *)allTasks;
+ (void)presentPanelFrom:(UIViewController *)vc items:(NSArray<MTFileItem *> *)items;
+ (void)presentPanelFrom:(UIViewController *)vc items:(NSArray<MTFileItem *> *)items otherDir:(NSString *)otherDir;

// 侧栏「后台任务」列表
+ (void)presentTasksFrom:(UIViewController *)vc;

// 当前是否有任务在跑（用于侧栏红点）
+ (BOOL)hasRunningTask;
@end
