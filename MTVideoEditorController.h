#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>

// 视频编辑器：预览 / 裁剪区间 / 旋转 / 导出。
// 内置实现（AVFoundation），不依赖第三方库，iOS 15/16 都能编译。
@interface MTVideoEditorController : UIViewController
- (instancetype)initWithPath:(NSString *)path;
@end
