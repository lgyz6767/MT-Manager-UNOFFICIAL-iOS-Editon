#import "MTProgressHUD.h"
#import "MTTheme.h"

@interface MTProgressHUD ()
@property (nonatomic, strong) UIView *hud;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) UIView *barBg;
@property (nonatomic, strong) UIView *bar;
@end

@implementation MTProgressHUD

+ (instancetype)shared {
    static MTProgressHUD *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [[self alloc] init]; });
    return s;
}

- (UIWindow *)keyWindow {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows) {
            if (w.isKeyWindow) return w;
        }
    }
    return nil;
}

- (void)showWithTitle:(NSString *)title {
    UIWindow *win = [self keyWindow];
    if (!win) return;
    [self hide];
    UIView *hud = [[UIView alloc] initWithFrame:CGRectMake(0, 0, MIN(win.bounds.size.width - 48, 400), 132)];
    hud.backgroundColor = [UIColor colorWithRed:0.16 green:0.16 blue:0.16 alpha:0.97];
    hud.layer.cornerRadius = 10;
    hud.center = CGPointMake(win.bounds.size.width / 2, win.bounds.size.height / 2);

    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(18, 16, hud.bounds.size.width - 36, 22)];
    t.font = [UIFont boldSystemFontOfSize:16];
    t.textColor = [MTTheme text];
    t.text = title;
    [hud addSubview:t];

    UILabel *d = [[UILabel alloc] initWithFrame:CGRectMake(18, 42, hud.bounds.size.width - 36, 18)];
    d.font = [UIFont systemFontOfSize:12];
    d.textColor = [MTTheme textDim];
    [hud addSubview:d];

    UIView *bg = [[UIView alloc] initWithFrame:CGRectMake(18, 74, hud.bounds.size.width - 36, 4)];
    bg.backgroundColor = [UIColor colorWithWhite:1 alpha:0.14];
    bg.layer.cornerRadius = 2;
    [hud addSubview:bg];

    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(18, 74, 0, 4)];
    bar.backgroundColor = [MTTheme accent];
    bar.layer.cornerRadius = 2;
    [hud addSubview:bar];

    [win addSubview:hud];
    self.hud = hud;
    self.titleLabel = t;
    self.detailLabel = d;
    self.barBg = bg;
    self.bar = bar;
}

- (void)updateDone:(NSUInteger)done total:(NSUInteger)total detail:(NSString *)detail {
    CGFloat f = total > 0 ? (CGFloat)done / (CGFloat)total : 0;
    [self updateFraction:f detail:detail];
}

- (void)updateFraction:(CGFloat)fraction detail:(NSString *)detail {
    if (!self.hud) return;
    CGFloat w = self.barBg.bounds.size.width;
    self.bar.frame = CGRectMake(18, self.barBg.frame.origin.y, w * MAX(0, MIN(1, fraction)), 4);
    self.detailLabel.text = detail ?: [NSString stringWithFormat:@"%.0f%%", fraction * 100];
}

- (void)hide {
    [self.hud removeFromSuperview];
    self.hud = nil;
}

@end
