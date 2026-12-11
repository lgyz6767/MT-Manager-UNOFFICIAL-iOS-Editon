#import "MTPropsPanel.h"
#import "MTRootFS.h"
#include <pwd.h>
#include <grp.h>
#import "MTTheme.h"
#import "MTMaterialRipple.h"
#import "MTAlertCenter.h"
#import "MTShell.h"
#import "MTCloudTask.h"
#import <sys/stat.h>
#import <unistd.h>
#import <pwd.h>
#import <grp.h>

#pragma mark - 行视图

@interface _MTPropRow : UIView
@property (nonatomic, strong) UILabel *keyLabel;
@property (nonatomic, strong) UILabel *valueLabel;
@end

@implementation _MTPropRow
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        CGFloat kw = 88;
        _keyLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, kw, frame.size.height)];
        _keyLabel.font = [UIFont systemFontOfSize:14];
        _keyLabel.textColor = [MTTheme textDim];
        [self addSubview:_keyLabel];
        _valueLabel = [[UILabel alloc] initWithFrame:CGRectMake(kw + 8, 0, frame.size.width - kw - 8, frame.size.height)];
        _valueLabel.font = [UIFont systemFontOfSize:14];
        _valueLabel.textColor = [MTTheme text];
        _valueLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        _valueLabel.numberOfLines = 2;
        [self addSubview:_valueLabel];
    }
    return self;
}
@end

#pragma mark - 面板

@interface _MTPropsView : UIView <UITextFieldDelegate>
@property (nonatomic, copy) NSString *path;
@property (nonatomic, strong) UIView *mask;
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIView *moreMenu;
@property (nonatomic, strong) NSMutableDictionary<NSString *, UILabel *> *values;
@property (nonatomic, strong) NSMutableArray<_MTPropRow *> *rows;
@property (nonatomic, assign) long long totalSize;
@property (nonatomic, assign) NSUInteger fileCount;
@property (nonatomic, assign) NSUInteger dirCount;
// 更多菜单里的待改字段
@property (nonatomic, copy) NSString *editKind;
@property (nonatomic, copy) void (^onChanged)(NSString *path);
@end

@implementation _MTPropsView

- (instancetype)initWithPath:(NSString *)path {
    self = [super init];
    if (self) { _path = [path copy]; _values = [NSMutableDictionary dictionary]; _rows = [NSMutableArray array]; }
    return self;
}

#pragma mark 取值

static NSString *MTTypeCharForPath(NSString *path) {
    struct stat st;
    if (lstat(path.UTF8String, &st) != 0) return @"-";
    if (S_ISDIR(st.st_mode)) return @"d";
    if (S_ISLNK(st.st_mode)) return @"l";
    if (S_ISBLK(st.st_mode)) return @"b";
    if (S_ISCHR(st.st_mode)) return @"c";
    if (S_ISSOCK(st.st_mode)) return @"s";
    if (S_ISFIFO(st.st_mode)) return @"p";
    return @"-";
}

static NSString *MTPermString(NSString *path) {
    struct stat st;
    if (stat(path.UTF8String, &st) != 0) return @"-";
    short mode = st.st_mode & 07777;
    NSString *rwx = [NSString stringWithFormat:@"%c%c%c%c%c%c%c%c%c",
                     (mode & S_IRUSR) ? 'r' : '-', (mode & S_IWUSR) ? 'w' : '-', (mode & S_IXUSR) ? 'x' : '-',
                     (mode & S_IRGRP) ? 'r' : '-', (mode & S_IWGRP) ? 'w' : '-', (mode & S_IXGRP) ? 'x' : '-',
                     (mode & S_IROTH) ? 'r' : '-', (mode & S_IWOTH) ? 'w' : '-', (mode & S_IXOTH) ? 'x' : '-'];
    NSMutableString *extra = [NSMutableString string];
    if (mode & S_ISUID) [extra appendString:@"s"];
    if (mode & S_ISGID) [extra appendString:@"g"];
    if (mode & S_ISVTX) [extra appendString:@"t"];
    NSString *base = [NSString stringWithFormat:@"%@%@", MTTypeCharForPath(path), rwx];
    NSString *oct = [NSString stringWithFormat:@"%o", (unsigned int)mode];
    return [NSString stringWithFormat:@"%@%@(%@)", base, extra, oct];
}

static NSString *MTUserNameForPath(NSString *path) {
    struct stat st;
    if (stat(path.UTF8String, &st) != 0) return @"-";
    struct passwd *pw = getpwuid(st.st_uid);
    if (pw && pw->pw_name) return [NSString stringWithUTF8String:pw->pw_name];
    return [NSString stringWithFormat:@"%d", st.st_uid];
}

static NSString *MTGroupNameForPath(NSString *path) {
    struct stat st;
    if (stat(path.UTF8String, &st) != 0) return @"-";
    struct group *gr = getgrgid(st.st_gid);
    if (gr && gr->gr_name) return [NSString stringWithUTF8String:gr->gr_name];
    return [NSString stringWithFormat:@"%d", st.st_gid];
}

static NSString *MTSizeText(long long bytes) {
    if (bytes < 1024) return [NSString stringWithFormat:@"%lldB (%lld)", bytes, bytes];
    return [NSString stringWithFormat:@"%@ (%lld)",
            [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile], bytes];
}

- (void)reloadValues {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDictionary *attrs = [fm attributesOfItemAtPath:self.path error:NULL];
    struct stat st;
    stat(self.path.UTF8String, &st);
    BOOL isDir = S_ISDIR(st.st_mode);
    self.values[@"name"].text = self.path.lastPathComponent.length ? self.path.lastPathComponent : self.path;
    self.values[@"dir"].text = self.path.stringByDeletingLastPathComponent;
    self.values[@"type"].text = isDir ? @"文件夹"
        : (S_ISLNK(st.st_mode) ? @"符号链接" : (st.st_mode & S_IXUSR ? @"可执行文件" : @"文件"));
    self.values[@"mtime"].text = attrs[NSFileModificationDate]
        ? [[self dateFormatter] stringFromDate:attrs[NSFileModificationDate]] : @"-";
    self.values[@"perm"].text = MTPermString(self.path);
    self.values[@"owner"].text = MTUserNameForPath(self.path);
    self.values[@"group"].text = MTGroupNameForPath(self.path);
    if (isDir) {
        self.values[@"files"].text = [NSString stringWithFormat:@"%lu", (unsigned long)self.fileCount];
        self.values[@"dirs"].text = [NSString stringWithFormat:@"%lu", (unsigned long)self.dirCount];
        self.values[@"size"].text = self.totalSize > 0 ? MTSizeText(self.totalSize) : @"计算中…";
    } else {
        // iCloud 占位文件（.icloud）的 st_size 只是那个占位 plist 的大小（161B 之类），
        // 真实大小要走 MTCloudTask 的占位信息/元数据；未下载时还要标出来
        long long sz = (long long)st.st_size;
        MTCloudTask *ct = [MTCloudTask shared];
        NSNumber *real = [ct totalBytesForPath:self.path];
        if (real.longLongValue > 0) sz = real.longLongValue;
        BOOL cloud = [self.path.pathExtension.lowercaseString isEqualToString:@"icloud"];
        if (cloud) {
            [ct fetchSizeForPath:self.path name:self.path.lastPathComponent];
            __weak typeof(self) ws = self;
            [ct addObserver:self block:^(NSString *p) {
                if (![p isEqualToString:ws.path]) return;
                NSNumber *n = [[MTCloudTask shared] totalBytesForPath:p];
                if (n.longLongValue <= 0) return;
                ws.values[@"size"].text = [NSString stringWithFormat:@"未下载 · %@", MTSizeText(n.longLongValue)];
            }];
            self.values[@"size"].text = sz > 1024
                ? [NSString stringWithFormat:@"未下载 · %@", MTSizeText(sz)]
                : @"未下载 · 大小获取中…";
        } else {
            self.values[@"size"].text = MTSizeText(sz);
        }
    }
}

- (NSDateFormatter *)dateFormatter {
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    return df;
}

#pragma mark 构建

- (void)buildInWindow:(UIWindow *)win {
    self.frame = win.bounds;
    self.backgroundColor = UIColor.clearColor;

    _mask = [[UIView alloc] initWithFrame:self.bounds];
    _mask.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    [self addSubview:_mask];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismiss)];
    [_mask addGestureRecognizer:tap];

    CGFloat W = MIN(win.bounds.size.width - 32, 340);
    NSArray *keys = @[@"name", @"dir", @"type", @"size", @"mtime", @"perm", @"owner", @"group", @"files", @"dirs"];
    NSArray *titles = @[@"名称", @"目录", @"类型", @"大小", @"修改时间", @"权限", @"所有者", @"用户组", @"文件数", @"文件夹数"];
    struct stat st;
    BOOL isDir = (stat(self.path.UTF8String, &st) == 0 && S_ISDIR(st.st_mode));
    NSMutableArray *useKeys = [NSMutableArray array], *useTitles = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)keys.count; i++) {
        BOOL isCountRow = [keys[i] isEqualToString:@"files"] || [keys[i] isEqualToString:@"dirs"];
        if (isCountRow && !isDir) continue;
        [useKeys addObject:keys[i]];
        [useTitles addObject:titles[i]];
    }

    CGFloat pad = 20, rowH = 28, titleH = 52, bottomH = 46;
    CGFloat cardH = titleH + rowH * useKeys.count + bottomH;
    _card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, cardH)];
    _card.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    _card.backgroundColor = [MTTheme isGlass] ? [UIColor colorWithWhite:0.14 alpha:0.96] : [MTTheme panel];
    _card.layer.cornerRadius = 4;
    _card.clipsToBounds = YES;
    [self addSubview:_card];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(pad, 14, W - pad * 2, 26)];
    title.text = @"属性";
    title.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
    title.textColor = [MTTheme text];
    [_card addSubview:title];

    CGFloat y = titleH;
    for (NSInteger i = 0; i < (NSInteger)useKeys.count; i++) {
        NSString *k = useKeys[i];
        _MTPropRow *row = [[_MTPropRow alloc] initWithFrame:CGRectMake(pad, y, W - pad * 2, rowH)];
        row.keyLabel.text = useTitles[i];
        UILabel *v = row.valueLabel;
        v.text = @"-";
        self.values[k] = v;
        [_card addSubview:row];
        [_rows addObject:row];
        y += rowH;
    }

    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0, cardH - bottomH, W, 0.5)];
    line.backgroundColor = [MTTheme listDividerColor];
    [_card addSubview:line];

    UIButton *more = [UIButton buttonWithType:UIButtonTypeSystem];
    more.frame = CGRectMake(pad, cardH - bottomH, 70, bottomH);
    [more setTitle:@"更多" forState:UIControlStateNormal];
    more.titleLabel.font = [UIFont systemFontOfSize:15];
    more.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    [more setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    [more addTarget:self action:@selector(moreTapped) forControlEvents:UIControlEventTouchUpInside];
    [_card addSubview:more];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.frame = CGRectMake(W - pad - 70, cardH - bottomH, 70, bottomH);
    [close setTitle:@"关闭" forState:UIControlStateNormal];
    close.titleLabel.font = [UIFont systemFontOfSize:15];
    close.contentHorizontalAlignment = UIControlContentHorizontalAlignmentRight;
    [close setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    [close addTarget:self action:@selector(dismiss) forControlEvents:UIControlEventTouchUpInside];
    [_card addSubview:close];

    [self reloadValues];
    if (isDir) [self startCountTask];

    _card.transform = CGAffineTransformMakeScale(0.92, 0.92);
    _card.alpha = 0;
    [UIView animateWithDuration:0.2 animations:^{
        self->_card.transform = CGAffineTransformIdentity;
        self->_card.alpha = 1;
    }];
}

- (void)startCountTask {
    __weak typeof(self) ws = self;
    NSString *path = self.path;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        long long total = 0;
        NSUInteger files = 0, dirs = 0;
        NSMutableArray *stack = [NSMutableArray arrayWithObject:path];
        NSFileManager *fm = [NSFileManager defaultManager];
        while (stack.count) {
            NSString *p = stack.lastObject;
            [stack removeLastObject];
            NSArray *arr = [fm contentsOfDirectoryAtPath:p error:NULL];
            for (NSString *n in arr) {
                NSString *cp = [p stringByAppendingPathComponent:n];
                struct stat st;
                if (lstat(cp.UTF8String, &st) != 0) continue;
                if (S_ISDIR(st.st_mode)) {
                    dirs++;
                    [stack addObject:cp];
                } else {
                    files++;
                    total += (long long)st.st_size;
                }
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            ws.totalSize = total;
            ws.fileCount = files;
            ws.dirCount = dirs;
            [ws reloadValues];
        });
    });
}

#pragma mark 更多菜单

- (void)moreTapped {
    if (self.moreMenu) { [self hideMoreMenu]; return; }
    struct stat st;
    BOOL isDir = (stat(self.path.UTF8String, &st) == 0 && S_ISDIR(st.st_mode));
    NSArray *titles = @[@"修改时间", @"文件权限", @"所有者与用户组"];
    NSArray *kinds = @[@"mtime", @"perm", @"chown"];
    CGFloat rowH = 44, w = 160, h = rowH * titles.count + 8;
    UIView *menu = [[UIView alloc] initWithFrame:CGRectMake(12, CGRectGetHeight(self.card.bounds) - 46 - h, w, h)];
    menu.backgroundColor = [MTTheme isGlass] ? [UIColor colorWithWhite:0.16 alpha:0.97] : [MTTheme cell];
    menu.layer.cornerRadius = 6;
    menu.clipsToBounds = YES;
    for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(0, 4 + i * rowH, w, rowH);
        [b setTitle:titles[i] forState:UIControlStateNormal];
        [b setTitleColor:[MTTheme text] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:14];
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        b.titleEdgeInsets = UIEdgeInsetsMake(0, 16, 0, 0);
        b.tag = i;
        b.accessibilityIdentifier = kinds[i];
        [b addTarget:self action:@selector(moreItemTapped:) forControlEvents:UIControlEventTouchUpInside];
        [MTMaterialRipple enableOnButton:b style:0];
        [menu addSubview:b];
    }
    (void)isDir;
    self.moreMenu = menu;
    [self.card addSubview:menu];
}

- (void)hideMoreMenu {
    [self.moreMenu removeFromSuperview];
    self.moreMenu = nil;
}

- (void)moreItemTapped:(UIButton *)b {
    NSString *kind = b.accessibilityIdentifier;
    [self hideMoreMenu];
    if ([kind isEqualToString:@"mtime"]) {
        [self promptEdit:@"修改时间" detail:@"格式：yyyy-MM-dd HH:mm:ss" initial:self.values[@"mtime"].text kind:kind];
    } else if ([kind isEqualToString:@"perm"]) {
        NSString *cur = self.values[@"perm"].text ?: @"";
        NSRange r1 = [cur rangeOfString:@"("], r2 = [cur rangeOfString:@")"];
        NSString *oct = @"755";
        if (r1.location != NSNotFound && r2.location != NSNotFound && r2.location > r1.location)
            oct = [cur substringWithRange:NSMakeRange(r1.location + 1, r2.location - r1.location - 1)];
        [self promptEdit:@"文件权限" detail:@"八进制权限，如 755 / 644 / 770" initial:oct kind:kind];
    } else {
        NSString *owner = self.values[@"owner"].text ?: @"";
        NSString *group = self.values[@"group"].text ?: @"";
        [self promptEdit:@"所有者与用户组" detail:@"用空格分开，如 root wheel" initial:[NSString stringWithFormat:@"%@ %@", owner, group] kind:kind];
    }
}

- (void)promptEdit:(NSString *)title detail:(NSString *)detail initial:(NSString *)initial kind:(NSString *)kind {
    UIViewController *host = [self topVC];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:detail preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = initial;
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    __weak typeof(self) ws = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"应用" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *text = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        [ws applyEditKind:kind text:text];
    }]];
    [host presentViewController:ac animated:YES completion:nil];
}

- (void)applyEditKind:(NSString *)kind text:(NSString *)text {
    if (!text.length) return;
    NSString *path = self.path;
    if ([kind isEqualToString:@"mtime"]) {
        NSDateFormatter *df = [self dateFormatter];
        NSDate *d = [df dateFromString:text];
        if (!d) {
            // 兼容 2026-11-15 18:38 这种不带秒的写法
            df.dateFormat = @"yyyy-MM-dd HH:mm";
            d = [df dateFromString:text];
        }
        if (!d) { [MTAlertCenter showWithTitle:@"时间格式不对" message:@"示例：2026-11-15 18:38:15"]; return; }
        NSDictionary *attr = @{NSFileModificationDate: d};
        NSError *err = nil;
        if (![[NSFileManager defaultManager] setAttributes:attr ofItemAtPath:path error:&err]) {
            [MTAlertCenter showWithTitle:@"修改失败" message:err.localizedDescription ?: @"权限不足（需要 root）"];
            return;
        }
    } else if ([kind isEqualToString:@"perm"]) {
        unsigned int mode = 0;
        if (sscanf(text.UTF8String, "%o", &mode) != 1) {
            [MTAlertCenter showWithTitle:@"权限格式不对" message:@"请输入八进制，例如 755"];
            return;
        }
        BOOL ok = (chmod(path.UTF8String, (mode_t)mode) == 0);
        if (!ok && [MTRootFS available]) ok = [MTRootFS chmodPath:path mode:(int)mode error:NULL];
        if (!ok) {
            NSString *tool = MTSystemToolPath(@"chmod");
            NSDictionary *r = tool.length ? MTShellRunPrivileged(@[tool, text, path], @"/var/mobile", 20) : nil;
            ok = ([r[@"status"] intValue] == 0);
        }
        if (!ok) { [MTAlertCenter showWithTitle:@"修改失败" message:@"chmod 被拒绝，需要 root 权限。"]; return; }
    } else if ([kind isEqualToString:@"chown"]) {
        NSArray *parts = [text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSMutableArray *v = [NSMutableArray array];
        for (NSString *s in parts) if (s.length) [v addObject:s];
        if (v.count < 2) { [MTAlertCenter showWithTitle:@"格式不对" message:@"需要「所有者 用户组」，例如 root wheel"]; return; }
        if ([MTRootFS available]) {
            int uid = -1, gid = -1;
            NSString *u = v[0], *g = v[1];
            if ([u integerValue] || [u isEqualToString:@"0"]) uid = (int)[u integerValue];
            else { struct passwd *pw = getpwnam(u.UTF8String); uid = pw ? (int)pw->pw_uid : -1; }
            if ([g integerValue] || [g isEqualToString:@"0"]) gid = (int)[g integerValue];
            else { struct group *gr = getgrnam(g.UTF8String); gid = gr ? (int)gr->gr_gid : -1; }
            if (uid < 0) { struct passwd *pw = getpwnam("root"); uid = pw ? 0 : -1; }
            if (gid < 0) { struct group *gr = getgrnam("wheel"); gid = gr ? (int)gr->gr_gid : -1; }
            if (uid >= 0 && gid >= 0 && [MTRootFS chownPath:path uid:uid gid:gid error:NULL]) {
                [self reloadValues];
                if (self.onChanged) self.onChanged(self.path);
                return;
            }
        }
        NSString *tool = MTSystemToolPath(@"chown");
        NSDictionary *r = tool.length ? MTShellRunPrivileged(@[tool, [NSString stringWithFormat:@"%@:%@", v[0], v[1]], path], @"/var/mobile", 20) : nil;
        if ([r[@"status"] intValue] != 0) {
            [MTAlertCenter showWithTitle:@"修改失败" message:[NSString stringWithFormat:@"chown 需要 root。\n%@", r[@"output"] ?: @""]];
            return;
        }
    }
    [self reloadValues];
    if (self.onChanged) self.onChanged(self.path);
}

- (UIViewController *)topVC {
    UIViewController *vc = [UIApplication sharedApplication].keyWindow.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

#pragma mark 显隐

- (void)dismiss {
    [UIView animateWithDuration:0.16 animations:^{
        self.alpha = 0;
        self.card.transform = CGAffineTransformMakeScale(0.94, 0.94);
    } completion:^(BOOL f) {
        [self removeFromSuperview];
    }];
}

@end

#pragma mark - 对外入口

@implementation MTPropsPanel

static _MTPropsView *_current = nil;

+ (void)showForPath:(NSString *)path window:(UIWindow *)win onChanged:(void (^)(NSString *path))onChanged {
    if (!path.length || !win) return;
    [_current removeFromSuperview];
    _MTPropsView *v = [[_MTPropsView alloc] initWithPath:path];
    __weak _MTPropsView *wv = v;
    v.onChanged = onChanged;
    _current = v;
    [win addSubview:v];
    [v buildInWindow:win];
}

@end
