//
//  MTTutorial.m
//  MT 管理器 — 引导教程引擎
//
//  交互设计：
//   · 全屏压暗 + 目标控件处挖一个圆角洞，洞边一圈呼吸光晕
//   · 洞的 path 用 CABasicAnimation 过渡，卡片用弹簧重定位，内容淡入淡出 —— 切换步骤是「移动」而不是「换页」
//   · 右上角常驻「跳过教程」，点开是 actionSheet：退出整个教程 / 仅跳过这个功能的引导操作
//   · 步骤按 chapter（功能块）分组，「仅跳过这个功能」= 把当前 chapter 静音并跳到下一块
//

#import "MTTutorial.h"
#import "MTTheme.h"

static NSString *const kSeenVersion = @"mt_tut_seen_version";
static NSString *const kWelcomeDone = @"mt_tut_welcome_done";
static NSString *const kUpgradeDone = @"mt_tut_upgrade112_done";
static NSString *const kDoneFmt     = @"mt_tut_done_%@";

@class MTGuideWindow;
static MTGuideWindow *gWindow;
static MTTutorial *gRunner;

#pragma mark - 可穿透窗口

@interface MTGuideWindow : UIWindow
@property (nonatomic, assign) CGRect passRect;   // 洞的位置：这里的手势直接交给下面的 App 窗口
@end

@implementation MTGuideWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *v = [super hitTest:point withEvent:event];
    if (v && !CGRectIsNull(self.passRect) && CGRectContainsPoint(self.passRect, point)) {
        // 只有「遮罩底板」放行；卡片、按钮、跳过入口照常接收
        if (v == self || v == self.rootViewController.view || v.tag == 8801) return nil;
    }
    return v;
}
@end

#pragma mark - 单步模型

static NSDictionary *MTStep(NSString *chapter, NSString *anchor, NSString *title, NSString *body) {
    return @{@"chapter": chapter ?: @"", @"anchor": anchor ?: @"", @"title": title ?: @"", @"body": body ?: @""};
}

#pragma mark - 引导控制器

@interface MTGuideVC : UIViewController
@property (nonatomic, copy) NSArray<NSDictionary *> *steps;
@property (nonatomic, copy) NSString *tid;
@property (nonatomic, weak) id<MTTutorialHost> host;
@property (nonatomic, copy) void (^onFinish)(BOOL completed);
@property (nonatomic, assign) NSInteger idx;
@property (nonatomic, strong) NSMutableSet<NSString *> *muted;

@property (nonatomic, strong) UIView *dim;
@property (nonatomic, strong) CAShapeLayer *maskLayer;
@property (nonatomic, strong) CAShapeLayer *ring;
@property (nonatomic, strong) CAShapeLayer *halo;
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *bodyLabel;
@property (nonatomic, strong) UILabel *counterLabel;
@property (nonatomic, strong) UIButton *nextButton;
@property (nonatomic, strong) UIView *optionsBox;
@property (nonatomic, strong) UIButton *skipButton;
@property (nonatomic, assign) CGRect hole;
@property (nonatomic, assign) BOOL animating;
@end

@implementation MTGuideVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    self.muted = [NSMutableSet set];

    // 1) 遮罩：整屏压暗，中间用 even-odd 挖洞
    _dim = [[UIView alloc] initWithFrame:self.view.bounds];
    _dim.tag = 8801;
    _dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.66];
    _dim.userInteractionEnabled = YES;
    _dim.alpha = 0;
    [_dim addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(swallowTap)]];
    [self.view addSubview:_dim];

    _maskLayer = [CAShapeLayer layer];
    _maskLayer.fillRule = kCAFillRuleEvenOdd;
    _maskLayer.frame = self.view.bounds;
    _dim.layer.mask = _maskLayer;

    // 2) 洞边光晕（两层：宽淡 + 细亮）
    _halo = [CAShapeLayer layer];
    _halo.fillColor = [UIColor clearColor].CGColor;
    _halo.strokeColor = [[MTTheme accent] colorWithAlphaComponent:0.28].CGColor;
    _halo.lineWidth = 7;
    _halo.opacity = 0;
    [self.view.layer addSublayer:_halo];

    _ring = [CAShapeLayer layer];
    _ring.fillColor = [UIColor clearColor].CGColor;
    _ring.strokeColor = [[MTTheme accent] colorWithAlphaComponent:0.95].CGColor;
    _ring.lineWidth = 1.6;
    _ring.opacity = 0;
    _ring.shadowColor = [MTTheme accent].CGColor;
    _ring.shadowOpacity = 0.8;
    _ring.shadowRadius = 6;
    _ring.shadowOffset = CGSizeZero;
    [self.view.layer addSublayer:_ring];

    // 3) 卡片
    _card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 340, 200)];
    _card.tag = 8802;
    _card.backgroundColor = [MTTheme isGlass] ? [UIColor colorWithWhite:0.13 alpha:0.97] : [MTTheme panel];
    _card.layer.cornerRadius = 18;
    _card.layer.cornerCurve = kCACornerCurveContinuous;
    _card.layer.borderWidth = 1.0 / [UIScreen mainScreen].scale;
    _card.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.10].CGColor;
    _card.layer.shadowColor = [UIColor blackColor].CGColor;
    _card.layer.shadowOpacity = 0.45;
    _card.layer.shadowRadius = 24;
    _card.layer.shadowOffset = CGSizeMake(0, 10);
    _card.alpha = 0;
    [self.view addSubview:_card];

    _titleLabel = [self labelWithFont:[UIFont systemFontOfSize:17 weight:UIFontWeightSemibold] color:[MTTheme text]];
    _bodyLabel = [self labelWithFont:[UIFont systemFontOfSize:14 weight:UIFontWeightRegular] color:[MTTheme textDim]];
    _counterLabel = [self labelWithFont:[UIFont systemFontOfSize:11 weight:UIFontWeightMedium] color:[MTTheme textDim]];
    _counterLabel.alpha = 0.6;
    [_card addSubview:_titleLabel];
    [_card addSubview:_bodyLabel];
    [_card addSubview:_counterLabel];

    _nextButton = [UIButton buttonWithType:UIButtonTypeSystem];
    // 按钮用中性灰：主题 accent 在 MT 黑主题下是近白色，白底+白字完全看不见
    _nextButton.backgroundColor = [UIColor colorWithWhite:0.27 alpha:1.0];
    _nextButton.layer.borderWidth = 1.0 / [UIScreen mainScreen].scale;
    _nextButton.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.14].CGColor;
    [_nextButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _nextButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    _nextButton.layer.cornerRadius = 12;
    _nextButton.layer.cornerCurve = kCACornerCurveContinuous;
    [_nextButton addTarget:self action:@selector(nextTapped) forControlEvents:UIControlEventTouchUpInside];
    [_card addSubview:_nextButton];

    _optionsBox = [[UIView alloc] initWithFrame:CGRectZero];
    [_card addSubview:_optionsBox];

    // 4) 右上角「跳过教程」
    _skipButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _skipButton.backgroundColor = [UIColor colorWithWhite:0 alpha:0.42];
    [_skipButton setTitle:@"跳过教程" forState:UIControlStateNormal];
    [_skipButton setImage:[UIImage systemImageNamed:@"forward.end.fill"] forState:UIControlStateNormal];
    _skipButton.tintColor = [UIColor colorWithWhite:1 alpha:0.85];
    [_skipButton setTitleColor:[UIColor colorWithWhite:1 alpha:0.85] forState:UIControlStateNormal];
    _skipButton.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    _skipButton.layer.cornerRadius = 15;
    _skipButton.layer.cornerCurve = kCACornerCurveContinuous;
    _skipButton.imageEdgeInsets = UIEdgeInsetsMake(0, 0, 0, 6);
    _skipButton.contentEdgeInsets = UIEdgeInsetsMake(0, 12, 0, 12);
    _skipButton.alpha = 0;
    [_skipButton addTarget:self action:@selector(skipTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_skipButton];

    // 进入第一步
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self enterStep:0];
    });
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    _maskLayer.frame = self.view.bounds;
    CGFloat top = 0;
    if (@available(iOS 11.0, *)) top = self.view.safeAreaInsets.top;
    CGFloat w = 104, h = 30;
    _skipButton.frame = CGRectMake(self.view.bounds.size.width - w - 12, MAX(top, 20) + 6, w, h);
    _skipButton.layer.cornerRadius = h / 2.0;
}

- (UIImage *)imageWithColor:(UIColor *)c {
    CGRect r = CGRectMake(0, 0, 8, 8);
    UIGraphicsBeginImageContextWithOptions(r.size, NO, 0);
    [c setFill];
    UIRectFill(r);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return [img resizableImageWithCapInsets:UIEdgeInsetsZero];
}

- (UILabel *)labelWithFont:(UIFont *)f color:(UIColor *)c {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectZero];
    l.font = f;
    l.textColor = c;
    l.numberOfLines = 0;
    return l;
}

#pragma mark - 步骤推进

- (NSDictionary *)currentStep { return (self.idx < (NSInteger)self.steps.count) ? self.steps[self.idx] : nil; }

- (NSInteger)nextVisibleIndexFrom:(NSInteger)i {
    NSInteger j = i;
    while (j < (NSInteger)self.steps.count) {
        NSString *ch = self.steps[j][@"chapter"];
        if (![self.muted containsObject:ch]) return j;
        j++;
    }
    return (NSInteger)self.steps.count;
}

- (void)enterStep:(NSInteger)i {
    self.idx = [self nextVisibleIndexFrom:i];
    if (self.idx >= (NSInteger)self.steps.count) { [self finish:YES]; return; }
    NSDictionary *st = self.currentStep;

    // 让宿主把界面准备到位（开侧栏、进 iCloud 目录…）
    NSString *action = st[@"action"];
    if (action.length && [self.host respondsToSelector:@selector(mtTutorialPerform:)]) {
        [self.host mtTutorialPerform:action];
    }
    // 侧栏滑出 / 目录跳转要时间，等一拍再量坐标
    CGFloat wait = action.length ? 0.42 : 0.02;
    __weak typeof(self) ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [ws applyStep:st];
    });
}

- (CGRect)targetRectForStep:(NSDictionary *)st {
    // 整屏放行：教程此刻要让用户去操作下面那个界面，遮罩不能挡
    if ([st[@"fullPass"] boolValue]) return self.view.bounds;
    NSString *anchor = st[@"anchor"];
    if (!anchor.length) return CGRectNull;
    if (![self.host respondsToSelector:@selector(mtTutorialRectForAnchor:)]) return CGRectNull;
    CGRect r = [self.host mtTutorialRectForAnchor:anchor];
    if (CGRectIsNull(r) || r.size.width < 2 || r.size.height < 2) return CGRectNull;
    r = CGRectInset(r, -8, -8);
    r = CGRectIntersection(r, CGRectInset(self.view.bounds, 4, 4));
    if (r.size.width < 8 || r.size.height < 8) return CGRectNull;
    return r;
}

- (void)applyStep:(NSDictionary *)st {
    if (!st) return;
    CGRect hole = [self targetRectForStep:st];

    // ── 先按新步骤量一遍尺寸（不落地），算完再一次性上屏
    CGFloat pad = 18;
    CGFloat cw = MIN(self.view.bounds.size.width - 36, 372);
    CGFloat bodyW = cw - pad * 2;
    NSArray *opts = st[@"options"];
    BOOL hasOpts = [opts isKindOfClass:[NSArray class]] && opts.count > 0;

    NSAttributedString *newBody = [self attributedBody:st[@"body"] width:bodyW];
    CGSize bodySize = [newBody boundingRectWithSize:CGSizeMake(bodyW, CGFLOAT_MAX)
                                            options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
                                            context:nil].size;
    CGFloat bodyH = ceil(bodySize.height);
    CGFloat titleH = 22;
    CGFloat y = pad + titleH + 8 + bodyH;
    CGFloat contentBottom;
    if (hasOpts) {
        y += 16;
        contentBottom = y + opts.count * 52 + (opts.count - 1) * 10;
    } else {
        y += 20;
        contentBottom = y + 46;
    }
    contentBottom += 12 + 14;      // 步骤计数
    CGFloat cardH = contentBottom + pad;
    cw = MAX(220, cw);

    // ── 卡片位置：优先在目标下方，放不下翻到上方
    CGRect safe = self.view.bounds;
    if (@available(iOS 11.0, *)) safe = UIEdgeInsetsInsetRect(self.view.bounds, self.view.safeAreaInsets);
    CGFloat margin = 26;
    CGFloat cx = MAX(12, MIN(CGRectGetMidX(self.view.bounds) - cw / 2.0, CGRectGetWidth(self.view.bounds) - cw - 12));
    CGFloat cy;
    if ([st[@"fullPass"] boolValue]) {
        cy = CGRectGetMaxY(safe) - cardH - 8;
    } else if (CGRectIsNull(hole)) {
        cy = CGRectGetMidY(safe) - cardH / 2.0;
    } else if (CGRectGetMaxY(hole) + margin + cardH <= CGRectGetMaxY(safe) - 12) {
        cy = CGRectGetMaxY(hole) + margin;
    } else if (CGRectGetMinY(hole) - margin - cardH >= CGRectGetMinY(safe) + 12) {
        cy = CGRectGetMinY(hole) - margin - cardH;
    } else {
        cy = CGRectGetMidY(safe) - cardH / 2.0;
    }
    CGRect cardFrame = CGRectMake(cx, cy, cw, cardH);

    // ── 内容落地（旧内容已淡出后再调用）
    __weak typeof(self) ws = self;
    void (^applyContent)(void) = ^{
        __strong typeof(ws) self = ws;
        if (!self) return;
        self->_titleLabel.text = st[@"title"];
        self->_titleLabel.frame = CGRectMake(pad, pad, bodyW, titleH);
        self->_bodyLabel.attributedText = newBody;
        self->_bodyLabel.frame = CGRectMake(pad, pad + titleH + 8, bodyW, bodyH);

        for (UIView *v in self->_optionsBox.subviews) [v removeFromSuperview];
        CGFloat y2 = pad + titleH + 8 + bodyH;
        if (hasOpts) {
            y2 += 16;
            __block CGFloat oy = 0;
            [opts enumerateObjectsUsingBlock:^(NSDictionary *o, NSUInteger i, BOOL *stop) {
                UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
                b.frame = CGRectMake(0, oy, bodyW, 52);
                b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06];
                b.layer.cornerRadius = 12;
                b.layer.cornerCurve = kCACornerCurveContinuous;
                b.layer.borderWidth = 1.0 / [UIScreen mainScreen].scale;
                b.layer.borderColor = [[MTTheme accent] colorWithAlphaComponent:0.55].CGColor;
                b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
                b.contentEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 14);

                NSMutableAttributedString *t = [[NSMutableAttributedString alloc] initWithString:o[@"title"]
                    attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold],
                                 NSForegroundColorAttributeName: [MTTheme text]}];
                if ([o[@"hint"] length]) {
                    [t appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"\n%@", o[@"hint"]]
                        attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:12],
                                     NSForegroundColorAttributeName: [MTTheme textDim]}]];
                }
                [b setAttributedTitle:t forState:UIControlStateNormal];
                b.titleLabel.numberOfLines = 2;
                b.titleLabel.textAlignment = NSTextAlignmentLeft;
                b.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
                b.tag = (NSInteger)i;
                [b addTarget:self action:@selector(optionTapped:) forControlEvents:UIControlEventTouchUpInside];
                [self->_optionsBox addSubview:b];
                oy += 52 + 10;
            }];
            self->_optionsBox.frame = CGRectMake(pad, y2, bodyW, opts.count * 52 + (opts.count - 1) * 10);
            y2 = CGRectGetMaxY(self->_optionsBox.frame);
            self->_nextButton.hidden = YES;
        } else {
            self->_optionsBox.frame = CGRectZero;
            self->_nextButton.hidden = NO;
            y2 += 20;
            self->_nextButton.frame = CGRectMake(pad, y2, bodyW, 46);
            NSString *t = st[@"next"] ?: ([st[@"interactive"] boolValue] ? @"我已完成，下一步" : @"下一步");
            if (self.idx == (NSInteger)self.steps.count - 1) t = @"开始使用";
            [self->_nextButton setTitle:t forState:UIControlStateNormal];
            y2 = CGRectGetMaxY(self->_nextButton.frame);
        }
        self->_counterLabel.text = [NSString stringWithFormat:@"第 %ld 步 · %@", (long)(self.idx + 1), st[@"chapter"] ?: @""];
        self->_counterLabel.frame = CGRectMake(pad, y2 + 12, bodyW, 14);
    };

    BOOL first = (_card.alpha < 0.01);
    if (first) {
        self.hole = hole;
        [self setSpotlight:hole animateFrom:CGRectNull];
        applyContent();
        _card.frame = cardFrame;
        _card.transform = CGAffineTransformConcat(CGAffineTransformMakeTranslation(0, 18), CGAffineTransformMakeScale(0.96, 0.96));
        [UIView animateWithDuration:0.30 animations:^{
            self->_dim.alpha = 1;
            self->_skipButton.alpha = 1;
        }];
        [UIView animateWithDuration:0.66 delay:0.05 usingSpringWithDamping:0.80 initialSpringVelocity:0.45
                            options:UIViewAnimationOptionAllowUserInteraction animations:^{
            self->_card.alpha = 1;
            self->_card.transform = CGAffineTransformIdentity;
        } completion:nil];
    } else {
        // 旧内容先淡出（0.12s）→ 洞开始形变 → 卡片弹簧重排 → 新内容淡入
        [self setSpotlight:hole animateFrom:self.hole];
        self.hole = hole;
        [UIView animateWithDuration:0.12 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
            self->_titleLabel.alpha = 0;
            self->_bodyLabel.alpha = 0;
            self->_optionsBox.alpha = 0;
            self->_nextButton.alpha = 0;
            self->_counterLabel.alpha = 0;
        } completion:^(BOOL f) {
            applyContent();
            [UIView animateWithDuration:0.46 delay:0 usingSpringWithDamping:0.84 initialSpringVelocity:0.4
                                options:UIViewAnimationOptionAllowUserInteraction animations:^{
                ws.card.frame = cardFrame;
            } completion:nil];
            [UIView animateWithDuration:0.26 delay:0.04 options:UIViewAnimationOptionCurveEaseOut animations:^{
                self->_titleLabel.alpha = 1;
                self->_bodyLabel.alpha = 1;
                self->_optionsBox.alpha = 1;
                self->_nextButton.alpha = 1;
                self->_counterLabel.alpha = 0.6;
            } completion:nil];
        }];
    }
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
}

- (NSAttributedString *)attributedBody:(NSString *)body width:(CGFloat)w {
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.lineSpacing = 5;
    ps.paragraphSpacing = 4;
    return [[NSAttributedString alloc] initWithString:body ?: @"" attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:14],
        NSForegroundColorAttributeName: [MTTheme textDim],
        NSParagraphStyleAttributeName: ps
    }];
}

#pragma mark - 洞与光晕

- (CGPathRef)pathForRect:(CGRect)r full:(CGRect)full CF_RETURNS_RETAINED {
    CGMutablePathRef p = CGPathCreateMutable();
    CGPathAddRect(p, NULL, full);
    if (!CGRectIsNull(r) && r.size.width > 1) {
        CGPathAddRoundedRect(p, NULL, r, 16, 16);
    }
    return p;
}

- (void)setSpotlight:(CGRect)r animateFrom:(CGRect)from {
    CGRect full = self.view.bounds;
    gWindow.passRect = r;
    CGPathRef newPath = [self pathForRect:r full:full];
    CGPathRef oldPath = [self pathForRect:(CGRectIsNull(from) ? r : from) full:full];

    _maskLayer.path = newPath;
    if (!CGRectIsNull(from)) {
        CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"path"];
        a.fromValue = (__bridge id)oldPath;
        a.toValue = (__bridge id)newPath;
        a.duration = 0.52;
        a.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.22 :1.0 :0.36 :1.0];
        [_maskLayer addAnimation:a forKey:@"hole"];
    } else {
        // 从无到有：洞从圆心扩散开
        _maskLayer.path = newPath;
        CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"path"];
        CGRect seed = CGRectIsNull(r) ? full : CGRectInset(r, r.size.width / 2.0, r.size.height / 2.0);
        a.fromValue = (__bridge id)[self pathForRect:seed full:full];
        a.toValue = (__bridge id)newPath;
        a.duration = 0.5;
        a.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.2 :0.9 :0.3 :1.0];
        [_maskLayer addAnimation:a forKey:@"holeIn"];
    }
    CGPathRelease(newPath);
    CGPathRelease(oldPath);

    // 光晕跟随（整屏放行时不需要圈）
    if (CGRectIsNull(r) || CGRectEqualToRect(CGRectIntegral(r), CGRectIntegral(self.view.bounds))) {
        [CATransaction begin];
        [CATransaction setAnimationDuration:0.3];
        _ring.opacity = 0;
        _halo.opacity = 0;
        [CATransaction commit];
        return;
    }
    CGPathRef rp = CGPathCreateWithRoundedRect(CGRectInset(r, -1, -1), 17, 25, NULL);
    _ring.path = rp;
    _halo.path = rp;
    CGPathRelease(rp);

    [CATransaction begin];
    [CATransaction setAnimationDuration:0.5];
    _ring.opacity = 1;
    _halo.opacity = 1;
    [CATransaction commit];

    if (![_ring animationForKey:@"breathe"]) {
        CABasicAnimation *b = [CABasicAnimation animationWithKeyPath:@"opacity"];
        b.fromValue = @0.55;
        b.toValue = @1.0;
        b.duration = 1.35;
        b.autoreverses = YES;
        b.repeatCount = HUGE_VALF;
        b.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [_ring addAnimation:b forKey:@"breathe"];
    }
}

#pragma mark - 交互

- (void)swallowTap {}

- (void)nextTapped {
    if (self.animating) return;
    self.animating = YES;
    NSNumber *g = self.currentStep[@"goto"];
    NSInteger n = g ? [g integerValue] : self.idx + 1;
    __weak typeof(self) ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.08 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        ws.animating = NO;
        [ws enterStep:n];
    });
}

- (void)optionTapped:(UIButton *)b {
    NSDictionary *opt = self.currentStep[@"options"][b.tag];
    NSString *jump = opt[@"jump"];
    NSInteger start = 0;
    for (NSInteger i = self.idx + 1; i < (NSInteger)self.steps.count; i++) {
        if ([self.steps[i][@"chapter"] hasPrefix:jump]) { start = i; break; }
    }
    NSLog(@"[tutorial] branch -> %@ (step %ld)", jump, (long)start);
    [self enterStep:start];
}

- (void)skipTapped {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"跳过教程"
        message:@"只跳过这一块，还是整个退出？" preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"退出整个教程" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [self finish:NO];
    }]];
    NSString *chapter = self.currentStep[@"chapter"] ?: @"";
    [ac addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"仅跳过「%@」的引导", chapter]
                                          style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        if (chapter.length) [self.muted addObject:chapter];
        NSInteger n = [self nextVisibleIndexFrom:self.idx + 1];
        if (n >= (NSInteger)self.steps.count) { [self finish:YES]; return; }
        [self enterStep:n];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    ac.popoverPresentationController.sourceView = _skipButton;
    ac.popoverPresentationController.sourceRect = _skipButton.bounds;
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)finish:(BOOL)completed {
    _skipButton.userInteractionEnabled = NO;
    [UIView animateWithDuration:0.26 animations:^{
        self->_card.alpha = 0;
        self->_card.transform = CGAffineTransformTranslate(CGAffineTransformMakeScale(0.96, 0.96), 0, 12);
        self->_dim.alpha = 1;
        self->_skipButton.alpha = 0;
        self->_ring.opacity = 0;
        self->_halo.opacity = 0;
        self->_maskLayer.path = [self pathForRect:CGRectNull full:self.view.bounds];
    } completion:^(BOOL f) {
        void (^cb)(BOOL) = self.onFinish;
        if (cb) cb(completed);
    }];
}

// 动画期间 mask 的 path 会被 CA 覆盖，finish 里需要一份干净的全屏路径
- (CGPathRef)fullPath CF_RETURNS_RETAINED {
    CGMutablePathRef p = CGPathCreateMutable();
    CGPathAddRect(p, NULL, self.view.bounds);
    return p;
}

@end

#pragma mark - 教程内容

@implementation MTTutorial

+ (BOOL)isRunning { return gWindow != nil; }

+ (NSString *)appVersion {
    NSString *v = [[NSBundle mainBundle] infoDictionary][@"CFBundleShortVersionString"];
    return v ?: @"1.2.0";
}

+ (void)noteLaunchedVersion {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if (![d objectForKey:kSeenVersion]) [d setObject:[self appVersion] forKey:kSeenVersion];
}

+ (BOOL)versionLess:(NSString *)a than:(NSString *)b {
    NSArray *x = [a componentsSeparatedByString:@"."], *y = [b componentsSeparatedByString:@"."];
    for (NSUInteger i = 0; i < MAX(x.count, y.count); i++) {
        NSInteger xi = i < x.count ? [x[i] integerValue] : 0;
        NSInteger yi = i < y.count ? [y[i] integerValue] : 0;
        if (xi != yi) return xi < yi;
    }
    return NO;
}

+ (NSString *)autoTutorialID {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if (![d boolForKey:kWelcomeDone]) return @"newbie";
    NSString *seen = [d stringForKey:kSeenVersion];
    if (seen.length && [self versionLess:seen than:@"1.2.0"] && ![d boolForKey:kUpgradeDone]) return @"upgrade_112";
    return nil;
}

+ (void)markAutoShown:(NSString *)tid {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([tid isEqualToString:@"newbie"]) [d setBool:YES forKey:kWelcomeDone];
    if ([tid isEqualToString:@"upgrade_112"]) [d setBool:YES forKey:kUpgradeDone];
    // 只有自动教程才推进「已见版本」，手动重看速览不该把升级提醒吃掉
    if ([tid isEqualToString:@"newbie"] || [tid isEqualToString:@"upgrade_112"]) {
        [d setObject:[self appVersion] forKey:kSeenVersion];
    }
    [d synchronize];
}

#pragma mark 入口

+ (void)presentChooserFrom:(UIViewController *)vc host:(id<MTTutorialHost>)host {
    if (gWindow) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"使用教程"
        message:@"想看哪一段？每个教程都可以随时跳过。" preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"新手引导（含安卓版对照）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self start:@"newbie" host:host];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"从 1.0 升级到 1.2 有什么新东西" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self start:@"upgrade_112" host:host];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"扩展与 iCloud 速览" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self start:@"quick_ext" host:host];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    ac.popoverPresentationController.sourceView = vc.view;
    ac.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(vc.view.bounds), CGRectGetMaxY(vc.view.bounds) - 40, 1, 1);
    [vc presentViewController:ac animated:YES completion:nil];
}

+ (void)start:(NSString *)tid host:(id<MTTutorialHost>)host {
    if (gWindow) return;
    NSArray *steps = [self stepsForTutorial:tid];
    if (!steps.count) return;
    NSLog(@"[tutorial] start %@ (%lu steps)", tid, (unsigned long)steps.count);

    MTGuideWindow *win = nil;
    if (@available(iOS 13.0, *)) {
        UIWindowScene *scene = nil;
        for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
            if ([s isKindOfClass:[UIWindowScene class]] && s.activationState == UISceneActivationStateForegroundActive) { scene = (UIWindowScene *)s; break; }
        }
        if (!scene) {
            for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
                if ([s isKindOfClass:[UIWindowScene class]]) { scene = (UIWindowScene *)s; break; }
            }
        }
        win = [[MTGuideWindow alloc] initWithWindowScene:scene];
        win.frame = scene.coordinateSpace.bounds;
    } else {
        win = [[MTGuideWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    }
    win.windowLevel = UIWindowLevelAlert + 1;
    win.backgroundColor = [UIColor clearColor];
    win.rootViewController = [[UIViewController alloc] init];
    win.passRect = CGRectNull;

    MTGuideVC *vc = [[MTGuideVC alloc] init];
    vc.steps = steps;
    vc.tid = tid;
    vc.host = host;
    vc.onFinish = ^(BOOL completed) {
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        // 关键：无论「走完」还是「退出整个教程」，都记账，开屏不再自动弹（手动入口仍可重看）
        [[self class] markAutoShown:tid];
        [d setObject:@(completed) forKey:[NSString stringWithFormat:kDoneFmt, tid]];
        [d synchronize];
        UIWindow *dying = gWindow;
        [dying setHidden:YES];
        dying.rootViewController = nil;
        gWindow = nil;
        gRunner = nil;
        // 教程窗口曾经是 keyWindow，收尾要把键盘/状态栏还给主窗口
        UIWindow *back = nil;
        for (UIWindow *w in [UIApplication sharedApplication].windows) {
            if (w == dying || w.hidden || w.windowLevel >= UIWindowLevelAlert) continue;
            if (w.isKeyWindow) { back = w; break; }
            if (!back || w.windowLevel > back.windowLevel) back = w;
        }
        [back makeKeyWindow];
        NSLog(@"[tutorial] end %@ completed=%d", tid, completed);
    };
    win.rootViewController = vc;
    [win makeKeyAndVisible];
    gWindow = win;
}


+ (void)markCompleted:(NSString *)tid { [[NSUserDefaults standardUserDefaults] setBool:YES forKey:[NSString stringWithFormat:kDoneFmt, tid]]; }


#pragma mark - 三套教程的步骤

+ (NSArray<NSDictionary *> *)stepsForTutorial:(NSString *)tid {
    if ([tid isEqualToString:@"newbie"]) return [self newbieSteps];
    if ([tid isEqualToString:@"upgrade_112"]) return [self upgradeSteps];
    if ([tid isEqualToString:@"quick_ext"]) return [self quickSteps];
    return @[];
}

+ (NSArray<NSDictionary *> *)newbieSteps {
    NSMutableArray *a = [NSMutableArray array];

    // ── 第 0 步：先问一句
    [a addObject:@{@"chapter": @"开始", @"anchor": @"",
        @"title": @"先问一句：你用过安卓版 MT 吗？",
        @"body": @"接下来会把界面挖空、一步步指给你看，右上角随时能「跳过教程」。\n\n先告诉我你的情况，我按情况安排内容。",
        @"options": @[@{@"title": @"用过安卓 MT", @"hint": @"我只讲 iOS 版不一样的地方", @"jump": @"安卓对照"},
                      @{@"title": @"没用过，第一次用", @"hint": @"从侧栏开始逐个功能走一遍", @"jump": @"新手起步"}]}];

    // ── 用过安卓：只讲差异，并把差异点各操作一次
    [a addObject:MTStep(@"安卓对照 · 侧栏", @"hamburger",
        @"侧栏还在左上角",
        @"安卓版从屏幕左缘拉出抽屉，iOS 版一样：点左上角三条杠，或者从左侧边缘右滑。\n里面是本地存储、工具、扩展、偏好设置四块，顺序和安卓版接近。")];
    [a addObject:MTStep(@"安卓对照 · 顶栏", @"topbar",
        @"路径合并进了顶栏",
        @"安卓版路径在文件列表上方单独一行；iOS 版把它并进顶栏：左边当前路径（点一下可复制），中间是「x 个文件夹 · y 个文件」，右边三点。")];
    [a addObject:MTStep(@"安卓对照 · 列表", @"pane",
        @"点按打开，长按出菜单 —— 和安卓一样",
        @"唯一差别是长按菜单的形态：iOS 版默认是系统原生的两列卡片，顺序、图标和安卓版对齐。想换回安卓的单列弹出菜单，去「设置 → 菜单样式」。\n\n现在长按任意一个文件试试。")];
    [a addObject:MTStep(@"安卓对照 · 三点", @"more",
        @"三点菜单管的是「整个目录」",
        @"新建文件夹、新建文件、排序、显示隐藏文件、全选、粘贴 —— 安卓版散在右上角和底部，iOS 版集中在这一个菜单里。")];
    [a addObject:MTStep(@"安卓对照 · 底栏", @"toolbar",
        @"底栏只在多选时变形",
        @"不选文件时底栏是常用工具；选中文件后变成批量操作（复制、移动、删除、压缩）。安卓版也是这样。")];

    // 返回指示器：安卓那根跟手的箭头是内置的，这里开设置页让用户真操作一次
    NSMutableDictionary *arrow = [MTStep(@"返回指示器", @"",
        @"自带安卓同款返回箭头",
        @"不用装插件：从屏幕左缘往右滑，会跟手拉出一条曲线 + 箭头，松手返回上一级。\n\n已经帮你打开设置页，把开关打开、拖一下高度和箭头大小的滑块试试。") mutableCopy];
    arrow[@"action"] = @"openBackIndicator";
    arrow[@"fullPass"] = @YES;
    arrow[@"interactive"] = @YES;

    [a addObject:arrow];

    NSInteger androidEnd = a.count;
    NSMutableDictionary *androidEndStep = [MTStep(@"安卓对照 · 收尾", @"",
        @"和安卓版真正的三处不同",
        @"① 「我的 iPhone」和「iCloud 云盘」是两个独立入口 —— iOS 沙盒里没有 /sdcard 这种统一根，越狱后才看得到 /var。\n② 扩展是 iOS 版独有的，安卓版没有扩展市场。\n③ 返回指示器是内置的，不用另装插件。") mutableCopy];
    androidEndStep[@"action"] = @"closeTutorialModal";
    [a addObject:androidEndStep];

    // ── 没用过：逐个功能引导一次
    NSMutableDictionary *s1 = [MTStep(@"新手起步 · 侧栏", @"side:我的 iPhone",
        @"侧栏：从这里进两个存储",
        @"左边滑出的侧栏，「我的 iPhone」是 App 自己的沙盒目录；下面「iCloud 云盘」是真实的 iCloud Drive。越狱机器还会有「内部储存」，能直接进 /var/mobile。") mutableCopy];
    s1[@"action"] = @"openSidebar";
    [a addObject:s1];

    [a addObject:MTStep(@"新手起步 · iCloud", @"side:iCloud 云盘",
        @"iCloud 云盘是独立入口",
        @"它读的是你 iCloud Drive 的真实目录，未下载的文件会显示成灰色 + 云朵，并带云端真实大小。点一下就开始下载。")];

    NSMutableDictionary *s3 = [MTStep(@"新手起步 · 列表", @"pane",
        @"点按打开，长按出菜单",
        @"点一下文件/文件夹是打开；长按弹出操作菜单（复制、移动、删除、重命名、压缩、属性…）。多选可以用顶栏三点里的「全选」，或者长按后进入多选。") mutableCopy];
    s3[@"action"] = @"closeSidebar";
    [a addObject:s3];

    [a addObject:MTStep(@"新手起步 · 顶栏", @"topbar",
        @"顶栏 = 路径 + 统计 + 三点",
        @"点路径可以复制当前目录；中间告诉你这个目录有几个文件夹、几个文件；右边三点是目录级操作。")];
    [a addObject:MTStep(@"新手起步 · 三点", @"more",
        @"三点菜单里的常用项",
        @"新建文件夹 / 新建文件 / 排序 / 显示隐藏文件 / 全选 / 粘贴。文件管理里最常用的都在这。")];
    [a addObject:MTStep(@"新手起步 · 底栏", @"toolbar",
        @"底栏：常用工具 + 多选批量",
        @"平时是书签、压缩、搜索这些常用入口；一旦勾选了文件，就切换成批量操作条。")];

    // 返回指示器：新手分支也给一步
    NSMutableDictionary *arrow2 = [MTStep(@"返回指示器", @"",
        @"自带安卓同款返回箭头",
        @"不用装插件：从屏幕左缘往右滑，会跟手拉出一条曲线 + 箭头，松手返回上一级。\n\n已经帮你打开设置页，把开关打开、拖一下高度和箭头大小的滑块试试。") mutableCopy];
    arrow2[@"action"] = @"openBackIndicator";
    arrow2[@"fullPass"] = @YES;
    arrow2[@"interactive"] = @YES;
    [a addObject:arrow2];

    // ── 共用收尾
    NSMutableDictionary *end = [MTStep(@"完成", @"",
        @"就这些，去用吧",
        @"忘了哪一步，随时回到侧栏左上角的安卓机器人 →「使用教程」重新看一遍；也可以只看「扩展与 iCloud 速览」。") mutableCopy];
    end[@"action"] = @"closeTutorialModal";
    [a addObject:end];
    NSInteger endIdx = a.count - 1;

    // 两条分支各自的最后一步 goto 到收尾
    NSMutableDictionary *ae = [a[androidEnd - 1] mutableCopy];
    ae[@"goto"] = @(endIdx);
    a[androidEnd - 1] = ae;

    NSMutableDictionary *fe = [a[endIdx - 1] mutableCopy];
    fe[@"goto"] = @(endIdx);
    a[endIdx - 1] = fe;

    // 提问里的 jump 指的是 chapter 名，这里把 chapter 名对上「安卓对照」「新手起步」
    return a;
}

+ (NSArray<NSDictionary *> *)upgradeSteps {
    NSMutableArray *a = [NSMutableArray array];

    NSMutableDictionary *s1 = [MTStep(@"扩展市场", @"side:扩展市场",
        @"1.2 最大的变化：扩展市场",
        @"侧栏「工具 → 扩展市场」。里面能装扩展：解压增强、代码编辑器、液态玻璃引擎……装完会出现在侧栏下面的「扩展」分类里。") mutableCopy];
    s1[@"action"] = @"openSidebar";
    [a addObject:s1];

    NSMutableDictionary *s2 = [MTStep(@"扩展市场", @"",
        @"这一步请真的装一个",
        @"点开扩展市场，随便装一个（推荐「液态玻璃引擎」），装好回到这里点下一步。装扩展不需要重启 App。") mutableCopy];
    s2[@"interactive"] = @YES;
    [a addObject:s2];

    NSMutableDictionary *s3 = [MTStep(@"扩展", @"side:扩展",
        @"装完的扩展在侧栏这里",
        @"侧栏「扩展」分类按扩展自己声明的分组排列，点进去就是它的设置页；在「设置 → 扩展」里还能停用、卸载、看它的 dylib 是否加载成功。") mutableCopy];
    s3[@"action"] = @"openSidebar";
    [a addObject:s3];

    [a addObject:MTStep(@"iCloud", @"side:iCloud 云盘",
        @"新功能：iCloud 云盘",
        @"以前只能看本地文件，现在侧栏直接有「iCloud 云盘」—— 读到的是 iCloud Drive 真实目录，可以下载、上传、重命名、删除、分享。")];

    NSMutableDictionary *s5 = [MTStep(@"iCloud", @"pane",
        @"灰色的 = 还没下载到本地",
        @"未下载的文件是灰色 + 云朵图标，大小显示的是云端真实体积（不是那个 161B 的 .icloud 占位）。点一下开始下载，底部有进度条。") mutableCopy];
    s5[@"action"] = @"goICloud";
    [a addObject:s5];

    [a addObject:MTStep(@"iCloud", @"pane",
        @"新增长按项：上传到 iCloud（并删除本地文件）",
        @"在 iCloud 目录里长按一个「已下载」的文件，菜单最上面会多出这一项：确认内容已在云端后释放本地副本，腾出空间。\n\n只对已下载的文件出现，没下载的不会显示 —— 避免误操作。")];

    // 返回指示器：升级教程也带一步
    NSMutableDictionary *arrow = [MTStep(@"返回指示器", @"",
        @"自带安卓同款返回箭头",
        @"不用装插件：从屏幕左缘往右滑，会跟手拉出一条曲线 + 箭头，松手返回上一级。\n\n已经帮你打开设置页，把开关打开、拖一下高度和箭头大小的滑块试试。") mutableCopy];
    arrow[@"action"] = @"openBackIndicator";
    arrow[@"fullPass"] = @YES;
    arrow[@"interactive"] = @YES;

    [a addObject:arrow];

    NSMutableDictionary *upEnd = [MTStep(@"完成", @"",
        @"1.0 → 1.2 就这些",
        @"扩展生态、iCloud 真实目录、上传后删本地、返回指示器内置、压缩引擎三重化。侧栏安卓机器人 →「使用教程」随时能重看。") mutableCopy];
    upEnd[@"action"] = @"closeTutorialModal";
    [a addObject:upEnd];
    return a;
}

+ (NSArray<NSDictionary *> *)quickSteps {
    NSMutableArray *a = [NSMutableArray array];
    NSMutableDictionary *s1 = [MTStep(@"扩展市场", @"side:扩展市场",
        @"扩展市场：装扩展的地方",
        @"侧栏「工具 → 扩展市场」。扩展是 iOS 版独有的能力，能给文件管理器加解压算法、编辑器、界面引擎。") mutableCopy];
    s1[@"action"] = @"openSidebar";
    [a addObject:s1];

    NSMutableDictionary *s2 = [MTStep(@"扩展市场", @"",
        @"装一个试试",
        @"挑一个装上，不用重启，回侧栏就能看到新分类。") mutableCopy];
    s2[@"interactive"] = @YES;
    [a addObject:s2];

    [a addObject:MTStep(@"iCloud", @"side:iCloud 云盘",
        @"iCloud 云盘：真实目录",
        @"侧栏这个入口读的是 iCloud Drive 本身。灰色文件是云端未下载，点一下即下载，显示的是云端真实大小。")];

    NSMutableDictionary *s4 = [MTStep(@"iCloud", @"pane",
        @"长按已下载的文件",
        @"菜单里有「上传到 iCloud（并删除对应的本地文件）」：确认云端有副本后释放本地空间。") mutableCopy];
    s4[@"action"] = @"goICloud";
    [a addObject:s4];
    return a;
}

@end
