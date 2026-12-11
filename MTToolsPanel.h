#import <UIKit/UIKit.h>
#import "MTFileItem.h"

// 安卓 MT 风格的「工具」面板：文件分割 / 文件合并 / 文件加密 / 文件解密 /
// 交换文件名 / 创建软链接 / 创建快捷方式 / 导出文件列表，底部「更多工具」保留原有能力
@interface MTToolsPanel : NSObject

// items 传当前窗口选中的条目（>=1）；单选时 item 为长按那个。
// done 在操作结束后调用，用于刷新列表。
+ (void)showForItem:(MTFileItem *)item
              items:(NSArray<MTFileItem *> *)items
             window:(UIWindow *)win
               done:(void (^)(void))done
             legacy:(void (^)(void))legacy;   // 点「更多工具」时回调旧动作表

@end
