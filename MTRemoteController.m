#import "MTSideFeatures.h"
#import "MTTheme.h"
#import "MTRemoteServer.h"
#import "MTAlertCenter.h"

static const NSInteger kTagMask = 8801;

@implementation MTRemoteVC {
    NSString *_titleText;
    NSArray *_lines;
    BOOL _infoMode;

    MTRemoteServer *_server;
    UISegmentedControl *_seg;
    UILabel *_addrLabel;
    UIButton *_startBtn;

    // 设置面板
    UIView *_settingMask;
    UITextField *_fPath, *_fUser, *_fPass, *_fPort;
}

- (instancetype)initWithTitle:(NSString *)title body:(NSArray<NSString *> *)lines {
    if ((self = [super init])) {
        _titleText = [title copy];
        _lines = [lines copy];
        _infoMode = YES;
        self.title = title;
    }
    return self;
}

- (instancetype)init {
    if ((self = [super init])) {
        _infoMode = NO;
        self.title = @"远程管理";
        _server = [[MTRemoteServer alloc] init];
        NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
        BOOL ftp = [ud boolForKey:@"mt_remote_ftp"];
        _server.ftpMode = ftp;
        _server.rootPath = [ud stringForKey:@"mt_remote_path"] ?: @"/var/mobile";
        _server.user = [ud stringForKey:@"mt_remote_user"] ?: @"";
        _server.password = [ud stringForKey:@"mt_remote_pass"] ?: @"";
        NSInteger hp = [ud integerForKey:@"mt_remote_port_http"];
        NSInteger fp = [ud integerForKey:@"mt_remote_port_ftp"];
        _server.port = ftp ? (fp > 0 ? fp : 2121) : (hp > 0 ? hp : 8080);
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [MTTheme bg];
    if (_infoMode) { [self buildInfoPage]; return; }
    [self buildRemotePage];
}

#pragma mark - 信息页（MCP 等）

- (void)buildInfoPage {
    self.view.backgroundColor = [UIColor whiteColor];
    UIScrollView *sv = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    sv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:sv];
    CGFloat y = 20;
    for (NSString *line in _lines) {
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(20, y, self.view.bounds.size.width - 40, 0)];
        l.text = line;
        l.font = [UIFont systemFontOfSize:14];
        l.textColor = [UIColor darkGrayColor];
        l.numberOfLines = 0;
        CGSize sz = [l sizeThatFits:CGSizeMake(self.view.bounds.size.width - 40, CGFLOAT_MAX)];
        l.frame = CGRectMake(20, y, self.view.bounds.size.width - 40, sz.height);
        [sv addSubview:l];
        y += sz.height + 12;
    }
    UIBarButtonItem *done = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(doneTapped)];
    self.navigationItem.rightBarButtonItem = done;
    sv.contentSize = CGSizeMake(self.view.bounds.size.width, y + 20);
}

- (void)doneTapped { [self dismissViewControllerAnimated:YES completion:nil]; }

#pragma mark - 远程管理页

- (void)buildRemotePage {
    UIBarButtonItem *done = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(doneTapped)];
    self.navigationItem.rightBarButtonItem = done;

    CGFloat w = self.view.bounds.size.width;
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, MIN(w - 32, 420), 0)];
    card.center = CGPointMake(w / 2, self.view.bounds.size.height / 2);
    card.backgroundColor = [MTTheme panel];
    card.layer.cornerRadius = [MTTheme panelRadius];
    card.clipsToBounds = YES;
    [self.view addSubview:card];

    CGFloat cw = card.bounds.size.width, y = 18;
    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(18, y, cw - 200, 26)];
    t.text = @"远程管理";
    t.font = [UIFont boldSystemFontOfSize:20];
    t.textColor = [MTTheme text];
    [card addSubview:t];

    _seg = [[UISegmentedControl alloc] initWithItems:@[@"HTTP", @"FTP"]];
    _seg.frame = CGRectMake(cw - 158, y, 140, 30);
    _seg.selectedSegmentIndex = _server.ftpMode ? 1 : 0;
    [_seg addTarget:self action:@selector(segChanged) forControlEvents:UIControlEventValueChanged];
    [card addSubview:_seg];
    y += 46;

    UILabel *net = [[UILabel alloc] initWithFrame:CGRectMake(18, y, cw - 36, 20)];
    net.text = @"网络状态";
    net.textAlignment = NSTextAlignmentCenter;
    net.font = [UIFont systemFontOfSize:15];
    net.textColor = [MTTheme textDim];
    [card addSubview:net];
    y += 26;

    UIImageView *wifi = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"wifi"]];
    wifi.tintColor = [MTTheme accent];
    wifi.contentMode = UIViewContentModeScaleAspectFit;
    wifi.frame = CGRectMake(0, y + 6, 64, 48);
    wifi.center = CGPointMake(cw / 2, y + 30);
    [card addSubview:wifi];
    y += 72;

    _addrLabel = [[UILabel alloc] initWithFrame:CGRectMake(18, y, cw - 36, 34)];
    _addrLabel.text = @"未启动";
    _addrLabel.textAlignment = NSTextAlignmentCenter;
    _addrLabel.font = [UIFont systemFontOfSize:13];
    _addrLabel.textColor = [MTTheme textDim];
    _addrLabel.numberOfLines = 0;
    [card addSubview:_addrLabel];
    y += 40;

    UILabel *d1 = [[UILabel alloc] initWithFrame:CGRectMake(18, y, cw - 36, 20)];
    d1.text = @"启动后可以从电脑端远程管理手机文件";
    d1.textAlignment = NSTextAlignmentCenter;
    d1.font = [UIFont systemFontOfSize:14];
    d1.textColor = [MTTheme text];
    [card addSubview:d1];
    y += 30;

    UILabel *d2 = [[UILabel alloc] initWithFrame:CGRectMake(18, y, cw - 36, 20)];
    d2.text = @"该功能需要手机和电脑在同一局域网";
    d2.textAlignment = NSTextAlignmentCenter;
    d2.font = [UIFont systemFontOfSize:12];
    d2.textColor = [MTTheme textDim];
    [card addSubview:d2];
    y += 34;

    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0, y, cw, 0.5)];
    line.backgroundColor = [MTTheme listDividerColor];
    [card addSubview:line];
    y += 1;

    UIButton *start = [UIButton buttonWithType:UIButtonTypeSystem];
    start.frame = CGRectMake(0, y, cw / 3, 46);
    [start setTitle:@"启动" forState:UIControlStateNormal];
    start.titleLabel.font = [UIFont systemFontOfSize:16];
    [start setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    [start addTarget:self action:@selector(startTapped) forControlEvents:UIControlEventTouchUpInside];
    start.tag = 9901;
    [card addSubview:start];
    _startBtn = start;

    UIButton *set = [UIButton buttonWithType:UIButtonTypeSystem];
    set.frame = CGRectMake(cw / 3, y, cw / 3, 46);
    [set setTitle:@"设置" forState:UIControlStateNormal];
    set.titleLabel.font = [UIFont systemFontOfSize:16];
    [set setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    [set addTarget:self action:@selector(settingsTapped) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:set];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.frame = CGRectMake(cw / 3 * 2, y, cw / 3, 46);
    [close setTitle:@"关闭" forState:UIControlStateNormal];
    close.titleLabel.font = [UIFont systemFontOfSize:16];
    [close setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    [close addTarget:self action:@selector(doneTapped) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:close];
    y += 46;

    card.frame = CGRectMake(0, 0, cw, y);
    card.center = CGPointMake(w / 2, self.view.bounds.size.height / 2);
}

- (void)segChanged {
    _server.ftpMode = _seg.selectedSegmentIndex == 1;
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    [ud setBool:_server.ftpMode forKey:@"mt_remote_ftp"];
    [ud synchronize];
    NSInteger defaultPort = _server.ftpMode ? [ud integerForKey:@"mt_remote_port_ftp"] : [ud integerForKey:@"mt_remote_port_http"];
    _server.port = defaultPort > 0 ? defaultPort : (_server.ftpMode ? 2121 : 8080);
    [self stopIfRunning];
}

- (void)stopIfRunning {
    if (_server.running) {
        [_server stop];
        _startBtn.enabled = YES;
        [_startBtn setTitle:@"启动" forState:UIControlStateNormal];
        _addrLabel.text = @"未启动";
    }
}

- (void)startTapped {
    if (_server.running) {
        [self stopIfRunning];
        [_startBtn setTitle:@"已停止" forState:UIControlStateNormal];
        return;
    }
    NSString *err = nil;
    BOOL ok = [_server startWithError:&err];
    if (!ok) {
        [MTAlertCenter showWithTitle:@"启动失败" message:err ?: @"未知错误"];
        return;
    }
    _addrLabel.text = _server.ftpMode
        ? [NSString stringWithFormat:@"ftp://%@:%ld  账号 %@", _server.localAddress, (long)_server.port, _server.user.length ? _server.user : @"任意"]
        : [NSString stringWithFormat:@"http://%@:%ld", _server.localAddress, (long)_server.port];
    [_startBtn setTitle:@"停止" forState:UIControlStateNormal];
}

#pragma mark - 设置面板

- (void)settingsTapped {
    UIWindow *win = self.view.window;
    UIView *mask = [[UIView alloc] initWithFrame:win.bounds];
    mask.backgroundColor = [UIColor colorWithWhite:0 alpha:0.5];
    mask.tag = kTagMask;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissSettings)];
    [mask addGestureRecognizer:tap];

    CGFloat w = MIN(win.bounds.size.width - 40, 420);
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 0)];
    card.backgroundColor = [MTTheme panel];
    card.layer.cornerRadius = [MTTheme panelRadius];
    card.clipsToBounds = YES;
    card.tag = 8802;

    CGFloat cw = w, y = 18;
    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(18, y, cw - 36, 26)];
    t.text = @"设置";
    t.font = [UIFont boldSystemFontOfSize:20];
    t.textColor = [MTTheme text];
    [card addSubview:t];
    y += 44;

    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    NSString *path = [ud stringForKey:@"mt_remote_path"] ?: @"/var/mobile";
    NSString *user = [ud stringForKey:@"mt_remote_user"] ?: @"";
    NSString *pass = [ud stringForKey:@"mt_remote_pass"] ?: @"";
    NSInteger port = _server.port;

    _fPath = [self addField:@"路径" value:path y:&y card:card width:cw];

    UIButton *pick = [UIButton buttonWithType:UIButtonTypeSystem];
    pick.frame = CGRectMake(cw - 48, y - 44, 40, 34);
    [pick setTitle:@"…" forState:UIControlStateNormal];
    [pick addTarget:self action:@selector(pickPath) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:pick];

    _fUser = [self addField:@"账号" value:user y:&y card:card width:cw];
    _fPass = [self addField:@"密码" value:pass y:&y card:card width:cw];
    _fPort = [self addField:@"端口" value:[NSString stringWithFormat:@"%ld", (long)port] y:&y card:card width:cw];
    _fPort.keyboardType = UIKeyboardTypeNumberPad;
    [self addField:@"编码" value:@"UTF-8" y:&y card:card width:cw];

    y += 8;
    UIButton *cancel = [UIButton buttonWithType:UIButtonTypeSystem];
    cancel.frame = CGRectMake(0, y, cw / 2, 46);
    [cancel setTitle:@"取消" forState:UIControlStateNormal];
    [cancel setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    [cancel addTarget:self action:@selector(dismissSettings) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:cancel];

    UIButton *ok = [UIButton buttonWithType:UIButtonTypeSystem];
    ok.frame = CGRectMake(cw / 2, y, cw / 2, 46);
    [ok setTitle:@"确定" forState:UIControlStateNormal];
    [ok setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    [ok addTarget:self action:@selector(applySettings) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:ok];
    y += 46;

    card.frame = CGRectMake(0, 0, cw, y);
    card.center = CGPointMake(win.bounds.size.width / 2, win.bounds.size.height / 2);
    [mask addSubview:card];
    [win addSubview:mask];
    [_fPath becomeFirstResponder];
}

- (UITextField *)addField:(NSString *)title value:(NSString *)value y:(CGFloat *)py card:(UIView *)card width:(CGFloat)cw {
    CGFloat y = *py;
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(18, y, cw - 36, 20)];
    l.text = title;
    l.font = [UIFont systemFontOfSize:13];
    l.textColor = [MTTheme textDim];
    [card addSubview:l];
    UITextField *f = [[UITextField alloc] initWithFrame:CGRectMake(18, y + 22, cw - 36, 34)];
    f.text = value;
    f.font = [UIFont systemFontOfSize:15];
    f.textColor = [MTTheme text];
    f.tintColor = [MTTheme accent];
    f.keyboardAppearance = UIKeyboardAppearanceDark;
    [card addSubview:f];
    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(18, y + 56, cw - 36, 0.5)];
    line.backgroundColor = [MTTheme listDividerColor];
    [card addSubview:line];
    *py = y + 66;
    return f;
}

- (void)pickPath {
    NSArray *common = @[@"/var/mobile", @"/var/mobile/Downloads", @"/var/mobile/Documents", @"/var/mobile/Media", @"/"];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"选择路径" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *p in common) {
        [ac addAction:[UIAlertAction actionWithTitle:p style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            self->_fPath.text = p;
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    ac.popoverPresentationController.sourceView = self.view;
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)dismissSettings {
    for (UIView *v in self.view.window.subviews) if (v.tag == kTagMask) [v removeFromSuperview];
    [self.view endEditing:YES];
}

- (void)applySettings {
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    [ud setObject:(_fPath.text.length ? _fPath.text : @"/var/mobile") forKey:@"mt_remote_path"];
    [ud setObject:_fUser.text ?: @"" forKey:@"mt_remote_user"];
    [ud setObject:_fPass.text ?: @"" forKey:@"mt_remote_pass"];
    NSInteger port = [_fPort.text integerValue];
    if (port <= 0 || port > 65535) port = _server.ftpMode ? 2121 : 8080;
    if (_server.ftpMode) [ud setInteger:port forKey:@"mt_remote_port_ftp"];
    else [ud setInteger:port forKey:@"mt_remote_port_http"];
    [ud synchronize];
    _server.rootPath = [ud stringForKey:@"mt_remote_path"];
    _server.user = [ud stringForKey:@"mt_remote_user"];
    _server.password = [ud stringForKey:@"mt_remote_pass"];
    _server.port = port;
    [self dismissSettings];
    [self stopIfRunning];
    _addrLabel.text = [NSString stringWithFormat:@"已保存 · 端口 %ld，点「启动」生效", (long)port];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_server stop];
}

@end
