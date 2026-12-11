#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import "MTTermAPI.h"
#include <dlfcn.h>

// ============================================================
//  终端命令扩展（com.lgyz.mtext.term）
//  依赖宿主 MTExtShellRun（1.2.0-14+，deb/rootless/roothide 可用）。
//  沙盒版会明确提示「需要 deb 版」，不会白屏。
// ============================================================

typedef pid_t (*MT_ShellRun)(NSString *, NSString *, NSString *, void (^)(NSString *, BOOL), void (^)(int));
typedef BOOL (*MT_ConsentQuery)(NSString *, NSString *);
typedef void (*MT_ConsentAsk)(NSString *, NSString *, NSString *, void (^)(BOOL));
typedef BOOL (*MT_ProcAvailable)(void);
typedef NSString *(*MT_ProcReason)(void);

static MT_ShellRun gRun; static MT_ConsentQuery gGranted; static MT_ConsentAsk gAsk;
static MT_ProcAvailable gProcOK; static MT_ProcReason gProcWhy;
static void termLoad(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gRun = (MT_ShellRun)dlsym(RTLD_DEFAULT, "MTExtShellRun");
        gGranted = (MT_ConsentQuery)dlsym(RTLD_DEFAULT, "MTExtConsentGranted");
        gAsk = (MT_ConsentAsk)dlsym(RTLD_DEFAULT, "MTExtRequestConsent");
        gProcOK = (MT_ProcAvailable)dlsym(RTLD_DEFAULT, "MTExtProcessAvailable");
        gProcWhy = (MT_ProcReason)dlsym(RTLD_DEFAULT, "MTExtProcessUnavailableReason");
    });
}



static UIColor *TC(NSString *sel, UIColor *fb) {
    id cls = NSClassFromString(@"MTTheme");
    SEL s = NSSelectorFromString(sel);
    if (![cls respondsToSelector:s]) return fb;
    UIColor *(*fn)(id, SEL) = (void *)[cls methodForSelector:s];
    return fn(cls, s) ?: fb;
}
static UIColor *TBg(void)    { return TC(@"bg", [UIColor colorWithWhite:0.09 alpha:1]); }
static UIColor *TPanel(void) { return TC(@"panel", [UIColor colorWithWhite:0.155 alpha:1]); }
static UIColor *TCell(void)  { return TC(@"cell", [UIColor colorWithWhite:0.15 alpha:1]); }
static UIColor *TText(void)  { return TC(@"text", [UIColor whiteColor]); }
static UIColor *TDim(void)   { return TC(@"textDim", [UIColor colorWithWhite:0.62 alpha:1]); }
static UIColor *TAccent(void) { return TC(@"accent", [UIColor colorWithRed:0.24 green:0.51 blue:0.96 alpha:1]); }

@interface MTTermVC : UIViewController <UITextFieldDelegate>
@property (nonatomic, strong) UITextView *out;
@property (nonatomic, strong) UIView *bar;
@property (nonatomic, strong) UITextField *input;
@property (nonatomic, strong) UILabel *prompt;
@property (nonatomic, copy) NSString *cwd;
@property (nonatomic, strong) NSMutableArray<NSString *> *history;
@property (nonatomic, assign) NSInteger histIdx;
@property (nonatomic, assign) NSInteger runningPid;
@end

@implementation MTTermVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.edgesForExtendedLayout = UIRectEdgeNone;
    self.title = @"终端";
    self.view.backgroundColor = TBg();
    self.cwd = @"/var/mobile";
    self.history = [NSMutableArray array];
    self.histIdx = -1;

    CGFloat w = self.view.bounds.size.width, h = self.view.bounds.size.height;

    self.out = [[UITextView alloc] initWithFrame:CGRectMake(0, 0, w, h - 108)];
    self.out.editable = NO;
    self.out.backgroundColor = [UIColor colorWithWhite:0.055 alpha:1];
    self.out.textColor = [UIColor colorWithWhite:0.86 alpha:1];
    self.out.font = [UIFont fontWithName:@"Menlo" size:12] ?: [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    self.out.contentInset = UIEdgeInsetsMake(8, 8, 8, 8);
    [self.view addSubview:self.out];

    self.bar = [[UIView alloc] initWithFrame:CGRectMake(0, h - 108, w, 108)];
    self.bar.backgroundColor = TPanel();
    [self.view addSubview:self.bar];

    self.prompt = [[UILabel alloc] initWithFrame:CGRectMake(12, 8, 26, 34)];
    self.prompt.text = @"$";
    self.prompt.textColor = TAccent();
    self.prompt.font = self.out.font;
    [self.bar addSubview:self.prompt];

    self.input = [[UITextField alloc] initWithFrame:CGRectMake(40, 8, w - 108, 34)];
    self.input.backgroundColor = TCell();
    self.input.textColor = TText();
    self.input.font = self.out.font;
    self.input.placeholder = @"输入命令，回车执行";
    self.input.returnKeyType = UIReturnKeyGo;
    self.input.autocorrectionType = UITextAutocorrectionTypeNo;
    self.input.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.input.keyboardType = UIKeyboardTypeASCIICapable;
    self.input.delegate = self;
    self.input.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 34)];
    self.input.leftViewMode = UITextFieldViewModeAlways;
    self.input.layer.cornerRadius = 8;
    [self.bar addSubview:self.input];

    UIButton *run = [UIButton buttonWithType:UIButtonTypeSystem];
    run.frame = CGRectMake(w - 62, 8, 50, 34);
    run.backgroundColor = TAccent();
    run.layer.cornerRadius = 8;
    [run setTitle:@"运行" forState:UIControlStateNormal];
    [run setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [run addTarget:self action:@selector(runTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.bar addSubview:run];

    NSArray *quick = @[@"ls", @"cd", @"pwd", @"uname -a", @"df -h", @"ps aux", @"id", @"cat /etc/hosts"];
    CGFloat x = 12;
    for (NSString *q in quick) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.backgroundColor = TCell();
        b.layer.cornerRadius = 6;
        [b setTitle:q forState:UIControlStateNormal];
        [b setTitleColor:TDim() forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont fontWithName:@"Menlo" size:10] ?: [UIFont systemFontOfSize:10];
        CGSize sz = [q sizeWithAttributes:@{NSFontAttributeName:b.titleLabel.font}];
        b.frame = CGRectMake(x, 54, sz.width + 18, 28);
        [b addTarget:self action:@selector(quick:) forControlEvents:UIControlEventTouchUpInside];
        [self.bar addSubview:b];
        x += sz.width + 24;
        if (x > w - 40) break;
    }

    // ↑↓ 历史 + 清屏放在键盘上方右侧，不挡输入
    UIButton *clr = [UIButton buttonWithType:UIButtonTypeSystem];
    clr.frame = CGRectMake(w - 62, 54, 50, 28);
    clr.backgroundColor = TCell(); clr.layer.cornerRadius = 6;
    [clr setTitle:@"清屏" forState:UIControlStateNormal];
    [clr setTitleColor:TDim() forState:UIControlStateNormal];
    clr.titleLabel.font = [UIFont systemFontOfSize:11];
    [clr addTarget:self action:@selector(clearOut) forControlEvents:UIControlEventTouchUpInside];
    [self.bar addSubview:clr];

    termLoad();
    [self append:@"MTFile 终端 · bash -lc · 输出可能包含 stderr\n"];
    if (!gRun) {
        [self append:@"\n[不可用] 宿主没有终端接口，请把 MTFile 升级到 1.2.0-14 或更新。\n"];
    } else if (gProcOK && !gProcOK()) {
        [self append:[NSString stringWithFormat:@"\n[不可用] %@\n沙盒版（IPA/TrollStore）无法创建子进程，终端只有 deb 版能用。\n",
                     gProcWhy ? (gProcWhy() ?: @"沙盒环境") : @"沙盒环境"]];
    } else if (gGranted && gAsk && !gGranted(@"com.lgyz.mtext.term", @"terminal")) {
        // 终端权限必须由用户点同意，描述文件里写一句不算
        gAsk(@"com.lgyz.mtext.term", @"terminal", @"终端扩展要执行你输入的命令（bash -lc），需要终端权限。", ^(BOOL ok) {
            if (!ok) self.input.placeholder = @"未授权终端：点这里重新申请";
        });
    }

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(kb:) name:UIKeyboardWillChangeFrameNotification object:nil];
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }

- (void)kb:(NSNotification *)n {
    CGRect r = [n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGFloat kbH = MAX(0, self.view.bounds.size.height - r.origin.y);
    CGFloat h = self.view.bounds.size.height, w = self.view.bounds.size.width;
    self.bar.frame = CGRectMake(0, h - 108 - kbH, w, 108);
    self.out.frame = CGRectMake(0, 0, w, h - 108 - kbH);
    [self.view bringSubviewToFront:self.bar];
}

- (void)clearOut { self.out.text = @""; }

- (void)quick:(UIButton *)b {
    NSString *q = [b titleForState:UIControlStateNormal];
    self.input.text = [q isEqualToString:@"cd"] ? @"cd " : q;
    if ([q isEqualToString:@"cd"]) { [self.input becomeFirstResponder]; return; }
    [self runTapped];
}

- (BOOL)textFieldShouldReturn:(UITextField *)tf { [self runTapped]; return YES; }

- (void)runTapped {
    NSString *cmd = [self.input.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!cmd.length) return;
    if (gRun && gProcOK && !gProcOK()) {
        [self append:@"\n[拒绝] 当前是沙盒环境，终端不可用。\n"];
        return;
    }
    self.input.text = @"";
    [self.history addObject:cmd];
    self.histIdx = -1;
    [self append:[NSString stringWithFormat:@"\n$ %@\n", cmd]];

    NSString *cwd = self.cwd;
    if ([cmd hasPrefix:@"cd "] || [cmd isEqualToString:@"cd"]) {
        // cd 要改的是下一次命令的工作目录，单独处理（posix_spawn 不能设 cwd，但宿主会 chdir？这里只提示）
    }
    __weak typeof(self) ws = self;
    pid_t pid = gRun(@"com.lgyz.mtext.term", cmd, cwd, ^(NSString *chunk, BOOL isErr) {
        [ws append:chunk];
    }, ^(int st) {
        [ws append:[NSString stringWithFormat:@"[退出码 %d]\n", st]];
        ws.runningPid = 0;
    });
    self.runningPid = pid;
    if (pid < 0) [self append:@"[启动失败] 检查终端权限 / shell 是否存在\n"];
}

- (void)append:(NSString *)s {
    if (!s.length) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.out.text = [self.out.text stringByAppendingString:s];
        [self.out scrollRangeToVisible:NSMakeRange(self.out.text.length, 1)];
    });
}
@end

@interface MTTermExt : NSObject <MTExtV2Extension>
@end

@implementation MTTermExt
- (UIViewController *)mt_makePageForItem:(NSString *)itemID context:(NSDictionary *)ctx {
    return [MTTermVC new];
}
@end

id<MTExtV2Extension> MTCreateExtension(void) { return [MTTermExt new]; }
