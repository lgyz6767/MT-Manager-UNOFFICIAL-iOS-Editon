#import "MTM3Controls.h"

// 进程启动时装一次：所有 App 的 UISwitch / UISlider / UIAlertController 都换成 Material 3 外观。
// 内部每处绘制都先查开关，关闭时不改动任何像素。
%ctor {
    @autoreleasepool {
        MTM3Install();
    }
}
