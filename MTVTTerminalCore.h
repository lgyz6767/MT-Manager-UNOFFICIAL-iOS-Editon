#import <UIKit/UIKit.h>

// NewTerm 的 VT100 内核封装：负责 VT 解析、屏幕缓冲、滚动历史与配色
@interface MTVTTerminalCore : NSObject

@property (nonatomic, readonly) int cols;
@property (nonatomic, readonly) int rows;

- (instancetype)initWithFont:(UIFont *)font;

- (void)resizeCols:(int)cols rows:(int)rows;
- (void)feedData:(NSData *)data;
- (NSAttributedString *)attributedString;
- (CGSize)glyphSize;
- (void)reset;

@end
