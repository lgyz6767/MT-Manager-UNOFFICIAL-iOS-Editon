// 低版本部署目标（iOS 12）下，编译器会把 @available / __builtin_available 编译成
// 对 compiler-rt 里 ___isOSVersionAtLeast 的调用；部分 Theos 工具链没有带这个函数，
// 链接会报 undefined symbol。这里补一份弱符号实现：工具链自带时不会冲突。
#import <Foundation/Foundation.h>
#import <stdint.h>

__attribute__((weak)) int32_t __isOSVersionAtLeast(int32_t major, int32_t minor, int32_t patch) {
    NSOperatingSystemVersion v;
    v.majorVersion = major;
    v.minorVersion = minor;
    v.patchVersion = patch;
    return [[NSProcessInfo processInfo] isOperatingSystemAtLeastVersion:v] ? 1 : 0;
}

__attribute__((weak)) int32_t __isPlatformVersionAtLeast(uint32_t platform, int32_t major, int32_t minor, int32_t patch) {
    // 只有 iOS 平台需要关心，其余平台按不满足处理
    if (platform != 2) return 0;
    NSOperatingSystemVersion v;
    v.majorVersion = major;
    v.minorVersion = minor;
    v.patchVersion = patch;
    return [[NSProcessInfo processInfo] isOperatingSystemAtLeastVersion:v] ? 1 : 0;
}