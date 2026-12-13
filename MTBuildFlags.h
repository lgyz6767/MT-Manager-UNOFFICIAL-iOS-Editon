#import <Foundation/Foundation.h>

// 构建变体判定（JB_KIND 由 Makefile -DMT_JB_KIND 传入）
static inline BOOL MTIsTrollStoreBuild(void) {
#ifdef MT_JB_KIND
    return strcmp(MT_JB_KIND, "trollstore") == 0;
#else
    return NO;
#endif
}

static inline BOOL MTIsWQBuild(void) {
#ifdef MT_WQ_BUILD
    return YES;
#else
    return NO;
#endif
}

static inline BOOL MTIsHotd0gBuild(void) {
#ifdef MT_HOTDOG_BUILD
    return YES;
#else
    return NO;
#endif
}

// 设备上是否真有 dpkg：TrollStore/未越狱环境下没有，deb 安装相关入口一律隐藏
static inline BOOL MTDebInstallAvailable(void) {
    NSArray *dirs = @[@"/var/jb/usr/bin", @"/var/jb/usr/local/bin", @"/usr/bin", @"/usr/local/bin", @"/bin"];
    for (NSString *d in dirs) {
        NSString *p = [d stringByAppendingPathComponent:@"dpkg"];
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:p]) return YES;
    }
    return NO;
}
