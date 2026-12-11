#import <Foundation/Foundation.h>

// Filza 兼容脚本：/var/mobile/Library/Filza/scripts/*.script
// 约定：$PWD=文件所在目录，$1=文件名，$2=owner_id:group_id，$3…=用户输入
// 指令：#warning: 执行前弹确认；#input: 执行前弹输入框
@interface MTFilzaScript : NSObject
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *warning;
@property (nonatomic, strong) NSArray<NSString *> *inputs;

+ (NSArray<MTFilzaScript *> *)allScripts;
+ (NSString *)scriptsDirectory;

// filePath：被长按/选中的文件或目录；inputs 与 script.inputs 一一对应
- (NSDictionary *)runOnPath:(NSString *)filePath inputs:(NSArray<NSString *> *)inputs;
@end
