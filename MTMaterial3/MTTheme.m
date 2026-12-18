#import "MTTheme.h"

@implementation MTTheme
+ (UIColor *)panel { return [UIColor secondarySystemBackgroundColor]; }
+ (UIColor *)cell  { return [UIColor tertiarySystemBackgroundColor]; }
+ (UIColor *)text  { return [UIColor labelColor]; }
+ (UIColor *)textDim { return [UIColor secondaryLabelColor]; }
+ (UIColor *)accent { return [UIColor systemBlueColor]; }
+ (UIColor *)danger { return [UIColor systemRedColor]; }
@end
