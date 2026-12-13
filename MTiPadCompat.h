#import <UIKit/UIKit.h>

// 给“在 viewDidLoad 里按当时宽度写死 frame”的页面补 autoresizing：
//   横跨左右边缘 / 跨过中线的 → 随宽度伸缩；整体在右半边的 → 贴右；居中的 → 保持居中。
// vertical = YES 时竖直方向同理（底部栏贴底、整高内容随高度伸缩）。
// 已经设过 autoresizingMask 的视图不动；会递归进普通 UIView / UIScrollView 容器，
// 不碰系统控件内部。用于 iPad 转屏、Stage Manager 改窗口大小、page sheet 变窄。
FOUNDATION_EXPORT void MTAutoresizeForResize(UIView *container, BOOL vertical);
