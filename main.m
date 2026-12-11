#import <UIKit/UIKit.h>
#include <string.h>
#import "MTLanguage.h"
#import "MTCrashLog.h"

int main(int argc, char *argv[]) {
    // 宿主进程探测：MTExtProcessAvailable 会带这个参数把自己再跑一次，见到就直接退出，
    // 不进 UIKit，也不写崩溃日志。
    for (int i = 1; i < argc; i++) {
        if (argv[i] && strcmp(argv[i], "-MTExtSpawnProbe") == 0) return 0;
    }
    @autoreleasepool {
        MTCrashLogInstall();
        MTLanguageInstall();
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(NSClassFromString(@"AppDelegate")));
    }
}
