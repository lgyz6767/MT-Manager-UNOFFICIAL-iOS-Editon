#import <UIKit/UIKit.h>

@interface MTTerminalController : UIViewController
- (instancetype)initWithDirectory:(NSString *)dir;
- (instancetype)initWithDirectory:(NSString *)dir command:(NSString *)cmd;
@end
