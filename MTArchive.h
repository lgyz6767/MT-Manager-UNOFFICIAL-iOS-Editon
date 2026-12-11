#import <Foundation/Foundation.h>

// 压缩包引擎（设置项 mt_archive_engine）
// 0 = 自动（先内置 zip，失败再 7z）  1 = 只用内置 zip  2 = 优先 7z(LZMA SDK)
NSInteger MTArchiveEngine(void);

// 魔数识别：zip 系（PK）或 7z（7z¼¯'）
BOOL MTArchiveIsArchive(NSString *path);

// 列条目 [{name,size,isDir}]，跨引擎统一
NSArray<NSDictionary *> *MTArchiveListEntries(NSString *path);

// 按内部全路径取条目内容
NSData *MTArchiveReadEntryAt(NSString *path, NSString *innerPath);

// 整包解到目录（自动建子目录），err 非空时填错误
BOOL MTArchiveExtractAll(NSString *path, NSString *destDir, NSError **err);

// 解压逐条目进度回调（done=已完成条目数，name=当前条目名；主线程外调用，UI 刷新自行切主线程）
typedef void (^MTArchiveProgressEntryBlock)(NSUInteger done, NSString *name);
extern MTArchiveProgressEntryBlock MTArchiveProgressEntryHook;

/// 诊断：libarchive 打开结果、格式、错误、前几条名字
NSString *MTArchiveDebugInfo(NSString *path);

// 加密压缩包口令：设置后下一次读取/解压生效（空串清除）
void MTArchiveSetPassphrase(NSString *pw);
NSString *MTArchivePassphrase(void);
// 完整性测试：返回可读报告（条目数、出错条目、CRC）
NSString *MTArchiveTestArchive(NSString *path);

// 包里是否有加密条目（读 zip 中央目录的标志位，不需要口令）
BOOL MTArchiveIsEncrypted(NSString *path);

// 加密包在打开/解压时问口令：已经设过就不问；用户取消 → then(NO)，此时仍可浏览条目名
void MTPromptArchivePassword(NSString *zip, id hostVC, void (^then)(BOOL ok));

// 7z 专用（LZMA SDK）
BOOL MT7zIsArchive(NSString *path);
NSArray<NSDictionary *> *MT7zListEntries(NSString *path);
NSData *MT7zReadEntryAt(NSString *path, NSString *innerPath);
BOOL MT7zExtractAll(NSString *path, NSString *destDir, NSError **err);
