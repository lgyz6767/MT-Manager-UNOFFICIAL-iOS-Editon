#import <Foundation/Foundation.h>

// .deb 包（ar 容器 + control.tar.* + data.tar.*）的读取与 control 字段回写。
// 只改 control 成员，其余成员按原字节保留，回写时重建 ar 容器。
@interface MTDebPackage : NSObject

@property (nonatomic, copy, readonly) NSString *path;
@property (nonatomic, strong, readonly) NSMutableDictionary<NSString *, NSString *> *fields;
@property (nonatomic, strong, readonly) NSArray<NSString *> *keyOrder;

+ (instancetype)openPath:(NSString *)path error:(NSString **)errorOut;

// 传 nil 的键会被忽略；返回是否写回成功（原文件自动留 .mtbak 备份）
- (BOOL)saveFields:(NSDictionary<NSString *, NSString *> *)newFields error:(NSString **)errorOut;

// 把一张 PNG 打进 data.tar（Library/Application Support/MTFileIcons/<包名>.png），
// 并把 control 的 Icon 指向安装后的绝对路径；原包留 .mtbak
- (BOOL)setIconPNG:(NSData *)png error:(NSString **)errorOut;
- (NSString *)iconInstallPath;

// 包名/名称/版本/描述的便捷取值
- (NSString *)packageID;
- (NSString *)displayName;
- (NSString *)versionString;
- (NSString *)descText;

@end
