#import <UIKit/UIKit.h>

// 崩溃日志（越狱/IPA 通用）。装信号 handler，写 /var/mobile/Documents/MTFile/crash.log
void MTCrashLogInstall(void);
void MTCrashLogRecordException(NSException *ex);
NSString *MTCrashLogPath(void);
NSString *MTCrashLogContents(void);
void MTCrashLogClear(void);
