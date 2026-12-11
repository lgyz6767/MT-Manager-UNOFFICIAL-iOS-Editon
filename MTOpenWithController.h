#import <UIKit/UIKit.h>
@class MTFileItem;
@interface MTOpenWithController : UIViewController
- (instancetype)initWithItem:(MTFileItem *)item;
@property (nonatomic, copy) void (^onClose)(void);
@end
