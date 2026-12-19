#import <UIKit/UIKit.h>

// 出厂内置的 AndroidBack 1.1.7（源码级移植，不依赖 substrate/ellekit）：
// 左/右缘手势 + 波浪指示器由它负责，返回动作通过 com.lgyz.mt.mtback 交回 App。
void MTAndroidBackInstall(UIWindow *appWindow);
void MTAndroidBackAttachIfNeeded(UIWindow *appWindow);
// 内置波浪/overlay 是否真的挂上了（没挂上时 App 需要自己兜底一条左缘手势）
BOOL MTAndroidBackIsAttached(void);
