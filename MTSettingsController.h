#import <UIKit/UIKit.h>

@interface MTSettingsController : UIViewController
@property (nonatomic, copy) void (^onClose)(void);
@property (nonatomic, copy) void (^onGotoPath)(NSString *path);
@end
