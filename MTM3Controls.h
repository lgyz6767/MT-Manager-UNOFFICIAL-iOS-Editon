#import <UIKit/UIKit.h>

// 「使用安卓 Material 3 控件」开关（NSUserDefaults: mt_m3_controls）
// 打开后：UISwitch / UISlider / 无输入框的 UIAlertController 全部换成本工程自绘的 M3 样式，
// 控制体仍是原生实例（只隐藏原生外观），所以调用方 API、target-action、KVC 全部不变。

BOOL MTM3Enabled(void);
// 安装 hook（进程内只需一次；启动和开关打开时都调一下，幂等）
void MTM3Install(void);
// 开关变化后刷新已经上屏的控件
void MTM3RefreshAll(void);
