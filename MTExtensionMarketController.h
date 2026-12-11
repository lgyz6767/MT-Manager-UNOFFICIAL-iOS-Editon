#import <UIKit/UIKit.h>

// 扩展市场：从 GitHub 仓库（与 Cydia 源同一个 repo）拉 ext/index.json，
// 列出可用扩展并直接下载 zip 安装。宿主只负责 UI + 下载 + 调 installZipAtPath。
@interface MTExtensionMarketController : UIViewController
@end
