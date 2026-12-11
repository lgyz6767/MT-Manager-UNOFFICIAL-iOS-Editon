#import <Foundation/Foundation.h>

// 长按振动：强度由设置 mt_haptic_long 决定（0 = 关闭，0.1~1.0 自定义）
void MTHapticLongPress(void);
// 轻触反馈（按钮/成功提示用，固定轻）
void MTHapticTick(void);
