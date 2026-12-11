//
//  MTWebViewController.m
//  MT 管理器 — HTML 网页预览
//
//  越狱环境里 WKWebView 的 WebContent 进程经常起不来（沙盒/签名原因），表现为
//  「打开了但整页纯黑」。所以这里做双引擎：
//    1) 先用 WKWebView 加载；
//    2) 2.2s 内没 didFinish，或 didFinish 了但正文/图片/iframe 全空，或进程崩溃
//       → 自动切到 UIWebView（同进程渲染，不依赖 WebContent）兼容模式；
//    3) 兼容模式也失败 → 给出可操作提示（改用文本看源码 / 交给 Safari）。
//

#import "MTWebViewController.h"
#import "MTTheme.h"
#import "MTAlertCenter.h"
#import <WebKit/WebKit.h>

@interface MTWebViewController () <WKNavigationDelegate, UIWebViewDelegate>
@end

@implementation MTWebViewController {
    BOOL _retried;
    NSString *_path;
    WKWebView *_web;
    UIWebView *_legacy;
    UILabel *_status;
    UIBarButtonItem *_reloadItem;
    UIBarButtonItem *_safariItem;
    BOOL _finished;
    BOOL _switched;
}

- (instancetype)initWithPath:(NSString *)path {
    self = [super init];
    if (self) { _path = [path copy]; }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [MTTheme bg];
    self.title = _path.lastPathComponent;

    _reloadItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
                                                                target:self action:@selector(reloadTapped)];
    _safariItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAction
                                                                target:self action:@selector(openExternally)];
    self.navigationItem.rightBarButtonItems = @[_safariItem, _reloadItem];

    // 状态条：只在「正在加载 / 渲染失败」时出现
    _status = [[UILabel alloc] initWithFrame:CGRectMake(16, 0, CGRectGetWidth(self.view.bounds) - 32, 20)];
    _status.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;
    _status.font = [UIFont systemFontOfSize:12];
    _status.textColor = [MTTheme textDim];
    _status.textAlignment = NSTextAlignmentCenter;
    _status.alpha = 0;
    [self.view addSubview:_status];

    [self buildWebView];
    [self loadInWeb];
    [self armBlankWatchdog];
}

// 布局：viewDidLoad 里 view.bounds 可能是 0，必须在这里按真实 bounds 摆
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIEdgeInsets ins = UIEdgeInsetsZero;
    if (@available(iOS 11.0, *)) ins = self.view.safeAreaInsets;
    CGRect f = UIEdgeInsetsInsetRect(self.view.bounds, ins);
    _web.frame = f;
    _legacy.frame = f;
    _status.frame = CGRectMake(16, CGRectGetMinY(f) + 4, CGRectGetWidth(f) - 32, 20);
}

- (void)buildWebView {
    if (_web) return;
    WKWebViewConfiguration *cfg = [[WKWebViewConfiguration alloc] init];
    if (_retried) cfg.processPool = [[WKProcessPool alloc] init];   // 重试时换全新进程池
    cfg.allowsInlineMediaPlayback = YES;
    _web = [[WKWebView alloc] initWithFrame:self.view.bounds configuration:cfg];
    _web.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _web.navigationDelegate = self;
    _web.opaque = NO;
    _web.backgroundColor = [MTTheme bg];
    _web.scrollView.backgroundColor = [MTTheme bg];
    _web.allowsBackForwardNavigationGestures = YES;
    [self.view insertSubview:_web atIndex:0];
}

- (void)loadInWeb {
    _finished = NO;
    if (![[NSFileManager defaultManager] fileExistsAtPath:_path]) {
        [self showFailure:@"文件不存在或已被移动"];
        return;
    }
    NSURL *url = [NSURL fileURLWithPath:_path];
    [_web loadFileURL:url allowingReadAccessToURL:url.URLByDeletingLastPathComponent];
    [self flashStatus:@"正在加载…"];
}

- (void)reloadTapped {
    if (_switched) {
        [_legacy loadRequest:[NSURLRequest requestWithURL:[NSURL fileURLWithPath:_path]]];
    } else {
        [_web reload];
    }
    [self flashStatus:@"正在加载…"];
}

// 2.2 秒兜底：WK 没给出任何结果就换引擎
- (void)armBlankWatchdog {
    __weak typeof(self) ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(ws) ss = ws; if (!ss) return;
        if (ss->_finished || ss->_switched) return;
        NSLog(@"[web] WKWebView 超时，切 UIWebView 兼容模式");
        [ss switchToLegacy:@"内核无响应，已切兼容模式"];
    });
}

#pragma mark - WKWebView 代理

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    _finished = YES;
    // 正文、图片、iframe 全空 = 渲染成了空白页（典型黑屏），换引擎再试一次
    __weak typeof(self) ws = self;
    [webView evaluateJavaScript:@"(function(){var b=document.body;if(!b)return 0;var t=(b.innerText||'').trim().length;var m=b.querySelectorAll('img,canvas,svg,video,iframe').length;return t+m;})()"
              completionHandler:^(id result, NSError *error) {
        __strong typeof(ws) ss = ws; if (!ss) return;
        if (ss->_switched) return;
        NSInteger score = [result respondsToSelector:@selector(integerValue)] ? [result integerValue] : 0;
        if (!error && score > 0) {
            [ss hideStatus];
            return;
        }
        NSLog(@"[web] WK 渲染为空(score=%ld)，切兼容模式", (long)score);
        [ss switchToLegacy:@"网页内容为空，已切兼容模式"];
    }];
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    NSLog(@"[web] 预加载失败: %@", error);
    if (_switched) return;
    [self switchToLegacy:@"内核加载失败，已切兼容模式"];
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    NSLog(@"[web] 加载失败: %@", error);
    if (_switched) return;
    [self switchToLegacy:@"内核加载失败，已切兼容模式"];
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    NSLog(@"[web] WebContent 进程被系统杀掉");
    if (_switched) return;
    [self switchToLegacy:@"渲染进程崩溃，已切兼容模式"];
}

#pragma mark - 兼容模式（UIWebView，同进程）

- (void)switchToLegacy:(NSString *)why {
    if (_switched) return;
    // WebGL 只有 WKWebView 有；UIWebView 兼容模式一定拿不到 WebGL 上下文，
    // 所以先给 WK 一次「全新进程池」的重试机会，两次都失败才降级。
    if (!_retried) {
        _retried = YES;
        [self flashStatus:@"内核没起来，重试一次…"];
        [_web removeFromSuperview];
        _web = nil;
        [self buildWebView];
        [self loadInWeb];
        [self armBlankWatchdog];
        return;
    }
    _switched = YES;
    [self flashStatus:why];
    [_web removeFromSuperview];
    _web = nil;

    // iOS 18 起 UIWebView 已经是「随时可能被摘掉」的老类：先按类是否存在来降级，别直接 [[UIWebView alloc] …]
    Class uiWebViewCls = NSClassFromString(@"UIWebView");
    if (!uiWebViewCls) {
        [self showFailure:@"系统里已经没有兼容内核（UIWebView），这个页面只能交给 Safari 渲染。"];
        return;
    }
    _legacy = [[uiWebViewCls alloc] initWithFrame:self.view.bounds];
    _legacy.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _legacy.delegate = self;
    _legacy.scalesPageToFit = YES;
    _legacy.opaque = NO;
    _legacy.backgroundColor = [MTTheme bg];
    [self.view insertSubview:_legacy atIndex:0];
    [self.view setNeedsLayout];

    [_legacy loadRequest:[NSURLRequest requestWithURL:[NSURL fileURLWithPath:_path]]];
}

- (void)webViewDidFinishLoad:(UIWebView *)webView {
    if (!_legacy) return;
    NSString *score = [webView stringByEvaluatingJavaScriptFromString:
        @"(function(){var b=document.body;if(!b)return '0';var t=(b.innerText||'').trim().length;var m=b.querySelectorAll('img,canvas,svg,video,iframe').length;return String(t+m);})()"];
    if ([score integerValue] > 0) {
        NSString *gl = [webView stringByEvaluatingJavaScriptFromString:
            @"(function(){try{var c=document.createElement('canvas');var g=c.getContext('webgl')||c.getContext('experimental-webgl');return g?'1':'0';}catch(e){return '0';}})()"];
        if ([gl isEqualToString:@"0"]) {
            // 兼容内核没有 WebGL（3D/游戏类页面会报 Could not get WebGL context）
            [self flashStatus:@"兼容渲染：不支持 WebGL；3D 页面请点右上角用 Safari 打开"];
        } else {
            [self hideStatus];
        }
    } else {
        [self showFailure:@"这个页面渲染出来是空的（可能依赖了外部脚本或网络资源）"];
    }
}

- (void)webView:(UIWebView *)webView didFailLoadWithError:(NSError *)error {
    if (error.code == NSURLErrorCancelled) return;
    [self showFailure:[NSString stringWithFormat:@"加载失败：%@", error.localizedDescription ?: @"未知错误"]];
}

#pragma mark - 状态与兜底

- (void)flashStatus:(NSString *)text {
    if (!text.length) return;
    _status.text = text;
    [UIView animateWithDuration:0.2 animations:^{ _status.alpha = 1; }];
}

- (void)hideStatus {
    [UIView animateWithDuration:0.25 animations:^{ _status.alpha = 0; }];
}

- (void)showFailure:(NSString *)why {
    _status.text = why;
    _status.alpha = 1;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"这个页面打不开"
        message:[NSString stringWithFormat:@"%@\n\n可以改用「文本编辑器」看源码，或者交给 Safari 试试。", why]
        preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) ws = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"用 Safari 打开" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [ws openExternally];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)openExternally {
    // 复制到临时目录再交给 Safari：Safari 拿不到 /var 下的路径
    NSString *tmpDir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"mtweb"];
    [[NSFileManager defaultManager] createDirectoryAtPath:tmpDir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *dst = [tmpDir stringByAppendingPathComponent:_path.lastPathComponent];
    [[NSFileManager defaultManager] removeItemAtPath:dst error:NULL];
    NSError *err = nil;
    if (![[NSFileManager defaultManager] copyItemAtPath:_path toPath:dst error:&err]) {
        [MTAlertCenter showWithTitle:@"无法交给 Safari" message:err.localizedDescription ?: @"复制文件失败"];
        return;
    }
    NSURL *u = [NSURL fileURLWithPath:dst];
    if (@available(iOS 10.0, *)) {
        [[UIApplication sharedApplication] openURL:u options:@{} completionHandler:nil];
    } else {
        [[UIApplication sharedApplication] openURL:u];
    }
}

@end