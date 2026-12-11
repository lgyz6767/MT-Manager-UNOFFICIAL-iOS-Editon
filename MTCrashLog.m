#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "MTCrashLog.h"

// 崩溃兜底：越狱环境下的启动/调用闪退很难拿到系统日志，这里自己落一份到
// /var/mobile/Documents/MTFile/crash.log（IPA 沙盒版落到沙盒 Documents），
// 「关于 → 崩溃日志」里能直接查看并把内容发出来。

static NSString *gCrashLogPath = nil;

NSString *MTCrashLogPath(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *dir = @"/var/mobile/Documents/MTFile";
        NSFileManager *fm = NSFileManager.defaultManager;
        if (![fm isWritableFileAtPath:@"/var/mobile/Documents"] || ![fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL]) {
            dir = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject
                   stringByAppendingPathComponent:@"MTFile"];
            [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        }
        gCrashLogPath = [dir stringByAppendingPathComponent:@"crash.log"];
    });
    return gCrashLogPath;
}

static void MTAppendCrash(NSString *text) {
    if (!text.length) return;
    NSString *path = MTCrashLogPath();
    NSString *head = [NSString stringWithFormat:@"\n===== %@ =====\n", [NSDate date]];
    NSMutableData *d = [NSMutableData data];
    NSString *old = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL] ?: @"";
    // 只留最近 5 次，避免日志无限长
    if (old.length > 200000) old = [old substringFromIndex:old.length - 80000];
    [d appendData:[[head stringByAppendingString:text] dataUsingEncoding:NSUTF8StringEncoding]];
    if (old.length) [d appendData:[old dataUsingEncoding:NSUTF8StringEncoding]];
    [d writeToFile:path atomically:YES];
}

static void MTSignalHandler(int sig) {
    NSString *s = [NSString stringWithFormat:@"signal %d (%@)\n%@", sig,
                   (sig == SIGSEGV ? @"SIGSEGV" : sig == SIGABRT ? @"SIGABRT" : sig == SIGBUS ? @"SIGBUS" : @"signal"),
                   [NSThread callStackSymbols] ? [[NSThread callStackSymbols] componentsJoinedByString:@"\n"] : @""];
    MTAppendCrash(s);
    signal(sig, SIG_DFL);
    raise(sig);
}

static void MTExceptionHandler(NSException *ex) {
    // 只记录，不吞：写完后交给默认行为（进程仍会终止，但日志里有异常名与原因）
    MTAppendCrash([NSString stringWithFormat:@"NSException %@: %@\n%@\nuserInfo: %@",
                   ex.name, ex.reason,
                   ex.callStackSymbols ? [ex.callStackSymbols componentsJoinedByString:@"\n"] : @"(no stack)",
                   ex.userInfo ?: @{}]);
}

void MTCrashLogInstall(void) {
    // 未捕获的 OC 异常：之前只有信号 handler，SIGABRT 的日志里看不到异常原因，
    // 这轮 iCloud 崩溃就是这种情况（异常从 dispatch block 抛出 → 直接 abort）。
    NSSetUncaughtExceptionHandler(&MTExceptionHandler);
    NSArray *sigs = @[@(SIGSEGV), @(SIGABRT), @(SIGBUS), @(SIGILL), @(SIGFPE), @(SIGTRAP)];
    for (NSNumber *n in sigs) signal(n.intValue, MTSignalHandler);
    // Objective-C 异常：重装一个 root handler 太重，直接在 AppDelegate 里 try 启动流程即可
}

void MTCrashLogRecordException(NSException *ex) {
    if (!ex) return;
    MTAppendCrash([NSString stringWithFormat:@"%@: %@\n%@\n%@",
                   ex.name, ex.reason,
                   ex.callStackSymbols ? [ex.callStackSymbols componentsJoinedByString:@"\n"] : @"",
                   ex.userInfo ?: @{}]);
}

NSString *MTCrashLogContents(void) {
    return [NSString stringWithContentsOfFile:MTCrashLogPath() encoding:NSUTF8StringEncoding error:NULL] ?: @"还没有记录到崩溃。";
}

void MTCrashLogClear(void) {
    [[NSFileManager defaultManager] removeItemAtPath:MTCrashLogPath() error:NULL];
}
