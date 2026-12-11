#import "MTTerminalController.h"
#import "MTShell.h"
#import "MTJBPath.h"
#import "MTTheme.h"
#import "MTVTTerminalCore.h"
#import <util.h>
#import <sys/ioctl.h>
#import <sys/wait.h>
#import <errno.h>
#import "MTBuildFlags.h"
#import "MTEnv.h"

static UIColor *MTTermColor(NSUInteger hex) {
    return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0
                           green:((hex >> 8) & 0xFF) / 255.0
                            blue:(hex & 0xFF) / 255.0 alpha:1.0];
}

@interface MTTermKeyInput : UIView <UIKeyInput>
@property (nonatomic, copy) void (^onText)(NSString *text);
@property (nonatomic, copy) void (^onDelete)(void);
@property (nonatomic, strong) UIView *accView;
@end

@implementation MTTermKeyInput
- (BOOL)canBecomeFirstResponder { return YES; }
- (UIView *)inputAccessoryView { return self.accView; }
- (BOOL)hasText { return NO; }
- (void)insertText:(NSString *)text { if (self.onText && text.length) self.onText(text); }
- (void)deleteBackward { if (self.onDelete) self.onDelete(); }
- (UITextAutocapitalizationType)autocapitalizationType { return UITextAutocapitalizationTypeNone; }
- (UITextAutocorrectionType)autocorrectionType { return UITextAutocorrectionTypeNo; }
- (UITextSpellCheckingType)spellCheckingType { return UITextSpellCheckingTypeNo; }
- (UIKeyboardType)keyboardType { return UIKeyboardTypeASCIICapable; }
- (BOOL)enablesReturnKeyAutomatically { return NO; }
@end

@interface MTTerminalController () <UIScrollViewDelegate, UITextViewDelegate>
@property (nonatomic, copy) NSString *dir;
@property (nonatomic, copy) NSString *startCommand;
@property (nonatomic, strong) UITextView *logView;
@property (nonatomic, assign) int master;
@property (nonatomic, assign) pid_t child;
@property (nonatomic, strong) dispatch_source_t src;
@property (nonatomic, assign) BOOL userScrolledUp;   // 用户手动上滑查看历史 → 暂停自动滚底
@property (nonatomic, assign) BOOL ctrlOn;
@property (nonatomic, assign) BOOL forcingCursor;
@property (nonatomic, assign) BOOL altOn;
@property (nonatomic, strong) UIView *shortcutBar;
@property (nonatomic, strong) UIColor *ansiFg;
@property (nonatomic, assign) BOOL ansiBold;
@property (nonatomic, copy) NSString *pendingEsc;   // 跨包被截断的 ANSI 序列
@property (nonatomic, strong) MTVTTerminalCore *core;  // NewTerm VT100 内核
@property (nonatomic, strong) UIFont *termFont;
@property (nonatomic, assign) BOOL rootShell;   // Filza 思路：以 root 身份跑这个 pty
@property (nonatomic, strong) MTTermKeyInput *keyInput;
@end

@implementation MTTerminalController

- (instancetype)initWithDirectory:(NSString *)dir {
    return [self initWithDirectory:dir command:nil];
}

- (instancetype)initWithDirectory:(NSString *)dir command:(NSString *)cmd {
    if (self = [super init]) {
        self.dir = dir ?: @"/";
        self.startCommand = cmd;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];
    self.title = @"终端模拟器";
    self.edgesForExtendedLayout = UIRectEdgeNone;
    self.extendedLayoutIncludesOpaqueBars = NO;
    self.navigationController.navigationBar.translucent = NO;
    self.navigationController.navigationBar.barStyle = UIBarStyleBlack;
    self.navigationController.navigationBar.barTintColor = [UIColor blackColor];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                           target:self action:@selector(closeTapped)];

    _logView = [[UITextView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, self.view.bounds.size.height - 44)];
    _logView.backgroundColor = [UIColor blackColor];
    _logView.font = [UIFont fontWithName:@"Menlo" size:13] ?: [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    _logView.textContainerInset = UIEdgeInsetsMake(8, 8, 8, 8);
    self.ansiFg = [UIColor colorWithRed:0.84 green:0.86 blue:0.88 alpha:1.0];
    _logView.editable = NO;
    _logView.selectable = NO;
    _logView.textContainer.lineFragmentPadding = 0;
    _logView.textContainerInset = UIEdgeInsetsMake(6, 6, 6, 6);
    _logView.textContainer.widthTracksTextView = NO;   // 固定列宽，避免自动换行把终端网格撑乱
    _logView.scrollEnabled = YES;
    _logView.alwaysBounceVertical = YES;
    _logView.delegate = self;
    _logView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _logView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_logView];

    // 输入走隐藏的 UIKeyInput 视图，正文只做渲染：不再出现光标、选区、输入串位
    _logView.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _logView.autocorrectionType = UITextAutocorrectionTypeNo;
    _logView.spellCheckingType = UITextSpellCheckingTypeNo;
    _logView.returnKeyType = UIReturnKeyDefault;
    _logView.textColor = [UIColor colorWithWhite:0.85 alpha:1];
    self.shortcutBar = [self buildShortcutBar];
    _logView.inputAccessoryView = self.shortcutBar;
    _logView.frame = self.view.bounds;
    _logView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

    self.termFont = _logView.font;
    self.core = [[MTVTTerminalCore alloc] initWithFont:self.termFont];
    self.rootShell = MTRootHelperAvailable();   // 有 setuid 助手就直接开 root shell（deb 版）

    [self.view layoutIfNeeded];
    [self startShell];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(focusInput)];
    [_logView addGestureRecognizer:tap];
}

- (UIView *)buildShortcutBar {
    CGFloat W = self.view.bounds.size.width ?: [UIScreen mainScreen].bounds.size.width;
    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 80)];
    bar.backgroundColor = [UIColor colorWithWhite:0.09 alpha:1];
    NSArray *r1 = @[@"Esc", @"Tab", @"PgUp", @"Home", @"▲", @"End", @"⋮"];
    NSArray *r2 = @[@"Ctrl", @"Alt", @"PgDn", @"◀", @"▼", @"▶", @"⏎"];
    CGFloat bw = W / 7.0;
    for (NSInteger r = 0; r < 2; r++) {
        NSArray *row = r == 0 ? r1 : r2;
        for (NSInteger i = 0; i < row.count; i++) {
            UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
            b.frame = CGRectMake(i * bw, r * 38 + 2, bw, 36);
            [b setTitle:row[i] forState:UIControlStateNormal];
            [b setTitleColor:[UIColor colorWithWhite:0.92 alpha:1] forState:UIControlStateNormal];
            b.titleLabel.font = [UIFont fontWithName:@"Menlo" size:13] ?: [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
            b.backgroundColor = [UIColor colorWithWhite:0.10 alpha:1];
            b.layer.borderWidth = 0.5;
            b.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.06].CGColor;
            b.tag = r * 10 + i;
            b.accessibilityLabel = row[i];
            [b addTarget:self action:@selector(shortcutTap:) forControlEvents:UIControlEventTouchUpInside];
            [bar addSubview:b];
        }
    }
    return bar;
}

- (void)writeBytes:(NSString *)s {
    if (self.master < 0) return;
    const char *b = s.UTF8String;
    write(self.master, b, strlen(b));
}

- (void)shortcutTap:(UIButton *)b {
    NSString *k = b.accessibilityLabel;
    if ([k isEqualToString:@"Ctrl"] || [k isEqualToString:@"Alt"]) {
        BOOL *flag = [k isEqualToString:@"Ctrl"] ? &_ctrlOn : &_altOn;
        *flag = !*flag;
        b.backgroundColor = *flag ? [UIColor colorWithWhite:0.3 alpha:1] : [UIColor clearColor];
        return;
    }
    NSDictionary *seq = @{@"Esc": @"\x1b", @"Tab": @"\t", @"PgUp": @"\x1b[5~", @"PgDn": @"\x1b[6~",
                          @"Home": @"\x1b[H", @"End": @"\x1b[F", @"▲": @"\x1b[A", @"▼": @"\x1b[B",
                          @"◀": @"\x1b[D", @"▶": @"\x1b[C", @"⏎": @"\n"};
    if ([k isEqualToString:@"⋮"]) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        if (MTRootHelperAvailable()) {
            NSString *t = self.rootShell ? @"以普通用户重启（mt$）" : @"以 root 重启（mt#）";
            [ac addAction:[UIAlertAction actionWithTitle:t style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                self.rootShell = !self.rootShell;
                [self restartShell];
            }]];
        }
        [ac addAction:[UIAlertAction actionWithTitle:@"Ctrl-C（中断）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self writeBytes:@"\x03"]; }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"Ctrl-D（结束输入）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self writeBytes:@"\x04"]; }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"清屏 (clear)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self writeBytes:@"clear\n"]; }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"粘贴" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            NSString *t = UIPasteboard.generalPasteboard.string;
            if (t.length) [self writeBytes:[t stringByAppendingString:@"\n"]];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
        return;
    }
    NSString *s = seq[k];
    if (s) [self writeBytes:s];
}

- (void)restartShell {
    if (self.child > 0) { kill(self.child, SIGKILL); waitpid(self.child, NULL, WNOHANG); self.child = 0; }
    if (self.src) { dispatch_source_cancel(self.src); self.src = nil; }
    if (self.master >= 0) { close(self.master); self.master = -1; }
    [self startShell];
}

- (void)startShell {
    int m = -1, s = -1;
    if (openpty(&m, &s, NULL, NULL, NULL) == -1) {
        [self appendText:@"\n[无法创建终端]\n"];
        return;
    }
    self.master = m;
    NSString *helperS = MTRootHelperAvailable() ? MTRootHelperPath() : nil;
    BOOL asRoot = self.rootShell && helperS.length > 0;
    NSString *shellS = MTSystemShellPath();
    NSString *prompt = asRoot ? @"\x1b[31mmt#\x1b[0m " : @"\x1b[32mmt$\x1b[0m ";
    NSString *startCmd = self.startCommand;
    NSString *jbPath = MTJBRoot();
    NSString *banner = asRoot ? @"mt 管理器终端（root）" : @"mt 管理器终端";
    NSString *pathEnv = jbPath.length ? [NSString stringWithFormat:@"%@/usr/bin:%@/bin:/usr/bin:/bin:/usr/sbin:/sbin", jbPath, jbPath]
                                      : @"/usr/bin:/bin:/usr/sbin:/sbin";

    // fork 之后子进程里不能再碰 Objective-C 对象（多线程下 malloc 锁会死锁 → 闪退），
    // 所以先把所有 C 字符串和环境变量准备好，子进程只做系统调用 + execv。
    const char *cDir = [self.dir UTF8String] ?: "/";
    const char *cShell = [shellS UTF8String] ?: "/bin/sh";
    const char *cHelper = [helperS UTF8String];
    const char *cCmd = [startCmd UTF8String];
    setenv("TERM", "xterm-256color", 1);
    setenv("CLICOLOR", "1", 1);
    setenv("PS1", [prompt UTF8String], 1);
    setenv("PATH", [pathEnv UTF8String], 1);
    setenv("HOME", "/var/mobile", 1);
    setenv("LS_COLORS", "di=01;34:ln=01;36:so=01;35:pi=33:ex=01;32:bd=33;01:cd=33;01:*.zip=01;31:*.apk=01;31:*.ipa=01;31:*.deb=01;31:*.dylib=01;35:*.png=01;35:*.jpg=01;35:*.svg=01;33:*.html=01;33:*.htm=01;33:*.md=01;33", 1);

    pid_t pid = fork();
    if (pid == 0) {
        // 子进程：只剩 pthread_fork 之后安全的调用
        chdir(cDir);
        setsid();
        ioctl(s, TIOCSCTTY, NULL);
        dup2(s, 0); dup2(s, 1); dup2(s, 2);
        if (s > 2) close(s);
        close(m);
        // root shell：exec setuid 助手，助手 setuid(0) 后再 exec shell，tty/euid 都继承
        if (asRoot && cHelper) {
            if (cCmd) {
                char *av[] = {(char *)"mtroothelper", (char *)cShell, (char *)"-c", (char *)cCmd, NULL};
                execv(cHelper, av);
            } else {
                char *av[] = {(char *)"mtroothelper", (char *)cShell, NULL};
                execv(cHelper, av);
            }
        } else if (cCmd) {
            char *av[] = {(char *)"sh", (char *)"-c", (char *)cCmd, NULL};
            execv(cShell, av);
        } else {
            char *av[] = {(char *)"sh", NULL};
            execv(cShell, av);
        }
        _exit(127);
    }
    self.child = pid;
    close(s);
    __weak typeof(self) ws = self;
    self.src = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, m, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(self.src, ^{
        char buf[4096];
        ssize_t n = read(ws.master, buf, sizeof(buf));
        if (n > 0) {
            [ws appendBytes:buf len:n];
        } else if (n <= 0) {
            [ws shellEnded];
        }
    });
    dispatch_resume(self.src);
    [self appendText:[NSString stringWithFormat:@"%@  目录: %@\n", banner, self.dir]];
    if (!asRoot && self.rootShell) {
        [self appendText:@"[root 助手不可用，已回退普通用户]\n"];
        self.rootShell = NO;
    } else if (!asRoot && MTEnvHasJB()) {
        [self appendText:@"[当前为普通用户。要 root：chown 0:0 /var/jb/usr/bin/mtroothelper && chmod 4755 /var/jb/usr/bin/mtroothelper，重开终端]\n"];
    }
}

- (void)appendBytes:(const char *)buf len:(ssize_t)n {
    if (!self.core || n <= 0) return;
    NSData *d = [NSData dataWithBytes:buf length:(NSUInteger)n];
    [self.core feedData:d];
    [self renderScreen];
}

- (void)appendText:(NSString *)t {
    if (!t.length) return;
    NSData *d = [t dataUsingEncoding:NSUTF8StringEncoding];
    [self appendBytes:(const char *)d.bytes len:(ssize_t)d.length];
}

// 把 VT100 屏幕缓冲整屏渲染到 textView（保留 NewTerm 的前景/背景色、滚动历史）
- (void)renderScreen {
    NSAttributedString *as = [self.core attributedString];
    if (!as.length) return;
    BOOL stick = !self.userScrolledUp;
    self.forcingCursor = YES;
    [_logView.textStorage setAttributedString:as];
    self.forcingCursor = NO;
    [_logView layoutIfNeeded];
    CGFloat viewH = _logView.bounds.size.height;
    if (stick && _logView.contentSize.height > viewH) {
        [_logView setContentOffset:CGPointMake(0, _logView.contentSize.height - viewH) animated:NO];
    }
    self.forcingCursor = YES;
    _logView.selectedRange = NSMakeRange(_logView.textStorage.length, 0);
    self.forcingCursor = NO;
}

// 按窗口大小重算行列，并同步给 pty（NewTerm 内核需要正确的行列）
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (!self.core || !_logView) return;
    CGSize g = [self.core glyphSize];
    if (g.width <= 0 || g.height <= 0) return;
    CGFloat availW = _logView.bounds.size.width - 16;
    CGFloat availH = _logView.bounds.size.height - 16;
    int cols = (int)floor(availW / g.width);
    int rows = (int)floor(availH / g.height);
    if (cols < 8 || rows < 4) return;
    [self.core resizeCols:cols rows:rows];
    CGFloat textW = cols * g.width;
    _logView.textContainer.size = CGSizeMake(textW, CGFLOAT_MAX);
    _logView.textContainerInset = UIEdgeInsetsMake(6, 6, 6, 6);
    if (self.master >= 0) {
        struct winsize ws = { (unsigned short)rows, (unsigned short)cols, 0, 0 };
        ioctl(self.master, TIOCSWINSZ, &ws);
    }
}

// 跟踪用户是否手动上滑（暂停自动滚动）
- (void)scrollViewDidScroll:(UIScrollView *)sv {
    if (sv.contentSize.height <= sv.bounds.size.height) { self.userScrolledUp = NO; return; }
    CGFloat bottom = sv.contentOffset.y + sv.bounds.size.height;
    self.userScrolledUp = (bottom < sv.contentSize.height - 24);
}

// 终端直接输入：所有按键都写进 pty，不在本地回显（回显由 shell 自己负责）
#pragma mark - 键盘输入（隐藏输入视图，不在正文里回显）

- (void)focusInput {
    if (!_keyInput) {
        _keyInput = [[MTTermKeyInput alloc] initWithFrame:CGRectMake(0, self.view.bounds.size.height - 1, 1, 1)];
        _keyInput.hidden = YES;
        _keyInput.accView = self.shortcutBar;
        __weak typeof(self) ws = self;
        _keyInput.onText = ^(NSString *t) { [ws sendInput:t]; };
        _keyInput.onDelete = ^{ [ws writeBytes:@"\x7f"]; };
        [self.view addSubview:_keyInput];
    }
    [_keyInput becomeFirstResponder];
}

- (void)sendInput:(NSString *)text {
    if (self.master < 0 || !text.length) return;
    NSString *out = text;
    if ([out isEqualToString:@"\n"]) out = @"\r";
    if (self.altOn && out.length == 1) out = [@"\x1b" stringByAppendingString:out];
    if (self.ctrlOn && out.length == 1) {
        unichar c = [out characterAtIndex:0];
        if (c >= 'a' && c <= 'z') c = c - 'a' + 1;
        else if (c >= 'A' && c <= 'Z') c = c - 'A' + 1;
        out = [NSString stringWithFormat:@"%C", c];
    }
    [self writeBytes:out];
}


- (void)shellEnded {
    if (!self.src) return;
    dispatch_source_cancel(self.src);
    self.src = nil;
    [self appendText:@"\n[进程已结束]\n"];
}

- (void)closeTapped {
    if (self.child > 0) kill(self.child, SIGKILL);
    if (self.master >= 0) close(self.master);
    self.master = -1;
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    if (self.child > 0) kill(self.child, SIGKILL);
    if (self.master >= 0) close(self.master);
    if (self.src) dispatch_source_cancel(self.src);
}

@end
