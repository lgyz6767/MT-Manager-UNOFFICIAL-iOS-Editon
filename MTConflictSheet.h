//
//  MTConflictSheet.h
//  同名冲突询问：替换 / 保留两者 / 跳过，并可勾选「对所有冲突项这样处理」（Windows 式）
//

#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, MTConflictDecision) {
    MTConflictReplace = 0,   // 替换
    MTConflictRename  = 1,   // 保留两者（自动改名）
    MTConflictSkip    = 2,   // 跳过
    MTConflictCancel  = 3,   // 取消整批
    MTConflictMerge   = 4,   // 合并（两边内容都留下，文件夹专用）
};

@interface MTConflictSheet : NSObject

/// 弹出询问。applyToAll 表示用户勾了「对所有冲突项这样处理」，调用方据此把同一决策套用到后面所有冲突。
/// 必须在主线程调用；sheet 自行加到 keyWindow 上。
+ (void)askForName:(NSString *)name
           inFolder:(NSString *)folder
              isDir:(BOOL)isDir
           canMerge:(BOOL)canMerge
     remainingCount:(NSUInteger)remaining
           decision:(void (^)(MTConflictDecision decision, BOOL applyToAll))decision;

@end
