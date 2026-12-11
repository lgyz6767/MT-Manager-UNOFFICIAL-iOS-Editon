#import <Foundation/Foundation.h>
#import "MTFileItem.h"

@interface MTFileStore : NSObject

+ (NSArray<MTFileItem *> *)contentsOfDirectory:(NSString *)dir error:(NSError **)err;
+ (NSString *)hexDigestOfData:(NSData *)data algorithm:(NSString *)alg;   // md5 / sha1 / sha256
+ (BOOL)downloadCloudItem:(MTFileItem *)item timeout:(NSTimeInterval)timeout error:(NSError **)err;
+ (BOOL)isDirectoryAtPath:(NSString *)path;
+ (BOOL)isReadableAtPath:(NSString *)path;
+ (BOOL)isWritableAtPath:(NSString *)path;
+ (BOOL)createDirectoryAtPath:(NSString *)path error:(NSError **)err;
+ (BOOL)deleteItemAtPath:(NSString *)path error:(NSError **)err;
+ (BOOL)isReadOnlyPath:(NSString *)path;   // 当前环境不可写（自身或父目录无写权限）
+ (BOOL)renameItemAtPath:(NSString *)path toName:(NSString *)newName error:(NSError **)err;
+ (BOOL)copyItemAtPath:(NSString *)src toPath:(NSString *)dst error:(NSError **)err;
+ (BOOL)moveItemAtPath:(NSString *)src toPath:(NSString *)dst error:(NSError **)err;
+ (NSString *)uniqueDestinationPathForSource:(NSString *)src inDirectory:(NSString *)dstDir;
+ (NSString *)stringWithFileSize:(long long)size;
+ (MTFileType)typeForPath:(NSString *)path isDirectory:(BOOL)isDir;
+ (NSComparisonResult)compareName:(MTFileItem *)a b:(MTFileItem *)b;

// 压缩包支持（依赖外部 deb：unzip / zip / unrar，filza 同思路）
+ (BOOL)isArchivePath:(NSString *)path;
+ (NSArray<NSString *> *)archiveListingAtPath:(NSString *)path error:(NSError **)err;
+ (BOOL)extractArchiveAtPath:(NSString *)path toDirectory:(NSString *)dir error:(NSError **)err;
+ (BOOL)createZipAtPath:(NSString *)zipPath fromItem:(NSString *)item error:(NSError **)err;

@end
