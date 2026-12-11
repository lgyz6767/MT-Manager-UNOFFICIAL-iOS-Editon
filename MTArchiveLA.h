#import <Foundation/Foundation.h>

/// libarchive 读取端封装：支持 zip / 7z / rar / tar / gz / bz2 / xz / cab / iso 等
BOOL MTLAIsArchive(NSString *path);
NSArray<NSDictionary *> *MTLAListEntries(NSString *path);
NSData *MTLAReadEntryAt(NSString *path, NSString *innerPath);
BOOL MTLAExtractAll(NSString *path, NSString *destDir, NSError **err);
NSString *MTLADebugInfo(NSString *path);
/// 加密压缩包口令（nil/空串清除）。设置后下一次读取生效
void MTLASetPassphrase(NSString *pw);
NSString *MTLAGetPassphrase(void);
/// 完整性测试：返回问题条目（空数组=全部通过），entryCount 回填条目数
NSArray<NSString *> *MTLATestArchive(NSString *path, NSUInteger *entryCount);
