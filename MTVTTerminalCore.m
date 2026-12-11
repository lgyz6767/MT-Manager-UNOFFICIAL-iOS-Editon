#import "MTVTTerminalCore.h"
#import "newterm/VT100.h"
#import "newterm/VT100StringSupplier.h"
#import "newterm/VT100ColorMap.h"
#import "newterm/FontMetrics.h"

@implementation MTVTTerminalCore {
    VT100 *_term;
    VT100StringSupplier *_supplier;
    VT100ColorMap *_colors;
    FontMetrics *_metrics;
    int _cols, _rows;
}

- (instancetype)initWithFont:(UIFont *)font {
    if (self = [super init]) {
        UIFont *bold = [UIFont fontWithName:[font.fontName stringByAppendingString:@"-Bold"] size:font.pointSize]
            ?: [UIFont monospacedSystemFontOfSize:font.pointSize weight:UIFontWeightBold];
        _metrics = [[FontMetrics alloc] initWithFont:font boldFont:bold];
        _term = [[VT100 alloc] init];
        _colors = [[VT100ColorMap alloc] init];
        _supplier = [[VT100StringSupplier alloc] init];
        _supplier.screenBuffer = _term;
        _supplier.colorMap = _colors;
        _supplier.fontMetrics = _metrics;
        _cols = 80;
        _rows = 24;
        ScreenSize s = { (unsigned int)_cols, (unsigned int)_rows };
        _term.screenSize = s;
    }
    return self;
}

- (int)cols { return _cols; }
- (int)rows { return _rows; }

- (CGSize)glyphSize { return _metrics.boundingBox; }

- (void)resizeCols:(int)cols rows:(int)rows {
    cols = MAX(8, cols);
    rows = MAX(4, rows);
    if (cols == _cols && rows == _rows) return;
    _cols = cols;
    _rows = rows;
    ScreenSize s = { (unsigned int)cols, (unsigned int)rows };
    _term.screenSize = s;
}

- (void)feedData:(NSData *)data {
    if (!data.length) return;
    [_term readInputStream:data];
}

- (NSAttributedString *)attributedString {
    return [_supplier attributedString];
}

- (void)reset {
    [_term clearScreen];
}

@end
