#import "MTImageViewerController.h"
#import "MTAlertCenter.h"
#import "MTTheme.h"
#import <CoreImage/CoreImage.h>
#import "TOCropViewController.h"

#pragma clang diagnostic ignored "-Wdeprecated-declarations" // 图标+文字按钮用旧式 edge insets

@interface MTImageViewerController () <TOCropViewControllerDelegate>
@end

@implementation MTImageViewerController {
    NSString *_path;
    UIImage *_previewBase;       // 缩放后的预览底图（亮度实时预览只在它上做，避免全分辨率反复滤镜爆内存）
    CGFloat _pendingBrightness;  // 尚未落到像素的亮度值，保存时一次性应用
    UIImageView *_imageView;
    UIImage *_editedImage;        // 当前编辑结果
    UIView *_editBar;             // 底部编辑工具栏
    UISlider *_brightSlider;      // 亮度滑杆
    UIView *_sliderPanel;
    NSArray<NSString *> *_siblings;   // 同目录图片（连续浏览）
    NSInteger _siblingIndex;
    UILabel *_pageLabel;              // 3 / 12
    NSArray<UIButton *> *_editButtons; // 编辑栏按钮（自适应屏幕宽度，竖屏也要放得下）
}

- (instancetype)initWithPath:(NSString *)path {
    self = [super init];
    if (self) { _path = [path copy]; }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [MTTheme bg];
    self.navigationItem.title = _path.lastPathComponent;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStylePlain
                                                                            target:self action:@selector(close)];
    UIBarButtonItem *edit = [[UIBarButtonItem alloc] initWithTitle:@"编辑" style:UIBarButtonItemStylePlain
                                                             target:self action:@selector(toggleEdit)];
    UIBarButtonItem *info = [[UIBarButtonItem alloc] initWithTitle:@"信息" style:UIBarButtonItemStylePlain
                                                             target:self action:@selector(showEXIF)];
    self.navigationItem.rightBarButtonItems = @[edit, info];
    [self loadSiblings];

    _imageView = [[UIImageView alloc] initWithFrame:self.view.bounds];
    _imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _imageView.contentMode = UIViewContentModeScaleAspectFit;
    _imageView.backgroundColor = [MTTheme bg];
    [self.view addSubview:_imageView];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(toggleZoom)];
    tap.numberOfTapsRequired = 2;
    [_imageView addGestureRecognizer:tap];
    _imageView.userInteractionEnabled = YES;

    [self buildEditBar];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (!_editedImage) _imageView.image = [UIImage imageWithContentsOfFile:_path];
}

#pragma mark - 编辑工具栏

- (void)buildEditBar {
    _editBar = [[UIView alloc] initWithFrame:CGRectZero];
    _editBar.backgroundColor = [UIColor colorWithWhite:0 alpha:0.82];
    _editBar.layer.cornerRadius = 10;
    _editBar.clipsToBounds = YES;
    _editBar.hidden = YES;
    [self.view addSubview:_editBar];

    NSArray *items = @[
        @[@"rotate.right", @"旋转"],
        @[@"flip.horizontal", @"水平翻"],
        @[@"flip.vertical", @"垂直翻"],
        @[@"sun.max", @"亮度"],
        @[@"crop", @"裁剪"],
        @[@"arrow.counterclockwise", @"还原"],
        @[@"square.and.arrow.down", @"保存"],
    ];
    CGFloat w = 64, h = 56;
    NSMutableArray *btns = [NSMutableArray array];
    CGFloat x = 8;
    for (NSArray *it in items) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(x, 4, w, h);
        b.tintColor = [UIColor whiteColor];
        [b setImage:[UIImage systemImageNamed:it[0]] forState:UIControlStateNormal];
        [b setTitle:it[1] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:10];
        [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [b setTitleEdgeInsets:UIEdgeInsetsMake(30, -24, 0, 0)];
        [b setImageEdgeInsets:UIEdgeInsetsMake(-16, 0, 0, 0)];
        [b addTarget:self action:@selector(editAction:) forControlEvents:UIControlEventTouchUpInside];
        b.tag = [items indexOfObject:it];
        [_editBar addSubview:b];
        [btns addObject:b];
        x += w;
    }
    _editButtons = btns;
    _editBar.frame = CGRectMake(8, 0, x + 8, 62);

    // 亮度滑杆面板
    _sliderPanel = [[UIView alloc] initWithFrame:CGRectZero];
    _sliderPanel.backgroundColor = [UIColor colorWithWhite:0 alpha:0.82];
    _sliderPanel.layer.cornerRadius = 10;
    _sliderPanel.hidden = YES;
    [self.view addSubview:_sliderPanel];
    _brightSlider = [[UISlider alloc] initWithFrame:CGRectMake(12, 10, 220, 30)];
    _brightSlider.minimumValue = -0.6;
    _brightSlider.maximumValue = 0.6;
    _brightSlider.value = 0;
    [_brightSlider addTarget:self action:@selector(brightnessChanged:) forControlEvents:UIControlEventValueChanged];
    [_sliderPanel addSubview:_brightSlider];
    UILabel *lab = [[UILabel alloc] initWithFrame:CGRectMake(12, 38, 220, 16)];
    lab.text = @"亮度（拖动实时预览，关闭面板后生效）";
    lab.textColor = [UIColor whiteColor];
    lab.font = [UIFont systemFontOfSize:10];
    [_sliderPanel addSubview:lab];
    _sliderPanel.frame = CGRectMake(8, 0, 244, 60);
}

- (void)toggleEdit {
    _editBar.hidden = !_editBar.hidden;
    _sliderPanel.hidden = YES;
    if (!_editedImage) _editedImage = _imageView.image;
}

- (void)editAction:(UIButton *)btn {
    switch (btn.tag) {
        case 0: [self rotate90]; break;
        case 1: [self flipHorizontal]; break;
        case 2: [self flipVertical]; break;
        case 3: _sliderPanel.hidden = !_sliderPanel.hidden; break;
        case 4: [self cropMenu]; break;
        case 5: [self resetEdit]; break;
        case 6: [self saveEdit]; break;
    }
}

- (void)applyEditedImage {
    _imageView.transform = CGAffineTransformIdentity;
    _imageView.image = _editedImage;
}

// 旋转要真的重绘像素：只改 orientation 标记的话，保存成 PNG 后方向会丢
- (void)rotate90 {
    UIImage *img = _editedImage ?: _imageView.image;
    if (!img || !img.CGImage) return;
    CGSize s = img.size;
    CGSize out = CGSizeMake(s.height, s.width);
    UIGraphicsBeginImageContextWithOptions(out, NO, img.scale);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextTranslateCTM(ctx, out.width / 2.0, out.height / 2.0);
    CGContextRotateCTM(ctx, (CGFloat)(M_PI_2));
    [img drawInRect:CGRectMake(-s.width / 2.0, -s.height / 2.0, s.width, s.height)];
    _editedImage = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    [self applyEditedImage];
}

- (UIImage *)flipped:(UIImage *)img horizontal:(BOOL)horiz {
    CGSize s = img.size;
    UIGraphicsBeginImageContextWithOptions(s, NO, img.scale);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextTranslateCTM(ctx, horiz ? s.width : 0, horiz ? 0 : s.height);
    CGContextScaleCTM(ctx, horiz ? -1 : 1, horiz ? 1 : -1);
    [img drawInRect:CGRectMake(0, 0, s.width, s.height)];
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out;
}

- (void)flipHorizontal {
    UIImage *img = _editedImage ?: _imageView.image;
    if (!img) return;
    _editedImage = [self flipped:img horizontal:YES];
    [self applyEditedImage];
}

- (void)flipVertical {
    UIImage *img = _editedImage ?: _imageView.image;
    if (!img) return;
    _editedImage = [self flipped:img horizontal:NO];
    [self applyEditedImage];
}

static CIContext *MTSharedCIContext(void) {
    static CIContext *ctx = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // 共用一份，别每次滑块变动都新建（新建 GL/Metal 上下文正是之前改亮度闪退的元凶）
        ctx = [CIContext contextWithOptions:@{kCIContextUseSoftwareRenderer: @YES}];
    });
    return ctx;
}

static UIImage *MTDownscaled(UIImage *img, CGFloat maxSide) {
    if (!img) return nil;
    if (MAX(img.size.width, img.size.height) <= maxSide) return img;
    CGFloat k = maxSide / MAX(img.size.width, img.size.height);
    CGSize out = CGSizeMake(floor(img.size.width * k), floor(img.size.height * k));
    UIGraphicsBeginImageContextWithOptions(out, NO, 1.0);
    [img drawInRect:CGRectMake(0, 0, out.width, out.height)];
    UIImage *r = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return r;
}

static UIImage *MTApplyBrightness(UIImage *img, CGFloat brightness) {
    if (!img || fabs(brightness) < 0.001 || !img.CGImage) return img;
    CIImage *ci = [CIImage imageWithCGImage:img.CGImage];
    CIFilter *f = [CIFilter filterWithName:@"CIColorControls"];
    [f setValue:ci forKey:kCIInputImageKey];
    [f setValue:@(brightness) forKey:kCIInputBrightnessKey];
    CIImage *outImg = f.outputImage;
    if (!outImg) return img;
    CGImageRef cg = [MTSharedCIContext() createCGImage:outImg fromRect:ci.extent];
    if (!cg) return img;
    UIImage *r = [UIImage imageWithCGImage:cg scale:img.scale orientation:UIImageOrientationUp];
    CGImageRelease(cg);
    return r ?: img;
}

- (void)brightnessChanged:(UISlider *)sl {
    if (!_editedImage) return;
    _pendingBrightness = sl.value;
    if (!_previewBase) _previewBase = MTDownscaled(_editedImage, 1280);
    UIImage *p = MTApplyBrightness(_previewBase, _pendingBrightness);
    _imageView.image = p;
}

#pragma mark - TOCropViewController（MIT 开源裁剪/旋转）

- (void)cropMenu {
    UIImage *img = _editedImage ?: _imageView.image;
    if (!img) return;
    _sliderPanel.hidden = YES;
    TOCropViewController *crop = [[TOCropViewController alloc] initWithImage:img];
    crop.delegate = self;
    crop.aspectRatioPickerButtonHidden = YES;
    crop.rotateButtonsHidden = NO;
    crop.rotateClockwiseButtonHidden = NO;
    crop.cancelButtonTitle = @"取消";
    crop.doneButtonTitle = @"完成";
    crop.title = @"裁剪与旋转";
    [self presentViewController:crop animated:YES completion:nil];
}

- (void)cropViewController:(TOCropViewController *)cropViewController
        didCropToImage:(UIImage *)image
               withRect:(CGRect)cropRect
                  angle:(NSInteger)angle {
    _editedImage = image;
    _pendingBrightness = 0;
    _previewBase = nil;
    [self applyEditedImage];
    [cropViewController dismissViewControllerAnimated:YES completion:nil];
}

- (void)cropViewController:(TOCropViewController *)cropViewController didFinishCancelled:(BOOL)cancelled {
    [cropViewController dismissViewControllerAnimated:YES completion:nil];
}

- (void)cropMenuOld {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"裁剪比例" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *ratios = @[@[@"原始尺寸", @0], @[@"1:1", @1], @[@"4:3", @(4.0/3.0)], @[@"16:9", @(16.0/9.0)]];
    for (NSArray *r in ratios) {
        [ac addAction:[UIAlertAction actionWithTitle:r[0] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self cropToRatio:[r[1] doubleValue]];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)cropToRatio:(double)ratio {
    if (!_editedImage || ratio == 0) return;
    UIImage *img = _editedImage;
    double w = img.size.width, h = img.size.height;
    double target = ratio;
    double nw = w, nh = h;
    if (w / h > target) nw = h * target; else nh = w / target;
    CGRect rect = CGRectMake((w - nw) / 2.0, (h - nh) / 2.0, nw, nh);
    CGImageRef cg = CGImageCreateWithImageInRect(img.CGImage, rect);
    if (cg) {
        _editedImage = [UIImage imageWithCGImage:cg scale:img.scale orientation:UIImageOrientationUp];
        CGImageRelease(cg);
        [self applyEditedImage];
    }
}

- (void)resetEdit {
    _editedImage = [UIImage imageWithContentsOfFile:_path];
    [self applyEditedImage];
}

- (void)saveEdit {
    if (!_editedImage) return;
    UIImage *final = _editedImage;
    if (fabs(_pendingBrightness) > 0.001) {
        @autoreleasepool {
            final = MTApplyBrightness(_editedImage, _pendingBrightness);
            _editedImage = final;
            _pendingBrightness = 0;
            _previewBase = nil;
            if (final) _imageView.image = final;
        }
    }
    NSData *data = UIImagePNGRepresentation(final);
    if (!data) data = UIImageJPEGRepresentation(final, 0.9);
    NSError *err = nil;
    BOOL ok = [data writeToFile:_path options:NSDataWritingAtomic error:&err];
    [MTAlertCenter showWithTitle:ok ? @"已保存" : @"保存失败"
                          message:ok ? @"已覆盖原文件" : (err.localizedDescription ?: @"")];
}

#pragma mark - 连续浏览 / EXIF

- (void)loadSiblings {
    NSString *dir = _path.stringByDeletingLastPathComponent;
    NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL];
    NSSet *imgExts = [NSSet setWithArray:@[@"png", @"jpg", @"jpeg", @"gif", @"bmp", @"tif", @"tiff", @"webp", @"heic", @"heif"]];
    NSMutableArray *imgs = [NSMutableArray array];
    for (NSString *n in names) {
        if ([imgExts containsObject:n.pathExtension.lowercaseString]) [imgs addObject:[dir stringByAppendingPathComponent:n]];
    }
    [imgs sortUsingSelector:@selector(localizedStandardCompare:)];
    _siblings = imgs;
    _siblingIndex = [imgs indexOfObject:_path];
    if (_siblingIndex == NSNotFound) _siblingIndex = 0;
    if (imgs.count > 1) {
        _pageLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 70, 22)];
        _pageLabel.textAlignment = NSTextAlignmentCenter;
        _pageLabel.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightMedium];
        _pageLabel.textColor = [MTTheme textDim];
        _pageLabel.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
        _pageLabel.layer.cornerRadius = 11;
        _pageLabel.clipsToBounds = YES;
        [self.view addSubview:_pageLabel];
        // 左右滑动手势
        UISwipeGestureRecognizer *left = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(showNext)];
        left.direction = UISwipeGestureRecognizerDirectionLeft;
        UISwipeGestureRecognizer *right = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(showPrev)];
        right.direction = UISwipeGestureRecognizerDirectionRight;
        [_imageView addGestureRecognizer:left];
        [_imageView addGestureRecognizer:right];
        [self updatePageLabel];
    }
}

- (void)updatePageLabel {
    _pageLabel.text = [NSString stringWithFormat:@"%ld / %ld", (long)(_siblingIndex + 1), (long)_siblings.count];
    [_pageLabel sizeToFit];
    _pageLabel.frame = CGRectMake((self.view.bounds.size.width - _pageLabel.frame.size.width - 16) / 2.0,
                                  self.view.safeAreaInsets.top + 8, _pageLabel.frame.size.width + 16, 22);
}

- (void)showPrev { if (_siblingIndex > 0) [self showIndex:_siblingIndex - 1]; }
- (void)showNext { if (_siblingIndex + 1 < (NSInteger)_siblings.count) [self showIndex:_siblingIndex + 1]; }

- (void)showIndex:(NSInteger)idx {
    if (idx < 0 || idx >= (NSInteger)_siblings.count) return;
    _siblingIndex = idx;
    _path = _siblings[idx];
    _editedImage = nil;
    _imageView.image = [UIImage imageWithContentsOfFile:_path];
    self.navigationItem.title = _path.lastPathComponent;
    _editBar.hidden = YES;
    _sliderPanel.hidden = YES;
    [self updatePageLabel];
    [_imageView setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat h = self.view.bounds.size.height;
    CGFloat sw = self.view.bounds.size.width;
    CGFloat barW = MIN(sw - 16, 480);
    CGFloat n = MAX((CGFloat)_editButtons.count, 1);
    CGFloat bw = barW / n;
    [_editButtons enumerateObjectsUsingBlock:^(UIButton *b, NSUInteger i, BOOL *stop) {
        b.frame = CGRectMake(i * bw, 4, bw, 56);
    }];
    _editBar.frame = CGRectMake((sw - barW) / 2.0, h - 62 - 24, barW, 62);
    _sliderPanel.frame = CGRectMake(8, h - 62 - 24 - 60, MIN(244, sw - 16), 60);
    [self updatePageLabel];
}

// EXIF：直接读 ImageIO 属性，手机拍的 JPG/HEIC 都能读
- (void)showEXIF {
    NSMutableArray *lines = [NSMutableArray array];
    NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:_path error:NULL];
    if (attr[NSFileSize]) [lines addObject:[NSString stringWithFormat:@"大小：%.2f MB（%@ 字节）",
                                           [attr[NSFileSize] doubleValue] / 1048576.0, attr[NSFileSize]]];
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:_path], NULL);
    if (src) {
        NSDictionary *props = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src, 0, NULL));
        NSDictionary *exif = props[(NSString *)kCGImagePropertyExifDictionary];
        NSDictionary *tiff = props[(NSString *)kCGImagePropertyTIFFDictionary];
        NSDictionary *gps = props[(NSString *)kCGImagePropertyGPSDictionary];
        NSNumber *pw = props[(NSString *)kCGImagePropertyPixelWidth], *ph = props[(NSString *)kCGImagePropertyPixelHeight];
        if (pw && ph) [lines addObject:[NSString stringWithFormat:@"尺寸：%@ × %@ 像素", pw, ph]];
        NSString *cs = props[(NSString *)kCGImagePropertyColorModel];
        if (cs.length) [lines addObject:[NSString stringWithFormat:@"色彩空间：%@", cs]];
        NSNumber *dpi = props[(NSString *)kCGImagePropertyDPIWidth];
        if (dpi) [lines addObject:[NSString stringWithFormat:@"分辨率：%.0f DPI", dpi.doubleValue]];
        NSString *make = tiff[(NSString *)kCGImagePropertyTIFFMake], *model = tiff[(NSString *)kCGImagePropertyTIFFModel];
        if (make || model) [lines addObject:[NSString stringWithFormat:@"设备：%@ %@", make ?: @"", model ?: @""]];
        NSString *dt = exif[(NSString *)kCGImagePropertyExifDateTimeOriginal] ?: tiff[(NSString *)kCGImagePropertyTIFFDateTime];
        if (dt) [lines addObject:[NSString stringWithFormat:@"拍摄时间：%@", dt]];
        NSNumber *iso = exif[(NSString *)kCGImagePropertyExifISOSpeedRatings][0];
        NSNumber *fnum = exif[(NSString *)kCGImagePropertyExifFNumber];
        NSNumber *et = exif[(NSString *)kCGImagePropertyExifExposureTime];
        NSNumber *fl = exif[(NSString *)kCGImagePropertyExifFocalLength];
        NSMutableArray *cam = [NSMutableArray array];
        if (iso) [cam addObject:[NSString stringWithFormat:@"ISO %@", iso]];
        if (fnum) [cam addObject:[NSString stringWithFormat:@"f/%.1f", fnum.doubleValue]];
        if (et) [cam addObject:[NSString stringWithFormat:@"%@s", et]];
        if (fl) [cam addObject:[NSString stringWithFormat:@"%@mm", fl]];
        if (cam.count) [lines addObject:[@"曝光信息：" stringByAppendingString:[cam componentsJoinedByString:@"  "]]];
        if (gps[(NSString *)kCGImagePropertyGPSLatitude]) {
            double lat = [gps[(NSString *)kCGImagePropertyGPSLatitude] doubleValue];
            double lon = [gps[(NSString *)kCGImagePropertyGPSLongitude] doubleValue];
            if ([gps[(NSString *)kCGImagePropertyGPSLatitudeRef] isEqualToString:@"S"]) lat = -lat;
            if ([gps[(NSString *)kCGImagePropertyGPSLongitudeRef] isEqualToString:@"W"]) lon = -lon;
            [lines addObject:[NSString stringWithFormat:@"GPS：%.6f, %.6f", lat, lon]];
        }
        NSNumber *ori = props[(NSString *)kCGImagePropertyOrientation];
        if (ori) [lines addObject:[NSString stringWithFormat:@"方向标记：%@", ori]];
        CFRelease(src);
    }
    if (!lines.count) [lines addObject:@"没有可读的 EXIF 信息（可能是 PNG 或已被剥离）"];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"图片信息"
                                                               message:[lines componentsJoinedByString:@"\n"]
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"复制" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [UIPasteboard generalPasteboard].string = [lines componentsJoinedByString:@"\n"];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark - 基础

- (void)toggleZoom {
    [UIView animateWithDuration:0.25 animations:^{
        if (self->_imageView.transform.a == 1.0) {
            self->_imageView.transform = CGAffineTransformMakeScale(2.5, 2.5);
        } else {
            self->_imageView.transform = CGAffineTransformIdentity;
        }
    }];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
