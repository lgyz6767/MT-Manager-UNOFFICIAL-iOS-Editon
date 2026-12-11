#import <UIKit/UIKit.h>

// .deb 快捷编辑面板：包描述 / 插件图标 / 包名 / 插件名，并可终端安装或推送到 Sileo
@interface MTDebEditorController : UIViewController
- (instancetype)initWithDebPath:(NSString *)path;
// 安装/推送完成后回调（用于刷新列表或提示）
@property (nonatomic, copy) void (^onFinished)(void);
@end
