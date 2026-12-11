#import <UIKit/UIKit.h>

// dylib / Mach-O 反编译查看器：结构、依赖库、符号、字符串、__text 反汇编
@interface MTDylibDisasm : NSObject
+ (BOOL)isMachOPath:(NSString *)path;
+ (NSString *)reportForPath:(NSString *)path maxInstructions:(NSInteger)maxInsn;
@end

@interface MTDylibDisasmVC : UIViewController
- (instancetype)initWithPath:(NSString *)path;
@end
