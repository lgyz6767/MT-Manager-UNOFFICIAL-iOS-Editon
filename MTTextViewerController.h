#import <UIKit/UIKit.h>

@interface MTTextViewerController : UIViewController
// 从压缩包内打开时：保存会把内容写回压缩包（先弹确认）
@property (nonatomic, copy) NSString *virtualZipPath;
@property (nonatomic, copy) NSString *virtualInnerPath;
// 写回成功后的回调（用于刷新压缩包列表）
@property (nonatomic, copy) void (^onVirtualSave)(void);
- (instancetype)initWithPath:(NSString *)path;
- (instancetype)initWithPath:(NSString *)path forceHex:(BOOL)forceHex;
@end
