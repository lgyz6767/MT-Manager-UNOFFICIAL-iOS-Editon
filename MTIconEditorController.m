#import "MTIconEditorController.h"
#import "MTAlertCenter.h"
#import "MTProgressHUD.h"
#import <CoreImage/CoreImage.h>

#pragma mark - 裁剪框（四角可拖，框外压暗）

@interface MTIconCropOverlay : UIView
@property (nonatomic) CGRect cropRect;      // 视图坐标
@property (nonatomic, copy) void (^onChange)(CGRect rect);
@end

@implementation MTIconCropOverlay {
    UIView *_dim[4];
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;
        self.userInteractionEnabled = YES;
        for (NSInteger i = 0; i < 4; i++) {
            _dim[i] = [UIView new];
            _dim[i].backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
            _dim[i].userInteractionEnabled = NO;
            [self addSubview:_dim[i]];
        }
        self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.9].CGColor;
        self.layer.borderWidth = 1.0;
    }
    return self;
}
- (void)setCropRect:(CGRect)cropRect {
    _cropRect = cropRect;
    [self layoutDims];
}
- (void)layoutDims {
    CGRect b = self.bounds, c = _cropRect;
    _dim[0].frame = CGRectMake(0, 0, b.size.width, c.origin.y);
    _dim[1].frame = CGRectMake(0, CGRectGetMaxY(c), b.size.width, b.size.height - CGRectGetMaxY(c));
    _dim[2].frame = CGRectMake(0, c.origin.y, c.origin.x, c.size.height);
    _dim[3].frame = CGRectMake(CGRectGetMaxX(c), c.origin.y, b.size.width - CGRectGetMaxX(c), c.size.height);
}
- (void)drawRect:(CGRect)rect {
    UIBezierPath *p = [UIBezierPath bezierPathWithRect:self.cropRect];
    [[UIColor colorWithWhite:1 alpha:0.9] setStroke];
    [p stroke];
    // 九宫格辅助线
    [[UIColor colorWithWhite:1 alpha:0.35] setStroke];
    for (NSInteger i = 1; i <= 2; i++) {
        CGFloat x = self.cropRect.origin.x + self.cropRect.size.width / 3.0 * i;
        CGFloat y = self.cropRect.origin.y + self.cropRect.size.height / 3.0 * i;
        UIBezierPath *v = [UIBezierPath bezierPathWithRect:CGRectMake(x, self.cropRect.origin.y, 0.5, self.cropRect.size.height)];
        UIBezierPath *h = [UIBezierPath bezierPathWithRect:CGRectMake(self.cropRect.origin.x, y, self.cropRect.size.width, 0.5)];
        [v stroke]; [h stroke];
    }
    // 四角把手
    CGFloat k = 22;
    for (NSInteger i = 0; i < 4; i++) {
        CGFloat x = (i % 2 == 0) ? self.cropRect.origin.x : CGRectGetMaxX(self.cropRect) - k;
        CGFloat y = (i < 2) ? self.cropRect.origin.y : CGRectGetMaxY(self.cropRect) - k;
        UIBezierPath *h = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(x, y, k, k) cornerRadius:4];
        [[UIColor colorWithWhite:1 alpha:0.28] setFill];
        [h fill];
    }
}
// 手势：靠左侧的起点判断是哪个角在拖
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (CGRectContainsPoint(CGRectInset(_cropRect, -30, -30), point)) return self;
    return nil;
}
@end

#pragma mark - 编辑器

@interface MTIconEditorController () <UIGestureRecognizerDelegate>
@property (nonatomic, strong) NSString *path;
@property (nonatomic, strong) UIImage *source;
@property (nonatomic, strong) UIImageView *preview;
@property (nonatomic, strong) MTIconCropOverlay *overlay;
@property (nonatomic, strong) UIView *controlPanel;
@property (nonatomic, strong) UILabel *hint;
@property (nonatomic) CGFloat rotation;      // 度
@property (nonatomic) CGFloat brightness;    // -0.5 ~ 0.5
@property (nonatomic) CGFloat saturation;    // 0 ~ 2
@property (nonatomic) BOOL cropping;
@property (nonatomic) CGPoint dragStart;
@property (nonatomic) CGRect cropStart;
@property (nonatomic) NSInteger dragCorner;  // 0-3 角，4 表示整体移动
@property (nonatomic, strong) NSMutableArray<UIImage *> *undoStack;
@end

@implementation MTIconEditorController

- (instancetype)initWithPath:(NSString *)path {
    if ((self = [super init])) _path = path;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.08 alpha:1];
    self.title = @"图标编辑";
    self.saturation = 1.0;
    self.undoStack = [NSMutableArray array];
    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"导出图标" style:UIBarButtonItemStyleDone target:self action:@selector(exportIcons)];

    UIImage *img = [UIImage imageWithContentsOfFile:self.path];
    if (!img) {
        [MTAlertCenter showWithTitle:@"打不开图片" message:@"这个文件不是可解码的图片。"];
        return;
    }
    self.source = img;

    self.preview = [UIImageView new];
    self.preview.contentMode = UIViewContentModeScaleAspectFit;
    self.preview.userInteractionEnabled = YES;
    [self.view addSubview:self.preview];

    self.overlay = [[MTIconCropOverlay alloc] initWithFrame:CGRectZero];
    self.overlay.hidden = YES;
    __weak typeof(self) ws = self;
    self.overlay.onChange = ^(CGRect r) { (void)ws; };
    [self.view addSubview:self.overlay];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    pan.delegate = self;
    [self.overlay addGestureRecognizer:pan];

    [self buildControls];
    [self renderPreview];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds;
    CGFloat panelH = 210;
    self.preview.frame = CGRectMake(12, 12, b.size.width - 24, b.size.height - panelH - 24);
    self.controlPanel.frame = CGRectMake(0, b.size.height - panelH, b.size.width, panelH);
    [self layoutOverlayToPreview];
}

- (void)layoutOverlayToPreview {
    if (!self.preview.image) return;
    self.overlay.frame = self.preview.frame;
    if (CGRectIsEmpty(self.overlay.cropRect)) {
        self.overlay.cropRect = CGRectInset(self.preview.bounds, 8, 8);
    }
}

- (void)buildControls {
    self.controlPanel = [UIView new];
    self.controlPanel.backgroundColor = [UIColor colorWithWhite:0.14 alpha:1];
    [self.view addSubview:self.controlPanel];

    NSArray *titles = @[@"旋转", @"亮度", @"饱和度"];
    CGFloat y = 8;
    for (NSInteger i = 0; i < 3; i++) {
        UILabel *lb = [[UILabel alloc] initWithFrame:CGRectMake(16, y, 56, 26)];
        lb.text = titles[i];
        lb.textColor = [UIColor colorWithWhite:0.75 alpha:1];
        lb.font = [UIFont systemFontOfSize:12];
        [self.controlPanel addSubview:lb];
        UISlider *s = [[UISlider alloc] initWithFrame:CGRectMake(76, y, self.view.bounds.size.width - 96, 28)];
        s.tag = 100 + i;
        if (i == 0) { s.minimumValue = -180; s.maximumValue = 180; s.value = 0; }
        if (i == 1) { s.minimumValue = -0.5; s.maximumValue = 0.5; s.value = 0; }
        if (i == 2) { s.minimumValue = 0; s.maximumValue = 2; s.value = 1; }
        [s addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
        [self.controlPanel addSubview:s];
        y += 34;
    }

    NSArray *names = @[@"裁剪", @"撤销", @"还原"];
    NSArray *syms = @[@"crop", @"arrow.uturn.backward", @"arrow.counterclockwise"];
    CGFloat bw = 92, gap = 10, x = (self.view.bounds.size.width - (bw * 3 + gap * 2)) / 2.0;
    for (NSInteger i = 0; i < 3; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(x + i * (bw + gap), y + 4, bw, 36);
        b.backgroundColor = [UIColor colorWithWhite:0.22 alpha:1];
        b.layer.cornerRadius = 8;
        [b setImage:[UIImage systemImageNamed:syms[i]] forState:UIControlStateNormal];
        [b setTitle:names[i] forState:UIControlStateNormal];
        [b setTintColor:UIColor.whiteColor];
        [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:12];
        b.tag = i;
        [b addTarget:self action:@selector(actionTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.controlPanel addSubview:b];
    }
}

#pragma mark 手势

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)t {
    return self.cropping;
}

- (void)handlePan:(UIPanGestureRecognizer *)g {
    if (!self.cropping) return;
    CGPoint p = [g locationInView:self.overlay];
    if (g.state == UIGestureRecognizerStateBegan) {
        self.dragStart = p;
        self.cropStart = self.overlay.cropRect;
        CGFloat k = 44;
        CGRect c = self.overlay.cropRect;
        if (p.x < c.origin.x + k && p.y < c.origin.y + k) self.dragCorner = 0;
        else if (p.x > CGRectGetMaxX(c) - k && p.y < c.origin.y + k) self.dragCorner = 1;
        else if (p.x < c.origin.x + k && p.y > CGRectGetMaxY(c) - k) self.dragCorner = 2;
        else if (p.x > CGRectGetMaxX(c) - k && p.y > CGRectGetMaxY(c) - k) self.dragCorner = 3;
        else self.dragCorner = 4;
    }
    CGFloat dx = p.x - self.dragStart.x, dy = p.y - self.dragStart.y;
    CGRect c = self.cropStart, b = self.overlay.bounds;
    CGFloat minSide = 40;
    if (self.dragCorner == 4) {
        c.origin.x += dx; c.origin.y += dy;
        c.origin.x = MAX(0, MIN(c.origin.x, b.size.width - c.size.width));
        c.origin.y = MAX(0, MIN(c.origin.y, b.size.height - c.size.height));
    } else {
        CGFloat left = c.origin.x, top = c.origin.y, right = CGRectGetMaxX(c), bottom = CGRectGetMaxY(c);
        if (self.dragCorner == 0 || self.dragCorner == 2) left = MAX(0, MIN(left + dx, right - minSide));
        if (self.dragCorner == 1 || self.dragCorner == 3) right = MIN(b.size.width, MAX(right + dx, left + minSide));
        if (self.dragCorner == 0 || self.dragCorner == 1) top = MAX(0, MIN(top + dy, bottom - minSide));
        if (self.dragCorner == 2 || self.dragCorner == 3) bottom = MIN(b.size.height, MAX(bottom + dy, top + minSide));
        c = CGRectMake(left, top, right - left, bottom - top);
    }
    self.overlay.cropRect = c;
    [self.overlay setNeedsDisplay];
}

#pragma mark 渲染

- (void)sliderChanged:(UISlider *)s {
    if (s.tag == 100) self.rotation = s.value;
    if (s.tag == 101) self.brightness = s.value;
    if (s.tag == 102) self.saturation = s.value;
    [self renderPreview];
}

- (UIImage *)composeBase:(UIImage *)base {
    // 1. 旋转/翻转（CoreGraphics，真像素）
    UIGraphicsBeginImageContextWithOptions(base.size, NO, base.scale);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextTranslateCTM(ctx, base.size.width / 2.0, base.size.height / 2.0);
    CGContextRotateCTM(ctx, self.rotation / 180.0 * M_PI);
    [base drawInRect:CGRectMake(-base.size.width / 2.0, -base.size.height / 2.0, base.size.width, base.size.height)];
    UIImage *rotated = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();

    if (fabs(self.brightness) < 0.001 && fabs(self.saturation - 1.0) < 0.001) return rotated ?: base;
    CIImage *ci = [CIImage imageWithCGImage:rotated.CGImage];
    CIFilter *cf = [CIFilter filterWithName:@"CIColorControls"];
    [cf setValue:ci forKey:kCIInputImageKey];
    [cf setValue:@(self.brightness) forKey:kCIInputBrightnessKey];
    [cf setValue:@(self.saturation) forKey:kCIInputSaturationKey];
    static CIContext *ciCtx = nil;
    static dispatch_once_t ciOnce;
    dispatch_once(&ciOnce, ^{ ciCtx = [CIContext contextWithOptions:@{kCIContextUseSoftwareRenderer: @YES}]; });
    CGImageRef out = [ciCtx createCGImage:cf.outputImage fromRect:ci.extent];
    UIImage *res = out ? [UIImage imageWithCGImage:out scale:rotated.scale orientation:UIImageOrientationUp] : rotated;
    if (out) CGImageRelease(out);
    return res;
}

- (void)renderPreview {
    UIImage *base = self.source;
    CGFloat maxSide = 1400;
    if (MAX(base.size.width, base.size.height) > maxSide) {
        CGFloat k = maxSide / MAX(base.size.width, base.size.height);
        UIGraphicsBeginImageContext(CGSizeMake(base.size.width * k, base.size.height * k));
        [base drawInRect:CGRectMake(0, 0, base.size.width * k, base.size.height * k)];
        base = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
    }
    self.preview.image = [self composeBase:base];
    [self layoutOverlayToPreview];
    [self.overlay setNeedsDisplay];
}

#pragma mark 按钮

- (void)actionTapped:(UIButton *)b {
    if (b.tag == 0) {   // 裁剪开关
        self.cropping = !self.cropping;
        self.overlay.hidden = !self.cropping;
        [b setTitle:(self.cropping ? @"应用裁剪" : @"裁剪") forState:UIControlStateNormal];
        if (!self.cropping) [self applyCrop];
    } else if (b.tag == 1) {   // 撤销
        UIImage *last = self.undoStack.lastObject;
        if (last) {
            self.source = last;
            [self.undoStack removeLastObject];
            self.rotation = 0; self.brightness = 0; self.saturation = 1;
            UISlider *s0 = [self.controlPanel viewWithTag:100], *s1 = [self.controlPanel viewWithTag:101], *s2 = [self.controlPanel viewWithTag:102];
            s0.value = 0; s1.value = 0; s2.value = 1;
            [self renderPreview];
        }
    } else {   // 还原
        [self.undoStack addObject:self.source];
        self.rotation = 0; self.brightness = 0; self.saturation = 1;
        UISlider *s0 = [self.controlPanel viewWithTag:100], *s1 = [self.controlPanel viewWithTag:101], *s2 = [self.controlPanel viewWithTag:102];
        s0.value = 0; s1.value = 0; s2.value = 1;
        [self renderPreview];
    }
}

- (void)applyCrop {
    UIImage *cur = self.preview.image;
    if (!cur) return;
    [self.undoStack addObject:self.source];
    // 视图坐标 → 图片坐标（preview 是 aspectFit）
    CGSize imgSize = cur.size, viewSize = self.preview.bounds.size;
    CGFloat scale = MIN(viewSize.width / imgSize.width, viewSize.height / imgSize.height);
    CGSize shown = CGSizeMake(imgSize.width * scale, imgSize.height * scale);
    CGFloat ox = (viewSize.width - shown.width) / 2.0, oy = (viewSize.height - shown.height) / 2.0;
    CGRect r = self.overlay.cropRect;
    CGRect inImage = CGRectMake((r.origin.x - ox) / scale, (r.origin.y - oy) / scale,
                                r.size.width / scale, r.size.height / scale);
    inImage = CGRectIntersection(inImage, CGRectMake(0, 0, imgSize.width, imgSize.height));
    if (CGRectIsEmpty(inImage) || inImage.size.width < 8 || inImage.size.height < 8) return;
    CGImageRef cropRef = CGImageCreateWithImageInRect(cur.CGImage, inImage);
    if (!cropRef) return;
    UIImage *cropped = [UIImage imageWithCGImage:cropRef scale:cur.scale orientation:UIImageOrientationUp];
    CGImageRelease(cropRef);
    self.source = cropped;
    self.rotation = 0; self.brightness = 0; self.saturation = 1;
    UISlider *s0 = [self.controlPanel viewWithTag:100], *s1 = [self.controlPanel viewWithTag:101], *s2 = [self.controlPanel viewWithTag:102];
    s0.value = 0; s1.value = 0; s2.value = 1;
    self.overlay.cropRect = CGRectZero;
    [self renderPreview];
}

#pragma mark 导出

- (void)exportIcons {
    UIImage *full = [self composeBase:self.source];
    if (!full) return;
    // iOS 图标全集；iPad 额外尺寸也顺带出
    NSArray *sizes = @[@1024, @180, @167, @152, @144, @120, @114, @102, @87, @80, @76, @72, @60, @58, @40, @29, @20];
    NSString *base = self.path.lastPathComponent.stringByDeletingPathExtension;
    NSString *dir = [[self.path.stringByDeletingLastPathComponent stringByAppendingPathComponent:base]
                     stringByAppendingPathComponent:@"AppIcon"];
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];

    [[MTProgressHUD shared] showWithTitle:@"生成图标"];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSUInteger total = sizes.count, idx = 0;
        for (NSNumber *n in sizes) {
            CGFloat s = n.doubleValue;
            UIGraphicsBeginImageContextWithOptions(CGSizeMake(s, s), NO, 1.0);
            // 方形画布：居中 aspectFill，不留透明边（App 图标必须是不透明方形）
            CGFloat k = MAX(s / full.size.width, s / full.size.height);
            CGSize drawn = CGSizeMake(full.size.width * k, full.size.height * k);
            [full drawInRect:CGRectMake((s - drawn.width) / 2.0, (s - drawn.height) / 2.0, drawn.width, drawn.height)];
            UIImage *icon = UIGraphicsGetImageFromCurrentImageContext();
            UIGraphicsEndImageContext();
            NSString *name = [NSString stringWithFormat:@"icon_%ld.png", (long)s];
            [UIImagePNGRepresentation(icon) writeToFile:[dir stringByAppendingPathComponent:name] atomically:YES];
            idx++;
            NSUInteger d = idx;
            dispatch_async(dispatch_get_main_queue(), ^{
                [[MTProgressHUD shared] updateDone:d total:total detail:name];
            });
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [[MTProgressHUD shared] hide];
            [MTAlertCenter showWithTitle:@"图标已导出"
                                  message:[NSString stringWithFormat:@"%lu 个尺寸（未加圆角，交给系统裁剪）：\n%@", (unsigned long)total, dir]];
        });
    });
}

- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }

@end
