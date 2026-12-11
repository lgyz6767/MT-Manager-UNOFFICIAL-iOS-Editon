#import <UIKit/UIKit.h>

// 宿主扩展协议（与 MTFile v2 一致，拷一份即可，不依赖宿主头文件）
@protocol MTExtV2Extension <NSObject>
- (UIViewController *)mt_makePageForItem:(NSString *)itemID context:(NSDictionary *)ctx;
@optional
- (UIViewController *)mt_makeEditorForPath:(NSString *)path;
@end
