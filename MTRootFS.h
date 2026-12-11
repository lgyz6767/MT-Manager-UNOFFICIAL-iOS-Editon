#import <Foundation/Foundation.h>

// 特权文件操作：优先走常驻 root 服务 mtrootd（launchd，root 身份），
// 没有服务时退回 setuid 助手 mtroothelper -fs。
// 用于修复"越狱版 App 仍以 mobile 运行、改不了 root 文件"的问题。

@interface MTRootFS : NSObject
+ (BOOL)available;                  // 有一次可用即缓存
+ (void)resetAvailabilityCache;
+ (NSString *)channel;              // @"daemon" / @"helper" / nil

+ (NSData *)readDataAtPath:(NSString *)path error:(NSError **)err;
+ (BOOL)writeData:(NSData *)data toPath:(NSString *)path error:(NSError **)err;
+ (BOOL)deleteItemAtPath:(NSString *)path error:(NSError **)err;
+ (BOOL)createDirectoryAtPath:(NSString *)path error:(NSError **)err;
+ (BOOL)renameItemAtPath:(NSString *)from toPath:(NSString *)to error:(NSError **)err;
+ (BOOL)copyItemAtPath:(NSString *)from toPath:(NSString *)to error:(NSError **)err;
+ (BOOL)chmodPath:(NSString *)path mode:(int)mode error:(NSError **)err;
+ (BOOL)chownPath:(NSString *)path uid:(int)uid gid:(int)gid error:(NSError **)err;
+ (NSArray<NSString *> *)namesInDirectory:(NSString *)path error:(NSError **)err;
@end
