#import <UIKit/UIKit.h>

// 顶栏 / 底栏图标“二次缩放”：在原有图标尺寸（mt_toolbar_icon_size）之上再叠一层比例。
// 注意：缩放必须绕图标自身中心，不能绕左上角——所以这里显式把 imageView 的
// anchorPoint 钉成 (0.5,0.5)，并在改动前保存 center，避免图标整体向左上偏移。
CGFloat MTToolbarIconScale(void);
void MTApplyToolbarIconScale(UIButton *button);
