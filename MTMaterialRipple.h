#import <UIKit/UIKit.h>

@interface MTMaterialRipple : NSObject
// style: 0=圆角矩形（底栏/侧栏） 1=圆形（顶栏图标按钮） 2=方形直角（安卓菜单/弹窗按钮）
+ (void)enableOnButton:(UIButton *)button style:(NSInteger)style;
@end
