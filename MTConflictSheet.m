//
//  MTConflictSheet.m
//

#import "MTConflictSheet.h"
#import "MTTheme.h"

@interface _MTConflictCard : UIView
@property (nonatomic, copy) void (^onDecision)(MTConflictDecision, BOOL);
@property (nonatomic, strong) UISwitch *allSwitch;
@property (nonatomic, strong) UIView *mask;
@end

@implementation _MTConflictCard

- (instancetype)initWithName:(NSString *)name folder:(NSString *)folder isDir:(BOOL)isDir canMerge:(BOOL)canMerge remaining:(NSUInteger)remaining {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;

    self.backgroundColor = [MTTheme panel];
    self.layer.cornerRadius = 16;
    self.layer.masksToBounds = YES;

    UILabel *title = [UILabel new];
    title.text = [NSString stringWithFormat:@"「%@」已存在", name];
    title.font = [UIFont boldSystemFontOfSize:16];
    title.textColor = [MTTheme text];
    title.numberOfLines = 2;

    UILabel *sub = [UILabel new];
    sub.text = [NSString stringWithFormat:@"目标：%@%@", folder.lastPathComponent.length ? folder.lastPathComponent : folder,
                isDir ? @"（文件夹会被整体替换）" : @""];
    sub.font = [UIFont systemFontOfSize:12];
    sub.textColor = [MTTheme textDim];
    sub.numberOfLines = 2;

    UIView *pad = [UIView new];
    [self addSubview:pad];
    [self addSubview:title];
    [self addSubview:sub];

    UIView *rows = [UIView new];
    [self addSubview:rows];

    NSMutableArray *defs = [NSMutableArray array];
    if (canMerge) [defs addObject:@[@"合并（两边内容都保留）", @(MTConflictMerge), [MTTheme accent]]];
    [defs addObject:@[@"替换", @(MTConflictReplace), [MTTheme danger]]];
    [defs addObject:@[@"保留两者（自动改名）", @(MTConflictRename), [MTTheme text]]];
    [defs addObject:@[@"跳过", @(MTConflictSkip), [MTTheme text]]];
    CGFloat y = 0;
    NSMutableArray *rowViews = [NSMutableArray array];
    for (NSArray *d in defs) {
        UIControl *row = [UIControl new];
        row.backgroundColor = [MTTheme cell];
        UILabel *lab = [UILabel new];
        lab.text = d[0];
        lab.font = [UIFont systemFontOfSize:15];
        lab.textColor = d[2];
        lab.tag = 9101;
        [row addSubview:lab];
        row.tag = 9200 + [d[1] integerValue];
        [row addTarget:self action:@selector(rowTapped:) forControlEvents:UIControlEventTouchUpInside];
        row.frame = CGRectMake(0, y, 1, 46);
        lab.frame = CGRectMake(16, 0, 1, 46);
        [rows addSubview:row];
        [rowViews addObject:row];
        y += 46 + 0.5;
        if (d != defs.lastObject) {
            UIView *line = [UIView new];
            line.backgroundColor = [MTTheme separator];
            line.frame = CGRectMake(0, y - 0.5, 1, 0.5);
            line.tag = 9300;
            [rows addSubview:line];
        }
    }

    // 「对所有冲突项这样处理」+ 剩余项数提示
    UIView *allRow = [UIView new];
    allRow.backgroundColor = [MTTheme cell];
    _allSwitch = [UISwitch new];
    _allSwitch.onTintColor = [MTTheme accent];
    _allSwitch.transform = CGAffineTransformMakeScale(0.85, 0.85);
    UILabel *allLab = [UILabel new];
    allLab.text = remaining > 1
        ? [NSString stringWithFormat:@"对所有冲突项执行相同操作（还有 %lu 项）", (unsigned long)(remaining - 1)]
        : @"对所有冲突项执行相同操作";
    allLab.font = [UIFont systemFontOfSize:13];
    allLab.textColor = [MTTheme textDim];
    [allRow addSubview:allLab];
    [allRow addSubview:_allSwitch];
    [self addSubview:allRow];

    UIButton *cancel = [UIButton buttonWithType:UIButtonTypeSystem];
    [cancel setTitle:@"取消全部操作" forState:UIControlStateNormal];
    [cancel setTitleColor:[MTTheme textDim] forState:UIControlStateNormal];
    cancel.titleLabel.font = [UIFont systemFontOfSize:14];
    [cancel addTarget:self action:@selector(cancelTapped) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:cancel];

    CGFloat W = 320;
    pad.frame = CGRectMake(0, 0, W, 18);
    title.frame = CGRectMake(18, 18, W - 36, 22);
    if (title.numberOfLines != 1) title.frame = CGRectMake(18, 18, W - 36, 24);
    sub.frame = CGRectMake(18, CGRectGetMaxY(title.frame) + 4, W - 36, 32);
    CGFloat rowsY = CGRectGetMaxY(sub.frame) + 12;
    rows.frame = CGRectMake(0, rowsY, W, y);
    for (UIView *r in rows.subviews) {
        CGRect f = r.frame;
        if (r.tag == 9300) f.size.width = W;
        else { f.size.width = W; }
        r.frame = f;
    }
    for (UIControl *row in rowViews) {
        UILabel *lab = [row viewWithTag:9101];
        lab.frame = CGRectMake(16, 0, W - 32, 46);
    }
    allRow.frame = CGRectMake(0, CGRectGetMaxY(rows.frame) + 0.5, W, 52);
    allLab.frame = CGRectMake(18, 0, W - 18 - 70, 52);
    _allSwitch.center = CGPointMake(W - 40, 26);
    cancel.frame = CGRectMake(0, CGRectGetMaxY(allRow.frame), W, 46);

    self.frame = CGRectMake(0, 0, W, CGRectGetMaxY(cancel.frame));
    return self;
}

- (void)rowTapped:(UIControl *)row {
    NSInteger mode = row.tag - 9200;
    if (self.onDecision) self.onDecision((MTConflictDecision)mode, _allSwitch.isOn);
}

- (void)cancelTapped {
    if (self.onDecision) self.onDecision(MTConflictCancel, YES);
}

@end

@implementation MTConflictSheet

+ (void)askForName:(NSString *)name inFolder:(NSString *)folder isDir:(BOOL)isDir canMerge:(BOOL)canMerge
    remainingCount:(NSUInteger)remaining decision:(void (^)(MTConflictDecision, BOOL))decision {
    UIWindow *win = nil;
    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        if (!w.hidden && w.windowLevel >= UIWindowLevelNormal) { win = w; break; }
    }
    if (!win) { decision(MTConflictRename, NO); return; }

    UIView *host = [[UIView alloc] initWithFrame:win.bounds];
    host.backgroundColor = [UIColor colorWithWhite:0 alpha:0.5];
    host.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

    _MTConflictCard *card = [[_MTConflictCard alloc] initWithName:name folder:folder isDir:isDir canMerge:canMerge remaining:remaining];
    __block BOOL decided = NO;
    card.onDecision = ^(MTConflictDecision d, BOOL all) {
        if (decided) return;
        decided = YES;
        [UIView animateWithDuration:0.18 animations:^{
            host.alpha = 0;
        } completion:^(BOOL f) {
            [host removeFromSuperview];
        }];
        decision(d, all);
    };
    CGSize size = card.bounds.size;
    card.frame = CGRectMake((win.bounds.size.width - size.width) / 2,
                            (win.bounds.size.height - size.height) / 2,
                            size.width, size.height);
    card.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                            UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    [host addSubview:card];
    [win addSubview:host];

    host.alpha = 0;
    card.transform = CGAffineTransformMakeScale(0.96, 0.96);
    [UIView animateWithDuration:0.18 animations:^{
        host.alpha = 1;
        card.transform = CGAffineTransformIdentity;
    }];
}

@end
