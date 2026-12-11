#import <Foundation/Foundation.h>

// 压缩包“就地修改”：解出整包 → 改其中一个/多个文件 → 重新打包并原子替换原包
BOOL MTZipEditWriteEntry(NSString *zipPath, NSString *innerPath, NSData *data, NSError **err);

// 把本地文件/文件夹导入压缩包内的 innerDir（innerDir 为空=包根）
BOOL MTZipEditImportItems(NSString *zipPath, NSArray<NSString *> *sourcePaths, NSString *innerDir, BOOL moving, NSError **err);

// 纯重打包工具（内部使用）
BOOL MTZipRepackDirectory(NSString *dir, NSString *destZip, NSError **err);
