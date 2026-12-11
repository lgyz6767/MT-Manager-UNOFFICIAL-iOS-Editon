#import <UIKit/UIKit.h>
#import "MTFileItem.h"

// 安卓 MT「打开方式」里的那排内置功能：Xml / Dex / Arsc / Apk 信息 / Apks /
// Linux 脚本 / 查看字体 / 导入签名 / 插件信息 / 网页功能 / Svg 功能 / 点九编辑
@interface MTApkTools : NSObject

// kind 取值：xml、dex、arsc、apkinfo、apks、linuxscript、font、signature、plugin、web、svg、dot9
+ (void)runKind:(NSString *)kind item:(MTFileItem *)item host:(UIViewController *)host;

@end
