#import <UIKit/UIKit.h>

/// iCloud 云盘根目录（与侧栏「iCloud 云盘」是同一个目录）
UIKIT_EXTERN NSString *MTICloudRootDir(void);
/// 长按菜单是否该出现「上传到 iCloud（并删除本地文件）」
/// 条件：在 iCloud 容器内 + 不是目录 + 已下载到本地（下载状态 current）
UIKIT_EXTERN BOOL MTICloudItemCanEvict(NSString *path);
/// 确认云端已有副本后释放本地副本（evict）。失败返回 NO 并回填 err
UIKIT_EXTERN BOOL MTICloudEvictLocalCopy(NSString *path, NSError **err);

// 右侧 ☁️ 徽标：空闲=云下载图标；下载中=蓝色圆环进度 + 中间百分比；
// 暂停=圆环变灰 + 中间 ▶。点击徽标即可暂停/继续。
@interface MTCloudBadgeView : UIView
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) void (^onTap)(NSString *path);
- (void)applyState:(NSInteger)state progress:(double)p;
@end

// iCloud 下载任务表：负责 start/暂停/继续、进度轮询、总大小（联网取元数据）
@interface MTCloudTask : NSObject
+ (instancetype)shared;
- (NSInteger)stateForPath:(NSString *)path;        // 0 空闲 1 下载中 2 暂停 3 失败/完成
- (double)progressForPath:(NSString *)path;
- (NSString *)sizeTextForPath:(NSString *)path;
- (NSNumber *)totalBytesForPath:(NSString *)path;
- (void)fetchSizeForPath:(NSString *)path name:(NSString *)name;    // 未下载时是系统返回的真实大小，未知返回 nil
- (void)toggleForPath:(NSString *)path name:(NSString *)name completion:(void (^)(NSString *err))completion;
- (void)forgetPath:(NSString *)path;
// 变更回调：path 有更新时在主线程调用
- (void)addObserver:(id)observer block:(void (^)(NSString *path))block;
@end
