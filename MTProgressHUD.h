#import <UIKit/UIKit.h>

// 通用屏幕中间进度 HUD（解压 / IPA 提取 / 重打包复用，独立于压缩任务）
@interface MTProgressHUD : NSObject
+ (instancetype)shared;

- (void)showWithTitle:(NSString *)title;
// 按条目计数更新
- (void)updateDone:(NSUInteger)done total:(NSUInteger)total detail:(NSString *)detail;
// 按 0~1 比例更新（无条目总数时）
- (void)updateFraction:(CGFloat)fraction detail:(NSString *)detail;
- (void)hide;
@end
