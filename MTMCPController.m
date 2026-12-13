#import "MTMCPController.h"
#import "MTMCPServer.h"
#import "MTTheme.h"
#import "MTAlertCenter.h"
#import "MTiPadCompat.h"

@interface MTMCPController ()
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UILabel *localLabel;
@property (nonatomic, strong) UILabel *lanLabel;
@property (nonatomic, strong) UIButton *startBtn;
@end

@implementation MTMCPController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [MTTheme bg];
    [self buildUI];
    MTAutoresizeForResize(self.view, YES);
}

- (void)buildUI {
    CGFloat w = self.view.bounds.size.width;
    CGFloat cardW = MIN(w - 40, 520);
    CGFloat x = (w - cardW) / 2.0;
    CGFloat y = 84;

    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(x, y, cardW, 0)];
    card.backgroundColor = [MTTheme isGlass] ? [UIColor colorWithWhite:0.13 alpha:0.96] : [MTTheme panel];
    card.layer.cornerRadius = 12;
    card.clipsToBounds = YES;
    _card = card;
    [self.view addSubview:card];

    // 标题行 + 右上角三个图标
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, 20, cardW - 160, 32)];
    title.text = @"MCP 服务";
    title.font = [UIFont systemFontOfSize:22 weight:UIFontWeightSemibold];
    title.textColor = [MTTheme text];
    [card addSubview:title];

    NSArray *icons = @[@"list.bullet.rectangle", @"clock.arrow.circlepath", @"questionmark.circle"];
    for (NSInteger i = 0; i < icons.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(cardW - 20 - (icons.count - i) * 40, 22, 34, 30);
        [b setImage:[UIImage systemImageNamed:icons[i]] forState:UIControlStateNormal];
        b.tintColor = [MTTheme textDim];
        b.tag = i;
        [b addTarget:self action:@selector(iconTapped:) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:b];
    }

    CGFloat ty = 66;
    UILabel *desc = [self bodyLabel:@"将支持 MCP 的 AI 工具连接到 MT，即可协助分析与修改 APK，以及读取、编辑和管理文件。详细使用说明请点击右上角的帮助按钮。"];
    desc.frame = CGRectMake(20, ty, cardW - 40, 0);
    [self fitHeight:desc width:cardW - 40];
    [card addSubview:desc];
    ty = CGRectGetMaxY(desc.frame) + 14;

    UILabel *desc2 = [self bodyLabel:@"MT 在后台时，系统可能暂停其进程，导致无法连接 MCP 服务。启用悬浮球有助于保持服务运行。"];
    desc2.frame = CGRectMake(20, ty, cardW - 40, 0);
    [self fitHeight:desc2 width:cardW - 40];
    [card addSubview:desc2];
    ty = CGRectGetMaxY(desc2.frame) + 12;

    UILabel *warn = [self bodyLabel:@"为避免服务中断，请允许 MT 忽略电池优化 >>"];
    warn.textColor = [UIColor colorWithRed:1.0 green:0.72 blue:0.22 alpha:1.0];
    warn.frame = CGRectMake(20, ty, cardW - 40, 0);
    [self fitHeight:warn width:cardW - 40];
    [card addSubview:warn];
    ty = CGRectGetMaxY(warn.frame) + 16;

    UILabel *localTitle = [self bodyLabel:@"本机地址"];
    localTitle.frame = CGRectMake(20, ty, cardW - 40, 22);
    [card addSubview:localTitle]; ty += 24;
    _localLabel = [self bodyLabel:@"服务未启动"];
    _localLabel.textColor = [MTTheme textDim];
    _localLabel.frame = CGRectMake(20, ty, cardW - 40, 22);
    [card addSubview:_localLabel]; ty += 32;

    UILabel *lanTitle = [self bodyLabel:@"局域网地址"];
    lanTitle.frame = CGRectMake(20, ty, cardW - 40, 22);
    [card addSubview:lanTitle]; ty += 24;
    _lanLabel = [self bodyLabel:@"服务未启动"];
    _lanLabel.textColor = [MTTheme textDim];
    _lanLabel.frame = CGRectMake(20, ty, cardW - 40, 22);
    [card addSubview:_lanLabel]; ty += 40;

    // 底部按钮：启动 / 设置 / 关闭
    _startBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _startBtn.frame = CGRectMake(20, ty, 90, 36);
    _startBtn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    [_startBtn setTitle:@"启动" forState:UIControlStateNormal];
    _startBtn.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    [_startBtn setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    [_startBtn addTarget:self action:@selector(toggleService) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:_startBtn];

    UIButton *setBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    setBtn.frame = CGRectMake(cardW - 170, ty, 60, 36);
    [setBtn setTitle:@"设置" forState:UIControlStateNormal];
    setBtn.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    [setBtn setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    [setBtn addTarget:self action:@selector(openSettings) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:setBtn];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(cardW - 100, ty, 60, 36);
    [closeBtn setTitle:@"关闭" forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    [closeBtn setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    [closeBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:closeBtn];

    ty += 56;
    card.frame = CGRectMake(x, y, cardW, ty);
    [self refreshState];
}

- (UILabel *)bodyLabel:(NSString *)text {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectZero];
    l.text = text;
    l.numberOfLines = 0;
    l.font = [UIFont systemFontOfSize:15];
    l.textColor = [MTTheme text];
    return l;
}

- (void)fitHeight:(UILabel *)l width:(CGFloat)w {
    CGSize sz = [l sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)];
    l.frame = CGRectMake(l.frame.origin.x, l.frame.origin.y, w, sz.height);
}

- (void)refreshState {
    MTMCPServer *s = [MTMCPServer shared];
    if (s.running) {
        _localLabel.text = s.localAddress;
        _localLabel.textColor = [MTTheme text];
        _lanLabel.text = s.lanAddress ?: @"未获取到局域网 IP";
        _lanLabel.textColor = [MTTheme text];
        [_startBtn setTitle:@"停止" forState:UIControlStateNormal];
    } else {
        _localLabel.text = @"服务未启动";
        _lanLabel.text = @"服务未启动";
        _localLabel.textColor = [MTTheme textDim];
        _lanLabel.textColor = [MTTheme textDim];
        [_startBtn setTitle:@"启动" forState:UIControlStateNormal];
    }
}

- (void)toggleService {
    MTMCPServer *s = [MTMCPServer shared];
    if (s.running) {
        [s stop];
        [self showToast:@"MCP 服务已停止"];
        [self refreshState];
        return;
    }
    NSInteger port = [[NSUserDefaults standardUserDefaults] integerForKey:@"mt_mcp_port"];
    if (port <= 0) port = 8737;
    NSString *err = nil;
    if ([s startWithPort:port error:&err]) {
        [self showToast:[NSString stringWithFormat:@"MCP 服务已启动：端口 %ld", (long)port]];
    } else {
        [MTAlertCenter showWithTitle:@"启动失败" message:err ?: @"未知错误"];
    }
    [self refreshState];
}

- (void)openSettings {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"MCP 设置" message:@"服务端口（默认 8737）" preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        NSInteger p = [[NSUserDefaults standardUserDefaults] integerForKey:@"mt_mcp_port"];
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = [NSString stringWithFormat:@"%ld", (long)(p > 0 ? p : 8737)];
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSInteger p = [ac.textFields.firstObject.text integerValue];
        if (p < 1024 || p > 65535) { [MTAlertCenter showWithTitle:@"端口无效" message:@"请填 1024–65535 之间"]; return; }
        [[NSUserDefaults standardUserDefaults] setInteger:p forKey:@"mt_mcp_port"];
        MTMCPServer *s = [MTMCPServer shared];
        if (s.running) { [s stop]; NSString *e = nil; [s startWithPort:p error:&e]; }
        [self refreshState];
        [self showToast:@"已保存，重启服务后生效"];   // 运行中已直接重启
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)iconTapped:(UIButton *)b {
    if (b.tag == 2) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"MCP 使用说明"
            message:@"1. 启动服务后得到形如 http://IP:端口/mcp 的地址。\n2. 在 Claude Desktop / Cursor 等支持 MCP 的客户端中添加 “HTTP / Streamable HTTP” 类型的 MCP 服务器，填入该地址。\n3. 可用工具：fs_list、fs_read、fs_write、fs_mkdir、fs_delete、fs_move、fs_stat、fs_search。\n4. 同一 Wi-Fi 下用局域网地址；仅本机用 127.0.0.1。\n5. 服务只在你点“启动”后运行，退出应用即停止。"
            preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
    } else if (b.tag == 0) {
        [MTAlertCenter showWithTitle:@"已注册工具" message:@"fs_list / fs_read / fs_write / fs_mkdir / fs_delete / fs_move / fs_stat / fs_search"];
    } else {
        [MTAlertCenter showWithTitle:@"最近请求" message:@"服务启动后，AI 客户端的每次工具调用都会显示在「Activity 记录」里。"];
    }
}

- (void)closeTapped { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)showToast:(NSString *)msg {
    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width - 80, 36)];
    t.text = msg;
    t.textAlignment = NSTextAlignmentCenter;
    t.font = [UIFont systemFontOfSize:14];
    t.textColor = [UIColor whiteColor];
    t.backgroundColor = [UIColor colorWithWhite:0 alpha:0.82];
    t.layer.cornerRadius = 8;
    t.clipsToBounds = YES;
    t.center = CGPointMake(CGRectGetMidX(self.view.bounds), CGRectGetMaxY(self.view.bounds) - 90);
    [self.view addSubview:t];
    [self.view addSubview:t];
    t.alpha = 0;
    [UIView animateWithDuration:0.2 animations:^{ t.alpha = 1; } completion:^(BOOL f) {
        [UIView animateWithDuration:0.3 delay:1.6 options:0 animations:^{ t.alpha = 0; } completion:^(BOOL f2) { [t removeFromSuperview]; }];
    }];
}

@end
