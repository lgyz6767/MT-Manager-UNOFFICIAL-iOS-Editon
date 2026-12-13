#import <UIKit/UIKit.h>

// 用 CoreGraphics 做亮度/饱和度调整，彻底不碰 CoreImage。
//
// 背景：iPad12,1 / iOS 18.1.1 这类环境里 CoreImage 整个坏掉——连塞了
// kCIContextUseSoftwareRenderer 的 CIContext 都会在 CI::GLContext 里空指针崩，
// 所以图片查看器的亮度滑块、图标编辑器的调节只要走 CIFilter 就是必崩。
// 这里改用 CGContext 的混合模式近似，观感够用，且不可能触发 CoreImage。
FOUNDATION_EXPORT UIImage *MTAdjustImage(UIImage *img, CGFloat brightness, CGFloat saturation);