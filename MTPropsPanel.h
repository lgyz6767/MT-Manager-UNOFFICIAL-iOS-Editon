#import <UIKit/UIKit.h>

// 安卓 MT 风格的「属性」弹窗：名称/目录/类型/大小/修改时间/权限/所有者/用户组/文件数/文件夹数
// 底部「更多」「关闭」；更多里可改修改时间、文件权限、所有者与用户组
@interface MTPropsPanel : NSObject

+ (void)showForPath:(NSString *)path window:(UIWindow *)win onChanged:(void (^)(NSString *path))onChanged;

@end
