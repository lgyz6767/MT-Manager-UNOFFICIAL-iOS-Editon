#import <UIKit/UIKit.h>

@interface MTMaterialRipple : NSObject
// style: 0=圆角矩形（底栏/侧栏） 1=圆形（顶栏图标按钮） 2=方形直角（安卓菜单/弹窗按钮）
+ (void)enableOnButton:(UIButton *)button style:(NSInteger)style;
@end

// 底栏专用：按压从按钮中心展开一个大圆，圆本身比键位大，
// 超出底栏上下边界的那部分由底栏裁剪掉（安卓 MT 就是这样）。
@interface MTBandPress : NSObject
+ (void)attachToButton:(UIButton *)button;
@end
