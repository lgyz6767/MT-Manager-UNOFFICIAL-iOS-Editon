#import "MTSettingsController.h"
#import "MTFileVectorIcon.h"
#import "MTTheme.h"
#import "MTArchive.h"
#import "MTJBPath.h"
#import "MTThemeCustomizeController.h"
#import "MTIconScale.h"
#import "MTHaptic.h"
#import "MTMaterialRipple.h"
#import "MTM3Controls.h"
#import "MTShell.h"
#import "MTiPadCompat.h"
#import <objc/runtime.h>

NSString *const MTThemeSettingsChangedNotification = @"MTThemeSettingsChanged";

@interface MTSettingsController ()
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UILabel *valueLabel;        // 分割线
@property (nonatomic, strong) UILabel *shadowValueLabel;
@property (nonatomic, strong) UILabel *blurValueLabel;
@property (nonatomic, strong) UILabel *fontValueLabel;
@property (nonatomic, strong) UILabel *iconValueLabel;
@property (nonatomic, strong) UILabel *textSizeValueLabel;
@property (nonatomic, strong) UISwitch *monoSwitch;
@property (nonatomic, strong) UILabel *menuWidthValueLabel;
@property (nonatomic, strong) UISegmentedControl *seg;
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, strong) UISlider *shadowSlider;
@property (nonatomic, strong) UISlider *blurSlider;
@property (nonatomic, strong) UISlider *sidebarSlider;
@property (nonatomic, strong) UILabel *sidebarValueLabel;
@property (nonatomic, strong) UISlider *lineWidthSlider;
@property (nonatomic, strong) UILabel *lineWidthLabel;
@property (nonatomic, strong) UISlider *sidebarRowSlider;
@property (nonatomic, strong) UILabel *sidebarRowLabel;
@property (nonatomic, strong) UISlider *sidebarFontSlider;
@property (nonatomic, strong) UILabel *sidebarFontLabel;
@property (nonatomic, strong) UISlider *fontSlider;
@property (nonatomic, strong) UISlider *iconSlider;
@property (nonatomic, strong) UISlider *rowSlider;
@property (nonatomic, strong) UISlider *animSlider;
@property (nonatomic, strong) UISlider *distSlider;
@property (nonatomic, strong) UISlider *refreshSlider;
@property (nonatomic, strong) UILabel *refreshValueLabel;
@property (nonatomic, strong) UISlider *topBarSlider;
@property (nonatomic, strong) UISlider *bottombarSlider;
@property (nonatomic, strong) UILabel *topBarValueLabel;
@property (nonatomic, strong) UISlider *topTextOffSlider;
@property (nonatomic, strong) UINavigationBar *navBar;
@property (nonatomic, strong) UIView *navBg;
@property (nonatomic, strong) UILabel *topTextOffValueLabel;
@property (nonatomic, strong) UISlider *syncIconSlider;
@property (nonatomic, strong) UILabel *syncIconValueLabel;
@property (nonatomic, strong) UILabel *bottombarValueLabel;
@property (nonatomic, strong) UILabel *toolbarIconValueLabel;
@property (nonatomic, strong) UISegmentedControl *multiSeg;
@property (nonatomic, strong) UISegmentedControl *dirSeg;
@property (nonatomic, strong) UISwitch *animSwitch;
@property (nonatomic, strong) UISwitch *debugSwitch;
@property (nonatomic, strong) UILabel *rowValueLabel;
@property (nonatomic, strong) UILabel *animValueLabel;
@property (nonatomic, strong) UILabel *distValueLabel;
@property (nonatomic, strong) UISwitch *textSwitch;
@property (nonatomic, strong) UISwitch *lockSwitch;
@property (nonatomic, strong) UISwitch *androidAlertSwitch;
@property (nonatomic, strong) UISwitch *m3Switch;
@property (nonatomic, strong) UISlider *titleOffsetSlider;
@property (nonatomic, strong) UILabel *titleOffsetValueLabel;
@property (nonatomic, strong) UISwitch *shareLogSwitch;
@property (nonatomic, strong) UISwitch *filzaSwitch;
@property (nonatomic, strong) UISwitch *dpiAdaptiveSwitch;
@property (nonatomic, strong) UISlider *dpiSlider;
@property (nonatomic, strong) UILabel  *dpiValueLabel;
@property (nonatomic, strong) UILabel *hint;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *sectionIndex;
@property (nonatomic, strong) UITextField *searchField;
@property (nonatomic, strong) UIView *searchBar;
@property (nonatomic, strong) UIView *searchResults;
@property (nonatomic, assign) BOOL resizeReady;
@end

@implementation MTSettingsController

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIEdgeInsets si = self.view.safeAreaInsets;
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;
    CGFloat navH = si.top + 44;
    self.navBg.frame = CGRectMake(0, 0, W, navH);
    self.navBar.frame = CGRectMake(0, si.top, W, 44);
    CGFloat searchH = 48;
    self.searchBar.frame = CGRectMake(0, navH, W, searchH);
    self.searchField.frame = CGRectMake(16, 8, W - 32, 32);
    // 各设置行在 viewDidLoad 里按当时宽度排好；补上伸缩规则，转屏 / iPad 改窗口大小时跟着变宽变窄
    if (!self.resizeReady && self.scroll) {
        self.resizeReady = YES;
        MTAutoresizeForResize(self.scroll, NO);
    }
    self.scroll.frame = CGRectMake(0, navH + searchH, W, H - navH - searchH - si.bottom);
    self.scroll.contentSize = CGSizeMake(W, self.scroll.contentSize.height);
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [MTTheme bg];

    CGFloat W = [UIScreen mainScreen].bounds.size.width;
    self.navBg = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 64)];
    self.navBg.backgroundColor = [MTTheme topBarColor];
    [self.view addSubview:self.navBg];
    UINavigationBar *bar = [[UINavigationBar alloc] initWithFrame:CGRectMake(0, 0, W, 64)];
    self.navBar = bar;
    bar.barStyle = UIBarStyleBlack;
    bar.barTintColor = [MTTheme topBarColor];
    bar.tintColor = [MTTheme topBarTextColor];
    UINavigationItem *item = [[UINavigationItem alloc] initWithTitle:@"设置"];
    item.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"完成" style:UIBarButtonItemStyleDone
                                                              target:self action:@selector(done)];
    [bar setItems:@[item]];
    [self.view addSubview:bar];

    // 顶部搜索：固定一条搜索框，列表内容整体下移，不随滚动跑掉
    _sectionIndex = [NSMutableArray array];
    CGFloat searchH = 48;
    UIView *searchBar = [[UIView alloc] initWithFrame:CGRectMake(0, 64, W, searchH)];
    searchBar.backgroundColor = [MTTheme topBarColor];
    self.searchBar = searchBar;
    [self.view addSubview:searchBar];
    _searchField = [[UITextField alloc] initWithFrame:CGRectMake(16, 8, W - 32, 32)];
    _searchField.backgroundColor = [MTTheme cell];
    _searchField.placeholder = @"搜索设置项";
    _searchField.textColor = [MTTheme text];
    _searchField.font = [UIFont systemFontOfSize:14];
    _searchField.clearButtonMode = UITextFieldViewModeWhileEditing;
    _searchField.returnKeyType = UIReturnKeySearch;
    _searchField.leftView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"magnifyingglass"]];
    _searchField.leftViewMode = UITextFieldViewModeAlways;
    _searchField.leftView.frame = CGRectMake(0, 0, 28, 28);
    _searchField.leftView.contentMode = UIViewContentModeCenter;
    _searchField.layer.cornerRadius = 8;
    _searchField.clipsToBounds = YES;
    [_searchField addTarget:self action:@selector(searchChanged:) forControlEvents:UIControlEventEditingChanged];
    [searchBar addSubview:_searchField];

    _scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 64 + searchH, W, self.view.bounds.size.height - 64 - searchH)];
    _scroll.alwaysBounceVertical = YES;
    [self.view addSubview:_scroll];

    CGFloat y = 24;
    CGFloat w = W;

    // 压缩包引擎（预览/解压优先方案）
    [self addLabel:@"压缩包引擎" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    UISegmentedControl *engSeg = [[UISegmentedControl alloc] initWithItems:@[@"自动（推荐）", @"内置 zip", @"内置 7z"]];
    engSeg.frame = CGRectMake(16, y, w - 32, 34);
    engSeg.selectedSegmentIndex = MIN(2, MAX(0, (NSInteger)MTArchiveEngine()));
    [engSeg addTarget:self action:@selector(archiveEngineChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:engSeg]; y += 48;
    UILabel *engHint = [self addLabel:@"自动 = libarchive 全格式（zip / 7z / rar / tar / gz / bz2 / xz / cab / iso）；内置 zip 为自研解析；内置 7z 为 LZMA SDK，只认 LZMA/LZMA2/Copy" frame:CGRectMake(16, y, w - 32, 18)];
    engHint.font = [UIFont systemFontOfSize:12];
    engHint.textColor = [MTTheme textDim];
    engHint.numberOfLines = 0;
    engHint.frame = CGRectMake(16, y, w - 32, 32);
    y += 46;

    // 主题
    [self addLabel:@"主题" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _seg = [[UISegmentedControl alloc] initWithItems:@[@"MT黑", @"MT黑色", @"浅色", @"跟随系统", @"自定义"]];
    _seg.frame = CGRectMake(16, y, w - 32, 34);
    _seg.selectedSegmentIndex = [MTSettingsController segIndexForThemeMode:[MTTheme rawMode]];
    if ([MTThemeCustomizeController customEnabled]) _seg.selectedSegmentIndex = 4;
    [_seg addTarget:self action:@selector(themeChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_seg]; y += 48;
    // 自定义主题入口
    UIButton *customTheme = [UIButton buttonWithType:UIButtonTypeSystem];
    customTheme.frame = CGRectMake(16, y, w - 32, 34);
    [customTheme setTitle:@"自定义主题 ›" forState:UIControlStateNormal];
    customTheme.titleLabel.font = [UIFont systemFontOfSize:15];
    [customTheme setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    customTheme.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    [customTheme addTarget:self action:@selector(openThemeCustomize) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:customTheme]; y += 46;

    // 应用图标：原生 / 液态玻璃（切换后复制图标文件并刷新注册，需手动 Respring 生效）
    [self addLabel:@"应用图标（切换后 Respring 生效）" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    UISegmentedControl *iconSeg = [[UISegmentedControl alloc] initWithItems:@[@"原生图标", @"液态玻璃"]];
    iconSeg.frame = CGRectMake(16, y, w - 32, 34);
    iconSeg.selectedSegmentIndex = [[NSUserDefaults standardUserDefaults] boolForKey:@"mt_icon_liquid"] ? 1 : 0;
    [iconSeg addTarget:self action:@selector(iconStyleChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:iconSeg]; y += 48;

    // 面板圆角（关于面板 / 应用详情 / 按钮）
    [self addLabel:@"面板圆角" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    UISlider *corner = [self addSlider:CGRectMake(16, y, w - 110, 30) min:0 max:24 key:@"mt_corner_radius" def:10
                                action:@selector(cornerChanged:)];
    UILabel *cornerVal = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0fpt", corner.value]];
    [cornerVal setTag:7788];
    [_scroll addSubview:cornerVal]; y += 54;

    // 分割栏宽度
    [self addLabel:@"中间分割栏宽度" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _slider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:0 max:16 key:@"mt_divider_width" def:6
                       action:@selector(dividerChanged:)];
    _valueLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0fpt", _slider.value]];
    [_scroll addSubview:_valueLabel]; y += 54;
    _hint = [self addLabel:@"调到 0 即隐藏分割栏（双栏紧贴）" frame:CGRectMake(16, y, w - 32, 18)];
    _hint.font = [UIFont systemFontOfSize:12]; y += 34;

    // 副栏阴影：扩散度 + 深度
    [self addLabel:@"副栏阴影扩散度" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _blurSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:4 max:48 key:@"mt_shadow_blur" def:16
                           action:@selector(blurChanged:)];
    _blurValueLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0f", _blurSlider.value]];
    y += 54;
    [self addLabel:@"副栏阴影深度" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _shadowSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:0 max:1 key:@"mt_shadow_depth" def:0.32
                             action:@selector(shadowChanged:)];
    _shadowValueLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0f%%", _shadowSlider.value * 100]];
    [_scroll addSubview:_shadowValueLabel]; y += 54;

    // 侧边栏宽度
    [self addLabel:@"侧边栏宽度" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _sidebarSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:180 max:480 key:@"mt_sidebar_w" def:300
                              action:@selector(sidebarChanged:)];
    _sidebarValueLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0f", _sidebarSlider.value]];
    y += 54;

    // 底栏分割线宽度（0=关闭，精确到 0.01pt）
    [self addLabel:@"底栏分割线宽度（0=关闭，0.01 精度）" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _lineWidthSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:0 max:6 key:@"mt_bottombar_line_w" def:0
                                action:@selector(lineWidthChanged:)];
    _lineWidthLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.2fpt", _lineWidthSlider.value]];
    y += 54;

    // 侧边栏行高 / 文字大小
    [self addLabel:@"侧边栏行高" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _sidebarRowSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:36 max:72 key:@"mt_sidebar_row_h" def:48
                                 action:@selector(sidebarRowChanged:)];
    _sidebarRowLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0fpt", _sidebarRowSlider.value]];
    y += 54;
    [self addLabel:@"侧边栏文字大小" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _sidebarFontSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:11 max:22 key:@"mt_sidebar_font" def:15
                                  action:@selector(sidebarFontChanged:)];
    _sidebarFontLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0fpt", _sidebarFontSlider.value]];
    y += 54;

    // 工具栏文字
    [self addLabel:@"底部工具栏显示文字" frame:CGRectMake(16, y, w - 32, 20)];
    _textSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(w - 70, y - 6, 60, 30)];
    NSNumber *savedT = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_toolbar_text"];
    _textSwitch.on = savedT ? [savedT boolValue] : YES;
    [_textSwitch addTarget:self action:@selector(textChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_textSwitch]; y += 40;

    // 只读文件显示锁图标
    [self addLabel:@"只读文件显示锁图标" frame:CGRectMake(16, y, w - 90, 20)];
    _lockSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(w - 70, y - 6, 60, 30)];
    NSNumber *savedLock = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_lock_icon"];
    _lockSwitch.on = savedLock ? [savedLock boolValue] : YES;
    [_lockSwitch addTarget:self action:@selector(lockIconChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_lockSwitch]; y += 40;

    // 安卓 Material 风格弹窗（开启后提示/确认弹窗不走系统 alert）
    [self addLabel:@"安卓风格弹窗（应用内方形弹窗）" frame:CGRectMake(16, y, w - 90, 20)];
    _androidAlertSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(w - 70, y - 6, 60, 30)];
    NSNumber *savedAlert = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_android_alert"];
    _androidAlertSwitch.on = savedAlert ? [savedAlert boolValue] : YES;
    [_androidAlertSwitch addTarget:self action:@selector(androidAlertChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_androidAlertSwitch]; y += 40;

    // 使用安卓 Material 3 控件：开关/滑块/弹窗全部换成本工程自绘的安卓同款
    [self addLabel:@"使用安卓 Material 3 控件" frame:CGRectMake(16, y, w - 90, 20)];
    _m3Switch = [[UISwitch alloc] initWithFrame:CGRectMake(w - 70, y - 6, 60, 30)];
    _m3Switch.on = MTM3Enabled();
    [_m3Switch addTarget:self action:@selector(m3ControlsChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_m3Switch]; y += 40;

    // 列表字体大小
    [self addLabel:@"列表字体大小" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _fontSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:9 max:22 key:@"mt_font_size" def:15
                           action:@selector(fontChanged:)];
    _fontValueLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0fpt", _fontSlider.value]];
    [_scroll addSubview:_fontValueLabel]; y += 54;

    // 图标模式：内置 SVG 解析 / 包内 PNG 图片
    [self addLabel:@"图标模式" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    UISegmentedControl *iconModeSeg = [[UISegmentedControl alloc] initWithItems:@[@"SVG 解析", @"PNG 图片"]];
    iconModeSeg.frame = CGRectMake(16, y, w - 32, 32);
    iconModeSeg.selectedSegmentIndex = [MTFileVectorIcon usesPNGIcons] ? 1 : 0;
    iconModeSeg.backgroundColor = [MTTheme cell];
    iconModeSeg.selectedSegmentTintColor = [UIColor colorWithRed:0.24 green:0.51 blue:0.96 alpha:1.0];   // 固定蓝，不用主题 accent（MT 主题 accent 是白色）
    [iconModeSeg setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor colorWithWhite:0.85 alpha:1.0]} forState:UIControlStateNormal];
    [iconModeSeg setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor whiteColor]} forState:UIControlStateSelected];
    [iconModeSeg addTarget:self action:@selector(iconModeChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:iconModeSeg]; y += 40;
    UILabel *modeTip = [[UILabel alloc] initWithFrame:CGRectMake(16, y, w - 32, 32)];
    modeTip.text = @"SVG 解析：内置 path 渲染，任意颜色；PNG 图片：用包内图标，笔画更稳定，不会穿模。切换后重启应用生效。";
    modeTip.numberOfLines = 2;
    modeTip.font = [UIFont systemFontOfSize:12];
    modeTip.textColor = [MTTheme textDim];
    [_scroll addSubview:modeTip]; y += 42;

    // 图标大小
    [self addLabel:@"图标大小" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _iconSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:24 max:64 key:@"mt_icon_size" def:44
                           action:@selector(iconChanged:)];
    _iconValueLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0fpt", _iconSlider.value]];
    [_scroll addSubview:_iconValueLabel]; y += 60;

    // DPI：自适应开关（默认开启；开启时忽略自定义 DPI）
    [self addLabel:@"自适应 DPI（按屏幕宽度缩放）" frame:CGRectMake(16, y, w - 90, 20)];
    _dpiAdaptiveSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(w - 70, y - 6, 60, 30)];
    NSNumber *savedDpiAd = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_dpi_adaptive"];
    _dpiAdaptiveSwitch.on = savedDpiAd ? [savedDpiAd boolValue] : YES;
    [_dpiAdaptiveSwitch addTarget:self action:@selector(dpiAdaptiveChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_dpiAdaptiveSwitch]; y += 40;

    // 自定义 DPI（320 = 基准；仅自适应关闭时生效）
    [self addLabel:@"自定义 DPI（320 为基准）" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _dpiSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:120 max:480 key:@"mt_dpi_custom" def:320
                          action:@selector(dpiChanged:)];
    _dpiSlider.enabled = !_dpiAdaptiveSwitch.on;
    _dpiValueLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0f", _dpiSlider.value]];
    [_scroll addSubview:_dpiValueLabel]; y += 54;

    // 文本查看器字号
    [self addLabel:@"文本查看器字号" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    UISlider *textSizeSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:9 max:30 key:@"mt_text_size" def:13
                                        action:@selector(textSizeChanged:)];
    _textSizeValueLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0fpt", textSizeSlider.value]];
    [_scroll addSubview:_textSizeValueLabel]; y += 54;

    // 文本查看器等宽字体
    [self addLabel:@"文本查看器等宽字体" frame:CGRectMake(16, y, w - 32, 20)];
    _monoSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(w - 70, y - 6, 60, 30)];
    NSNumber *savedMono = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_text_mono"];
    _monoSwitch.on = savedMono ? [savedMono boolValue] : YES;
    [_monoSwitch addTarget:self action:@selector(monoChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_monoSwitch]; y += 54;

    // 列表行高
    [self addLabel:@"列表行高" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _rowSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:40 max:84 key:@"mt_row_height" def:52
                          action:@selector(rowChanged:)];
    _rowValueLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0fpt", _rowSlider.value]];
    [_scroll addSubview:_rowValueLabel]; y += 54;

    // 标题/副标题左右偏移（文件列表 cell 内文字相对默认位置左右移动）
    [self addLabel:@"标题/副标题左右偏移" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _titleOffsetSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:-80 max:80 key:@"mt_title_offset" def:0
                                  action:@selector(titleOffsetChanged:)];
    _titleOffsetValueLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%+.0fpt", _titleOffsetSlider.value]];
    [_scroll addSubview:_titleOffsetValueLabel]; y += 54;

    // 分享日志（写入 /var/mobile/Documents/MTFile/share.log 方便排查）
    [self addLabel:@"分享日志" frame:CGRectMake(16, y, w - 32, 20)];
    _shareLogSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(w - 70, y - 6, 60, 30)];
    _shareLogSwitch.on = [MTTheme shareLogEnabled];
    [_shareLogSwitch addTarget:self action:@selector(shareLogChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_shareLogSwitch]; y += 40;

    // 分享入口修复：越狱环境没有 pluginkit，扩展只能靠 pkd 重扫才会进分享面板
    UIButton *fixShare = [UIButton buttonWithType:UIButtonTypeSystem];
    fixShare.frame = CGRectMake(16, y, w - 32, 44);
    fixShare.backgroundColor = [MTTheme cell];
    fixShare.layer.cornerRadius = 10;
    [fixShare setTitle:@"修复分享入口（重启 pkd + 重新注册）" forState:UIControlStateNormal];
    [fixShare setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    fixShare.titleLabel.font = [UIFont systemFontOfSize:14];
    [fixShare addTarget:self action:@selector(fixShareEntryTapped) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:fixShare]; y += 56;

    // 接管 filza:// 链接（Filza 的越狱文件链接协议，其它 App / 网页常用它来调起文件管理器）
    [self addLabel:@"接管 filza:// 链接" frame:CGRectMake(16, y, w - 32, 20)];
    _filzaSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(w - 70, y - 6, 60, 30)];
    NSNumber *fz = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_handle_filza"];
    _filzaSwitch.on = fz ? [fz boolValue] : YES;
    [_filzaSwitch addTarget:self action:@selector(filzaChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_filzaSwitch]; y += 40;
    UILabel *fzHint = [self addLabel:@"开：filza://view/路径 这类链接由 MTFile 打开并跳到对应目录；关：尽量转发给已安装的 Filza，转发不出去则提示。"
                                frame:CGRectMake(16, y, w - 32, 18)];
    fzHint.font = [UIFont systemFontOfSize:12];
    fzHint.textColor = [MTTheme textDim];
    fzHint.numberOfLines = 0;
    fzHint.frame = CGRectMake(16, y, w - 32, 34);
    y += 46;

    // 进入文件夹动画时长
    [self addLabel:@"进入文件夹动画" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _animSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:0 max:0.5 key:@"mt_enter_anim" def:0.1
                           action:@selector(animChanged:)];
    _animValueLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.2fs", _animSlider.value]];
    [_scroll addSubview:_animValueLabel]; y += 54;

    // 多选触发距离（向左滑多少触发多选）
    [self addLabel:@"多选触发距离" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _distSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:10 max:100 key:@"mt_multisel_dist" def:24
                           action:@selector(distChanged:)];
    _distValueLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0fpt", _distSlider.value]];
    [_scroll addSubview:_distValueLabel]; y += 54;

    // 下拉刷新触发距离
    [self addLabel:@"下拉刷新触发距离" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _refreshSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:80 max:260 key:@"mt_refresh_threshold" def:120
                              action:@selector(refreshThresholdChanged:)];
    _refreshValueLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0fpt", _refreshSlider.value]];
    [_scroll addSubview:_refreshValueLabel]; y += 54;

    // 长按菜单样式（0=iOS 上下文菜单，1=安卓还原两列菜单）
    [self addLabel:@"菜单样式（长按 / 右上角三点）" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _multiSeg = [[UISegmentedControl alloc] initWithItems:@[@"iOS 系统菜单", @"安卓两列菜单"]];
    _multiSeg.frame = CGRectMake(16, y, w - 32, 34);
    NSNumber *savedM = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_longpress_style"];
    _multiSeg.selectedSegmentIndex = savedM ? [savedM integerValue] : 0;
    [_multiSeg addTarget:self action:@selector(multiModeChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_multiSeg]; y += 54;

    // 菜单宽度（0=按文字自适应，1=自定义）
    [self addLabel:@"菜单宽度（长按 / 三点）" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    UISegmentedControl *wmSeg = [[UISegmentedControl alloc] initWithItems:@[@"自适应", @"自定义"]];
    wmSeg.frame = CGRectMake(16, y, w - 32, 34);
    NSNumber *savedWM = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_menu_width_mode"];
    wmSeg.selectedSegmentIndex = savedWM ? [savedWM integerValue] : 0;
    wmSeg.tag = 7021;
    [wmSeg addTarget:self action:@selector(menuWidthModeChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:wmSeg]; y += 46;

    _menuWidthValueLabel = [[UILabel alloc] initWithFrame:CGRectMake(w - 120, y, 104, 18)];
    _menuWidthValueLabel.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    _menuWidthValueLabel.textColor = [MTTheme textDim];
    _menuWidthValueLabel.textAlignment = NSTextAlignmentRight;
    [_scroll addSubview:_menuWidthValueLabel]; y += 24;
    UISlider *wSlider = [[UISlider alloc] initWithFrame:CGRectMake(16, y, w - 32, 30)];
    wSlider.minimumValue = 170; wSlider.maximumValue = 400;
    NSNumber *savedWV = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_menu_width"];
    wSlider.value = savedWV ? [savedWV floatValue] : 280;
    wSlider.tag = 7022;
    [wSlider addTarget:self action:@selector(menuWidthChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:wSlider];
    _menuWidthValueLabel.text = [NSString stringWithFormat:@"%.0fpt", wSlider.value];
    y += 46;

    // 多选滑动方向（0=左滑触发，1=右滑触发）
    [self addLabel:@"多选滑动方向" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _dirSeg = [[UISegmentedControl alloc] initWithItems:@[@"左滑", @"右滑"]];
    _dirSeg.frame = CGRectMake(16, y, w - 32, 34);
    NSNumber *savedDir = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_multisel_dir"];
    _dirSeg.selectedSegmentIndex = savedDir ? [savedDir integerValue] : 0;
    [_dirSeg addTarget:self action:@selector(dirChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_dirSeg]; y += 54;

    // 多选滑动动画（关掉后行不跟手移动，只保留触发时的蓝色高亮）
    [self addLabel:@"多选滑动动画" frame:CGRectMake(16, y, w - 32, 20)];
    _animSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(w - 70, y - 6, 60, 30)];
    NSNumber *savedA = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_multisel_anim"];
    _animSwitch.on = savedA ? [savedA boolValue] : YES;
    [_animSwitch addTarget:self action:@selector(slideAnimChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_animSwitch]; y += 40;

    // 手势调试日志
    [self addLabel:@"手势调试日志" frame:CGRectMake(16, y, w - 32, 20)];
    _debugSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(w - 70, y - 6, 60, 30)];
    NSNumber *savedD = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_gesture_debug"];
    _debugSwitch.on = savedD ? [savedD boolValue] : NO;
    [_debugSwitch addTarget:self action:@selector(debugChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_debugSwitch];
    y += 40;

    // 实验室：副文件夹上下滑动一下 → 副变主、主变副
    [self addLabel:@"实验：滑动副文件夹切换主文件夹" frame:CGRectMake(16, y, w - 32, 20)];
    UISwitch *labPaneSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(w - 70, y - 6, 60, 30)];
    labPaneSwitch.on = [[NSUserDefaults standardUserDefaults] boolForKey:@"mt_lab_pane_swipe"];
    [labPaneSwitch addTarget:self action:@selector(labPaneChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:labPaneSwitch];
    y += 40;

    // 顶栏高度
    [self addLabel:@"顶栏高度" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _topBarSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:30 max:80 key:@"mt_topbar_h" def:56
                             action:@selector(topBarChanged:)];
    _topBarValueLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0fpt", _topBarSlider.value]];
    [_scroll addSubview:_topBarValueLabel]; y += 54;

    // 底栏高度
    [self addLabel:@"底栏高度" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _bottombarSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:30 max:80 key:@"mt_bottombar_h" def:44
                                action:@selector(bottombarChanged:)];
    _bottombarValueLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0fpt", _bottombarSlider.value]];
    [_scroll addSubview:_bottombarValueLabel]; y += 54;

    // 顶栏文字上下偏移（贴底，可微调）
    [self addLabel:@"顶栏文字偏移" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    // 顶栏文字自动对齐三条杠（默认开，开启时忽略手动偏移）
    UISwitch *textAutoSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(w - 70, y, 60, 30)];
    NSNumber *taSaved = [[NSUserDefaults standardUserDefaults] objectForKey:@"mt_topbar_text_auto"];
    textAutoSwitch.on = taSaved ? [taSaved boolValue] : YES;
    [textAutoSwitch addTarget:self action:@selector(topTextAutoChanged:) forControlEvents:UIControlEventValueChanged];
    [self addLabel:@"文字自动对齐（三条杠右侧）" frame:CGRectMake(16, y, w - 100, 30)];
    [_scroll addSubview:textAutoSwitch];
    y += 48;

    [self addLabel:@"文字手动偏移（关闭自动后生效）" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _topTextOffSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:-50 max:20 key:@"mt_topbar_text_off" def:0
                                 action:@selector(topTextOffChanged:)];
    _topTextOffValueLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0fpt", _topTextOffSlider.value]];
    [_scroll addSubview:_topTextOffValueLabel]; y += 54;

    // 同步主文件夹图标大小
    [self addLabel:@"同步图标大小" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    _syncIconSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:10 max:30 key:@"mt_sync_icon_size" def:16
                               action:@selector(syncIconChanged:)];
    _syncIconValueLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0fpt", _syncIconSlider.value]];
    [_scroll addSubview:_syncIconValueLabel]; y += 54;

    // 顶栏/底栏图标大小
    [self addLabel:@"顶栏/底栏图标大小" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    UISlider *toolbarIconSlider = [self addSlider:CGRectMake(16, y, w - 110, 30) min:12 max:30 key:@"mt_toolbar_icon_size" def:18
                                          action:@selector(toolbarIconChanged:)];
    _toolbarIconValueLabel = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0fpt", toolbarIconSlider.value]];
    [_scroll addSubview:_toolbarIconValueLabel]; y += 54;

    // 二次缩放：在图标尺寸之上再乘一个比例，缩放中心为图标中心
    [self addLabel:@"图标二次缩放" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    UISlider *iconScale2 = [self addSlider:CGRectMake(16, y, w - 110, 30) min:0.6 max:1.6 key:@"mt_icon_scale2" def:1.0
                                     action:@selector(iconScale2Changed:)];
    UILabel *iconScale2Val = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.2fx", iconScale2.value]];
    iconScale2Val.tag = 7791;
    [_scroll addSubview:iconScale2Val]; y += 54;
    UILabel *iconScale2Hint = [self addLabel:@"缩放绕图标中心进行，不会向左上偏移" frame:CGRectMake(16, y, w - 32, 18)];
    iconScale2Hint.font = [UIFont systemFontOfSize:12];
    iconScale2Hint.textColor = [MTTheme textDim]; y += 30;

    // 长按振动大小（0 = 关闭）
    [self addLabel:@"长按振动大小" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    UISlider *haptic = [self addSlider:CGRectMake(16, y, w - 110, 30) min:0 max:1 key:@"mt_haptic_long" def:0.6
                                action:@selector(hapticChanged:)];
    UILabel *hapticVal = [self addValueLabel:CGRectMake(w - 90, y, 74, 30) text:[NSString stringWithFormat:@"%.0f%%", haptic.value * 100]];
    hapticVal.tag = 7792;
    [_scroll addSubview:hapticVal]; y += 54;
    UILabel *hapticHint = [self addLabel:@"0% 关闭振动；用 CoreHaptics 自定义强度，不是系统三档" frame:CGRectMake(16, y, w - 32, 18)];
    hapticHint.font = [UIFont systemFontOfSize:12];
    hapticHint.textColor = [MTTheme textDim]; y += 30;

    // 语言
    [self addLabel:@"语言" frame:CGRectMake(16, y, w - 32, 20)]; y += 36;
    UISegmentedControl *langSeg = [[UISegmentedControl alloc] initWithItems:@[@"跟随系统", @"简体中文", @"English"]];
    langSeg.frame = CGRectMake(16, y, w - 32, 34);
    NSString *langSaved = [[NSUserDefaults standardUserDefaults] stringForKey:@"mt_language"];
    langSeg.selectedSegmentIndex = [langSaved isEqualToString:@"zh"] ? 1 : ([langSaved isEqualToString:@"en"] ? 2 : 0);
    [langSeg addTarget:self action:@selector(languageChanged:) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:langSeg]; y += 48;

    // 导出设置（把所有 mt_* 设置导出成 plist 到 Documents/MTFile，再跳转目录）
    UIButton *pfBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    pfBtn.frame = CGRectMake(16, y, w - 32, 34);
    pfBtn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    [pfBtn setTitle:@"导出设置" forState:UIControlStateNormal];
    [pfBtn setTitleColor:[MTTheme text] forState:UIControlStateNormal];
    pfBtn.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    [pfBtn addTarget:self action:@selector(gotoPrefsTapped) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:pfBtn]; y += 30;
    UILabel *pfPath = [self addLabel:@"/var/mobile/Documents/MTFile/settings-export.plist"
                               frame:CGRectMake(16, y, w - 32, 18)];
    pfPath.font = [UIFont systemFontOfSize:12];
    pfPath.textColor = [MTTheme textDim];
    y += 26;

    // 版本号
    NSString *ver = [[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleShortVersionString"] ?: @"?";
    UILabel *verLabel = [self addLabel:[NSString stringWithFormat:@"mt 管理器 v%@", ver]
                                  frame:CGRectMake(16, y + 8, w - 32, 20)];
    verLabel.font = [UIFont systemFontOfSize:12];
    verLabel.textColor = [MTTheme textDim];
    y += 40;

    _scroll.contentSize = CGSizeMake(w, y);
    [self applyRowSubtitles];
}

// 安卓 MT 设置页样式：每项 = 白色标题 + 灰色解释 + 右侧开关/控件。
// 这里对 viewDidLoad 建好的行做一次统一“加解释”整理：把蓝条/蓝标题换成白标题，
// 在标题下面插入灰色说明，并把后续所有行整体下移，避免逐个改 40 处 y 偏移。
- (void)applyRowSubtitles {
    NSDictionary<NSString *, NSString *> *subs = @{
        @"压缩包引擎": @"选择解压/预览用的引擎，自动 = libarchive 全格式，一般不用改",
        @"主题": @"MT 黑（默认）/ MT 黑色 / 浅色 / 跟随系统 / 自定义，切换后立刻生效",
        @"应用图标（切换后 Respring 生效）": @"原生图标或液态玻璃图标，切换后需要注销 SpringBoard 才变",
        @"面板圆角": @"关于面板、应用详情、按钮的圆角半径",
        @"中间分割栏宽度": @"双栏时中间那条分割栏的宽度",
        @"副栏阴影扩散度": @"副窗口边缘阴影的扩散范围，越大越柔和",
        @"副栏阴影深度": @"副窗口阴影的浓度与深度",
        @"侧边栏宽度": @"左侧抽屉（侧栏）的展开宽度",
        @"底栏分割线宽度（0=关闭，0.01 精度）": @"底栏上方那条细线的粗细，0 表示不显示",
        @"侧边栏行高": @"侧栏每一行的高度",
        @"侧边栏文字大小": @"侧栏文字字号，跟随全局字体另算",
        @"底部工具栏显示文字": @"底栏图标下面是否显示文字说明",
        @"只读文件显示锁图标": @"没有写权限的文件在列表里显示小锁",
        @"安卓风格弹窗（应用内方形弹窗）": @"提示、确认、输入框改用应用内方形弹窗，不走系统 alert",
        @"使用安卓 Material 3 控件": @"把开关、滑块、弹窗换成自绘的安卓 Material 3 同款",
        @"列表字体大小": @"文件列表文字字号，改完立刻生效",
        @"图标模式": @"SVG 实时解析，或使用包内 PNG 图片（更快但固定尺寸）",
        @"图标大小": @"文件列表里图标显示的边长",
        @"自适应 DPI（按屏幕宽度缩放）": @"按屏幕宽度自动换算尺寸，换设备时布局比例一致",
        @"自定义 DPI（320 为基准）": @"手动指定缩放基准，数字越大整体越大",
        @"文本查看器字号": @"内置文本编辑器/查看器的默认字号",
        @"文本查看器等宽字体": @"代码、配置类文本使用等宽字体",
        @"列表行高": @"文件列表每一行的高度",
        @"标题/副标题左右偏移": @"文件列表里主标题与副标题的缩进",
        @"分享日志": @"记录分享接收过程到 Documents/MTFile，排障用",
        @"接管 filza:// 链接": @"filza:// 链接由 MTFile 直接跳到对应目录",
        @"进入文件夹动画": @"双击进入文件夹时的过渡动画",
        @"多选触发距离": @"手指横向拖动多远进入多选",
        @"下拉刷新触发距离": @"列表下拉多少距离触发刷新",
        @"菜单样式（长按 / 右上角三点）": @"长按菜单与右上角菜单的外观样式",
        @"菜单宽度（长按 / 三点）": @"弹出菜单的最大宽度",
        @"多选滑动方向": @"多选时滑动选择的方向（上/下）",
        @"多选滑动动画": @"滑动多选时的选中动画",
        @"手势调试日志": @"把手势判定过程写入日志，排查误触用",
        @"实验：滑动副文件夹切换主文件夹": @"实验性功能，双栏时滑动副栏标题切换主栏目录",
        @"顶栏高度": @"顶部标题栏高度",
        @"底栏高度": @"底部工具栏高度",
        @"顶栏文字偏移": @"顶栏路径文字的水平位置",
        @"文字自动对齐（三条杠右侧）": @"让顶栏文字自动贴在左侧三条杠右侧",
        @"文字手动偏移（关闭自动后生效）": @"关闭自动对齐后，手动指定文字水平偏移",
        @"同步图标大小": @"顶栏/底栏图标大小跟随列表图标一起缩放",
        @"顶栏/底栏图标大小": @"顶栏与底栏按钮图标的边长",
        @"图标二次缩放": @"在上面的基础上再乘一个缩放系数",
        @"长按振动大小": @"长按菜单触发时的振动强度，0 关闭",
        @"语言": @"界面语言，默认跟随系统",
    };

    CGFloat w = self.view.bounds.size.width;
    NSMutableArray<UIView *> *views = [[_scroll subviews] mutableCopy];
    [views sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        if (a.frame.origin.y < b.frame.origin.y) return NSOrderedAscending;
        if (a.frame.origin.y > b.frame.origin.y) return NSOrderedDescending;
        return NSOrderedSame;
    }];

    CGFloat shift = 0;
    for (UIView *v in views) {
        CGRect f = v.frame;
        if (shift != 0) { f.origin.y += shift; v.frame = f; }
        if (![v isKindOfClass:[UILabel class]]) continue;
        if (f.size.height < 18 || f.size.height > 22 || f.origin.x > 20) continue;
        NSString *t = ((UILabel *)v).text;
        NSString *sub = subs[t];
        if (!sub.length) continue;

        // 去掉 addLabel 给行标题加的蓝色竖条，标题改白色 15pt
        for (UIView *bar in [_scroll.subviews copy]) {
            if (bar.frame.size.width <= 4 && fabs(bar.frame.origin.y - f.origin.y) < 2) [bar removeFromSuperview];
        }
        UILabel *title = (UILabel *)v;
        title.textColor = [MTTheme text];
        title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
        title.frame = CGRectMake(16, f.origin.y, w - 96, 20);

        NSDictionary *attrs = @{NSFontAttributeName: [UIFont systemFontOfSize:12]};
        CGFloat tw = w - 96;
        CGFloat h = ceil([sub boundingRectWithSize:CGSizeMake(tw, MAXFLOAT)
                                           options:NSStringDrawingUsesLineFragmentOrigin
                                        attributes:attrs context:nil].size.height);
        UILabel *d = [[UILabel alloc] initWithFrame:CGRectMake(16, CGRectGetMaxY(title.frame) + 2, tw, h)];
        d.text = sub;
        d.numberOfLines = 0;
        d.font = attrs[NSFontAttributeName];
        d.textColor = [MTTheme textDim];
        [_scroll addSubview:d];
        shift += h + 8;
    }
    if (shift != 0)
        _scroll.contentSize = CGSizeMake(w, _scroll.contentSize.height + shift);
}

- (UILabel *)addLabel:(NSString *)text frame:(CGRect)frame {
    // 安卓 MT 分组标题：左侧蓝色竖条 + 蓝色标题 + 底部细分隔线
    if (frame.size.height >= 20) {
        UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(4, frame.origin.y, 3, frame.size.height)];
        bar.backgroundColor = [UIColor colorWithRed:0.24 green:0.51 blue:0.96 alpha:1.0];
        bar.layer.cornerRadius = 1.5;
        [_scroll addSubview:bar];

        UILabel *l = [[UILabel alloc] initWithFrame:frame];
        l.text = text;
        l.textColor = [UIColor colorWithRed:0.31 green:0.57 blue:0.97 alpha:1.0];
        if (text.length && _sectionIndex) [_sectionIndex addObject:@{@"t": text, @"y": @(frame.origin.y)}];
        l.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        [_scroll addSubview:l];

        UIView *line = [[UIView alloc] initWithFrame:CGRectMake(16, CGRectGetMaxY(frame) + 8, frame.size.width, 0.5)];
        line.backgroundColor = [MTTheme listDividerColor];
        [_scroll addSubview:line];
        return l;
    }
    UILabel *l = [[UILabel alloc] initWithFrame:frame];
    l.text = text;
    l.textColor = [MTTheme text];
    l.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    [_scroll addSubview:l];
    return l;
}

- (UISlider *)addSlider:(CGRect)frame min:(float)min max:(float)max key:(NSString *)key def:(float)def action:(SEL)action {
    UISlider *sl = [[UISlider alloc] initWithFrame:frame];
    sl.minimumValue = min;
    sl.maximumValue = max;
    NSNumber *saved = [[NSUserDefaults standardUserDefaults] objectForKey:key];
    sl.value = saved ? [saved floatValue] : def;
    [sl addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:sl];
    return sl;
}

- (UILabel *)addValueLabel:(CGRect)frame text:(NSString *)text {
    UILabel *l = [[UILabel alloc] initWithFrame:frame];
    l.text = text;
    l.textColor = [MTTheme accent];
    l.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
    l.textAlignment = NSTextAlignmentRight;
    [_scroll addSubview:l];
    return l;
}

- (void)refreshColors {
    self.view.backgroundColor = [MTTheme bg];
    for (UIView *sub in self.view.subviews) {
        if ([sub isKindOfClass:[UINavigationBar class]]) {
            UINavigationBar *bar = (UINavigationBar *)sub;
            bar.barTintColor = [MTTheme topBarColor];
            bar.tintColor = [MTTheme topBarTextColor];
        }
    }
    for (UIView *sub in self.scroll.subviews) {
        if ([sub isKindOfClass:[UILabel class]]) {
            UILabel *l = (UILabel *)sub;
            BOOL isValue = (l == self.valueLabel || l == self.shadowValueLabel || l == self.blurValueLabel || l == self.sidebarValueLabel || l == self.lineWidthLabel || l == self.sidebarRowLabel || l == self.sidebarFontLabel ||
                            l == self.fontValueLabel || l == self.iconValueLabel ||
                            l == self.rowValueLabel);
            l.textColor = isValue ? [MTTheme accent] : (l == self.hint ? [MTTheme textDim] : [MTTheme text]);
        }
    }
}

- (void)openThemeCustomize {
    MTThemeCustomizeController *vc = [[MTThemeCustomizeController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)archiveEngineChanged:(UISegmentedControl *)seg {
    [[NSUserDefaults standardUserDefaults] setInteger:seg.selectedSegmentIndex forKey:@"mt_archive_engine"];
}

// 分段下标 ↔ 主题枚举：0 MT黑 / 1 MT黑色 / 2 浅色 / 3 跟随系统 / 4 自定义
+ (NSInteger)segIndexForThemeMode:(MTThemeMode)mode {
    switch (mode) {
        case MTThemeModeMTBlack: return 0;
        case MTThemeModeMT:      return 1;
        case MTThemeModeLight:   return 2;
        case MTThemeModeBlue:    return 3;
        default:                 return 3;
    }
}

+ (MTThemeMode)themeModeForSegIndex:(NSInteger)idx {
    switch (idx) {
        case 0:  return MTThemeModeMTBlack;
        case 1:  return MTThemeModeMT;
        case 2:  return MTThemeModeLight;
        default: return MTThemeModeBlue;
    }
}

- (void)themeChanged:(UISegmentedControl *)seg {
    if (seg.selectedSegmentIndex == 4) {
        // 自定义主题：启用 + 打开调色页
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"mt_theme_custom_enabled"];
        [self openThemeCustomize];
    } else {
        [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"mt_theme_custom_enabled"];
        MTThemeMode mode = [MTSettingsController themeModeForSegIndex:seg.selectedSegmentIndex];
        [MTTheme setMode:mode];
        [[NSUserDefaults standardUserDefaults] setInteger:(NSInteger)mode forKey:@"mt_theme_mode"];
    }
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
    [self refreshColors];
}

// 设置侧日志（与分享日志同文件，方便统一查看）
static void MTSLog(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSString *line = [NSString stringWithFormat:@"%@ | [settings] %@\n", [NSDate date], msg];
    NSString *dir = @"/var/mobile/Documents/MTFile";
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *path = [dir stringByAppendingPathComponent:@"mt_share.log"];
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:path]) {
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
        [fh seekToEndOfFile];
        [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
        [fh closeFile];
    } else {
        [line writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
}

// 应用图标切换：优先用 iOS 原生备用图标 API（setAlternateIconName，无需写 bundle），失败再回退文件复制
- (void)iconStyleChanged:(UISegmentedControl *)seg {
    BOOL liquid = (seg.selectedSegmentIndex == 1);
    [[NSUserDefaults standardUserDefaults] setBool:liquid forKey:@"mt_icon_liquid"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    MTSLog(@"图标切换: liquid=%d bundle=%@", liquid, [[NSBundle mainBundle] bundlePath]);
    // 方案一：系统备用图标 API（Info.plist 已声明 AppIconLiquid）
    if ([[UIApplication sharedApplication] supportsAlternateIcons]) {
        [[UIApplication sharedApplication] setAlternateIconName:liquid ? @"AppIconLiquid" : nil
                                              completionHandler:^(NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!error) {
                    MTSLog(@"  ✅ setAlternateIconName 成功");
                    [self showToast:liquid ? @"已切换为液态玻璃图标" : @"已恢复原生图标"];
                } else {
                    MTSLog(@"  ❌ setAlternateIconName 失败: %@，回退文件复制", error);
                    [self iconFallbackCopy:liquid];
                }
            });
        }];
        return;
    }
    [self iconFallbackCopy:liquid];
}

// 方案二（回退）：复制液态玻璃/原生图标覆盖主名 + uicache
- (void)iconFallbackCopy:(BOOL)liquid {
    NSFileManager *fm = [NSFileManager defaultManager];
    // 候选 bundle 根：bundlePath → resourcePath → rootless 硬编码路径
    NSMutableArray *cands = [NSMutableArray array];
    NSString *bp = [[NSBundle mainBundle] bundlePath];
    NSString *rp = [[NSBundle mainBundle] resourcePath];
    for (NSString *c in @[bp, rp, MTJBPath(@"Applications/MTFile.app")]) {
        if (c.length && ![cands containsObject:c]) [cands addObject:c];
    }
    NSString *bundle = nil;
    for (NSString *c in cands) {
        if ([fm fileExistsAtPath:[c stringByAppendingPathComponent:@"MTFile"]]) { bundle = c; break; }
    }
    if (!bundle) bundle = cands.firstObject;
    NSArray *files0 = [fm contentsOfDirectoryAtPath:bundle error:nil];
    MTSLog(@"  fallback bundle=%@ 目录%lu项: %@", bundle, (unsigned long)files0.count, [files0 componentsJoinedByString:@" "]);
    NSArray *pairs = @[
        @[liquid ? @"AppIconLiquid-60.png" : @"AppIconNative-60.png", @"AppIcon60x60.png"],
        @[liquid ? @"AppIconLiquid-60@2x.png" : @"AppIconNative-60@2x.png", @"AppIcon60x60@2x.png"],
        @[liquid ? @"AppIconLiquid-60@3x.png" : @"AppIconNative-60@3x.png", @"AppIcon60x60@3x.png"],
        @[liquid ? @"AppIconLiquid-1024.png" : @"AppIconNative-1024.png", @"AppIcon-1024.png"],
    ];
    BOOL ok = YES;
    for (NSArray *p in pairs) {
        NSString *src = [bundle stringByAppendingPathComponent:p[0]];
        NSString *dst = [bundle stringByAppendingPathComponent:p[1]];
        if (![fm fileExistsAtPath:src]) {
            // 兜底：在 bundle 目录里枚举同名前缀文件
            NSString *prefix = [p[0] stringByReplacingOccurrencesOfString:@".png" withString:@""];
            NSArray *files = [fm contentsOfDirectoryAtPath:bundle error:nil];
            for (NSString *f in files) {
                if ([f hasPrefix:prefix] && [f hasSuffix:@".png"]) {
                    src = [bundle stringByAppendingPathComponent:f];
                    MTSLog(@"  前缀兜底: %@ → %@", f, p[1]);
                    break;
                }
            }
            if (![fm fileExistsAtPath:src]) {
                MTSLog(@"  ❌ 源缺失: %@（目录共 %lu 项）", p[0], (unsigned long)files.count);
                ok = NO; continue;
            }
        }
        NSError *e = nil;
        [fm removeItemAtPath:dst error:nil];
        if (![fm copyItemAtPath:src toPath:dst error:&e]) { MTSLog(@"  ❌ 复制失败: %@ → %@: %@", src, dst, e); ok = NO; }
    }
    if (ok) {
        // 尝试刷新图标注册（uicache 需要权限；失败则提示手动 Respring）
        FILE *fp = popen([[NSString stringWithFormat:@"%@ -a 2>/dev/null || /usr/bin/uicache -a 2>/dev/null", MTJBPath(@"usr/bin/uicache")] UTF8String], "r");
        if (fp) { pclose(fp); }
        [self showToast:liquid ? @"已切换为液态玻璃图标，稍后 Respring 生效" : @"已恢复原生图标，稍后 Respring 生效"];
    } else {
        [self showToast:@"图标文件缺失，切换失败（重装 MT 后重试）"];
    }
}

- (void)cornerChanged:(UISlider *)sl {
    UILabel *l = (UILabel *)[_scroll viewWithTag:7788];
    l.text = [NSString stringWithFormat:@"%.0fpt", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_corner_radius"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}
- (void)dividerChanged:(UISlider *)slider {
    self.valueLabel.text = [NSString stringWithFormat:@"%.0fpt", slider.value];
    [[NSUserDefaults standardUserDefaults] setFloat:slider.value forKey:@"mt_divider_width"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)blurChanged:(UISlider *)sl {
    self.blurValueLabel.text = [NSString stringWithFormat:@"%.0f", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_shadow_blur"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)sidebarChanged:(UISlider *)sl {
    self.sidebarValueLabel.text = [NSString stringWithFormat:@"%.0f", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_sidebar_w"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)lineWidthChanged:(UISlider *)sl {
    // 精确到 0.01pt：取值对齐两位小数并回写滑块，显示 %.2f
    float snapped = floorf(sl.value * 100.0f + 0.5f) / 100.0f;
    if (fabsf(snapped - sl.value) > 0.0001f) { sl.value = snapped; }
    self.lineWidthLabel.text = [NSString stringWithFormat:@"%.2fpt", snapped];
    [[NSUserDefaults standardUserDefaults] setFloat:snapped forKey:@"mt_bottombar_line_w"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)sidebarRowChanged:(UISlider *)sl {
    self.sidebarRowLabel.text = [NSString stringWithFormat:@"%.0fpt", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_sidebar_row_h"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)sidebarFontChanged:(UISlider *)sl {
    self.sidebarFontLabel.text = [NSString stringWithFormat:@"%.0fpt", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_sidebar_font"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)gotoPrefsTapped {
    // 导出设置：把全部 mt_* 前缀设置写成 plist，再跳转到导出目录
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSDictionary *all = [ud dictionaryRepresentation];
    NSMutableDictionary *exp = [NSMutableDictionary dictionary];
    for (NSString *k in all) {
        if ([k hasPrefix:@"mt_"]) exp[k] = all[k];
    }
    NSString *dir = @"/var/mobile/Documents/MTFile";
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *path = [dir stringByAppendingPathComponent:@"settings-export.plist"];
    BOOL ok = [exp writeToFile:path atomically:YES];
    [self showToast:ok ? [NSString stringWithFormat:@"已导出 %lu 项设置", (unsigned long)exp.count]
                        : @"导出失败（无写权限）"];
    if (self.onGotoPath) self.onGotoPath(dir);
    else if (self.onClose) self.onClose();
}

// 设置页内一行小字提示（短暂显示，不打扰）
- (void)showToast:(NSString *)msg {
    UILabel *toast = [[UILabel alloc] initWithFrame:CGRectMake(16, self.view.bounds.size.height - 90, self.view.bounds.size.width - 32, 30)];
    toast.text = msg;
    toast.font = [UIFont systemFontOfSize:12];
    toast.textColor = [UIColor whiteColor];
    toast.backgroundColor = [UIColor colorWithWhite:0 alpha:0.75];
    toast.layer.cornerRadius = 15;
    toast.clipsToBounds = YES;
    toast.textAlignment = NSTextAlignmentCenter;
    toast.alpha = 0;
    [self.view addSubview:toast];
    [UIView animateWithDuration:0.25 animations:^{ toast.alpha = 1; }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.4 animations:^{ toast.alpha = 0; } completion:^(BOOL f){ [toast removeFromSuperview]; }];
    });
}

- (void)shadowChanged:(UISlider *)sl {
    self.shadowValueLabel.text = [NSString stringWithFormat:@"%.0f%%", sl.value * 100];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_shadow_depth"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)dpiAdaptiveChanged:(UISwitch *)sw {
    [[NSUserDefaults standardUserDefaults] setBool:sw.on forKey:@"mt_dpi_adaptive"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    self.dpiSlider.enabled = !sw.on;
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)dpiChanged:(UISlider *)sl {
    self.dpiValueLabel.text = [NSString stringWithFormat:@"%.0f", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_dpi_custom"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)fontChanged:(UISlider *)sl {
    self.fontValueLabel.text = [NSString stringWithFormat:@"%.0fpt", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_font_size"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)rowChanged:(UISlider *)sl {
    self.rowValueLabel.text = [NSString stringWithFormat:@"%.0fpt", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_row_height"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)titleOffsetChanged:(UISlider *)sl {
    self.titleOffsetValueLabel.text = [NSString stringWithFormat:@"%+.0fpt", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_title_offset"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)filzaChanged:(UISwitch *)sw {
    [[NSUserDefaults standardUserDefaults] setBool:sw.on forKey:@"mt_handle_filza"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)fixShareEntryTapped {
    [self showToast:@"正在重启 pkd 并重新注册…"];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableString *report = [NSMutableString string];
        NSString *killall = MTSystemToolPath(@"killall");
        if (!killall) {
            for (NSString *c in @[@"/var/jb/usr/bin/killall", @"/usr/bin/killall", @"/var/jb/usr/bin/kill"])
                if ([[NSFileManager defaultManager] isExecutableFileAtPath:c]) { killall = c; break; }
        }
        NSDictionary *rk = MTShellRunAsRoot(@"killall -9 pkd 2>/dev/null || (pgrep pkd | xargs -r kill -9)", @"/", 15);
        [report appendFormat:@"kill pkd: status=%@ %@\n", rk[@"status"], rk[@"output"] ?: @""];
        NSString *uicache = MTSystemToolPath(@"uicache");
        if (uicache) {
            NSDictionary *r = MTShellRunArgvAsRoot(@[uicache, @"-a"], @"/", 40);
            [report appendFormat:@"uicache -a: status=%@\n", r[@"status"]];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            NSLog(@"[MTShareFix] %@", report);
            [self showToast:@"已重启 pkd 并重新注册，等 5 秒再看分享面板"];
        });
    });
}

- (void)shareLogChanged:(UISwitch *)sw {
    [[NSUserDefaults standardUserDefaults] setBool:sw.on forKey:@"mt_share_log"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    // 用文件标记做开关（分享扩展进程读不到主 app 的 NSUserDefaults）
    NSString *dir = @"/var/mobile/Documents/MTFile";
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *marker = [dir stringByAppendingPathComponent:@".sharelog"];
    if (sw.on) {
        [@"" writeToFile:marker atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    } else {
        [[NSFileManager defaultManager] removeItemAtPath:marker error:NULL];
    }
}

- (void)dirChanged:(UISegmentedControl *)seg {
    [[NSUserDefaults standardUserDefaults] setInteger:seg.selectedSegmentIndex forKey:@"mt_multisel_dir"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"MTThemeSettingsChangedNotification" object:nil];
}

- (void)slideAnimChanged:(UISwitch *)sw {
    [[NSUserDefaults standardUserDefaults] setBool:sw.on forKey:@"mt_multisel_anim"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"MTThemeSettingsChangedNotification" object:nil];
}

- (void)debugChanged:(UISwitch *)sw {
    [[NSUserDefaults standardUserDefaults] setBool:sw.on forKey:@"mt_gesture_debug"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)labPaneChanged:(UISwitch *)sw {
    [[NSUserDefaults standardUserDefaults] setBool:sw.on forKey:@"mt_lab_pane_swipe"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)menuWidthModeChanged:(UISegmentedControl *)seg {
    [[NSUserDefaults standardUserDefaults] setInteger:seg.selectedSegmentIndex forKey:@"mt_menu_width_mode"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)menuWidthChanged:(UISlider *)sl {
    _menuWidthValueLabel.text = [NSString stringWithFormat:@"%.0fpt", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_menu_width"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)multiModeChanged:(UISegmentedControl *)seg {
    [[NSUserDefaults standardUserDefaults] setInteger:seg.selectedSegmentIndex forKey:@"mt_longpress_style"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)refreshThresholdChanged:(UISlider *)sl {
    self.refreshValueLabel.text = [NSString stringWithFormat:@"%.0fpt", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_refresh_threshold"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)distChanged:(UISlider *)sl {
    self.distValueLabel.text = [NSString stringWithFormat:@"%.0fpt", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_multisel_dist"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)animChanged:(UISlider *)sl {
    self.animValueLabel.text = [NSString stringWithFormat:@"%.2fs", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_enter_anim"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)topBarChanged:(UISlider *)sl {
    self.topBarValueLabel.text = [NSString stringWithFormat:@"%.0fpt", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_topbar_h"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)bottombarChanged:(UISlider *)sl {
    self.bottombarValueLabel.text = [NSString stringWithFormat:@"%.0fpt", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_bottombar_h"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)iconScale2Changed:(UISlider *)sl {
    UILabel *l = (UILabel *)[_scroll viewWithTag:7791];
    l.text = [NSString stringWithFormat:@"%.2fx", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_icon_scale2"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)hapticChanged:(UISlider *)sl {
    UILabel *l = (UILabel *)[_scroll viewWithTag:7792];
    l.text = [NSString stringWithFormat:@"%.0f%%", sl.value * 100];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_haptic_long"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    if (sl.value > 0.01) MTHapticLongPress();   // 拖动时直接试一下手感
}

- (void)languageChanged:(UISegmentedControl *)seg {
    NSString *v = seg.selectedSegmentIndex == 1 ? @"zh" : (seg.selectedSegmentIndex == 2 ? @"en" : @"system");
    [[NSUserDefaults standardUserDefaults] setObject:v forKey:@"mt_language"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self showToast:@"语言已保存，重启应用后生效"];
}

- (void)searchChanged:(UITextField *)tf { [self rebuildSearchResults:tf.text]; }

- (void)rebuildSearchResults:(NSString *)q {
    [_searchResults removeFromSuperview];
    _searchResults = nil;
    if (q.length == 0) return;
    NSArray *hits = [_sectionIndex filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *d, NSDictionary *b) {
        return [d[@"t"] localizedCaseInsensitiveContainsString:q];
    }]];
    if (!hits.count) return;
    CGFloat W = self.view.bounds.size.width;
    CGFloat y0 = 64 + 48;
    CGFloat maxH = MIN(44 * hits.count, self.view.bounds.size.height - y0 - 40);
    _searchResults = [[UIView alloc] initWithFrame:CGRectMake(12, y0 - 4, W - 24, maxH)];
    _searchResults.backgroundColor = [MTTheme panel];
    _searchResults.layer.cornerRadius = 8;
    _searchResults.clipsToBounds = YES;
    [_searchResults.layer setBorderWidth:0.5];
    [_searchResults.layer setBorderColor:[MTTheme listDividerColor].CGColor];
    NSInteger n = MIN(hits.count, (NSInteger)(maxH / 44));
    for (NSInteger i = 0; i < n; i++) {
        NSDictionary *d = hits[i];
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(0, i * 44, _searchResults.bounds.size.width, 44);
        [b setTitle:d[@"t"] forState:UIControlStateNormal];
        [b setTitleColor:[MTTheme text] forState:UIControlStateNormal];
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        b.titleEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 0);
        b.tag = i;
        [b addTarget:self action:@selector(searchHitTapped:) forControlEvents:UIControlEventTouchUpInside];
        [MTMaterialRipple enableOnButton:b style:0];
        [_searchResults addSubview:b];
        if (i) {
            UIView *line = [[UIView alloc] initWithFrame:CGRectMake(14, i * 44, _searchResults.bounds.size.width - 14, 0.5)];
            line.backgroundColor = [MTTheme listDividerColor];
            [_searchResults addSubview:line];
        }
    }
    objc_setAssociatedObject(_searchResults, "hits", hits, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self.view addSubview:_searchResults];
}

- (void)searchHitTapped:(UIButton *)b {
    UIView *panel = b.superview;
    NSArray *hits = objc_getAssociatedObject(panel, "hits");
    if (b.tag >= (NSInteger)hits.count) return;
    CGFloat targetY = [hits[b.tag][@"y"] floatValue];
    [_scroll setContentOffset:CGPointMake(0, MAX(0, targetY - 60)) animated:YES];
    // 目标标题闪一下，避免用户不知道跳到哪
    for (UIView *v in _scroll.subviews) {
        if ([v isKindOfClass:[UILabel class]] && [((UILabel *)v).text isEqualToString:hits[b.tag][@"t"]]) {
            UILabel *l = (UILabel *)v;
            UIColor *orig = l.textColor;
            l.textColor = [UIColor systemYellowColor];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                l.textColor = orig;
            });
            break;
        }
    }
    [self.view endEditing:YES];
    [_searchResults removeFromSuperview];
    _searchResults = nil;
}

- (void)toolbarIconChanged:(UISlider *)sl {
    self.toolbarIconValueLabel.text = [NSString stringWithFormat:@"%.0fpt", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_toolbar_icon_size"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)topTextAutoChanged:(UISwitch *)sw {
    [[NSUserDefaults standardUserDefaults] setBool:sw.on forKey:@"mt_topbar_text_auto"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)topTextOffChanged:(UISlider *)sl {
    self.topTextOffValueLabel.text = [NSString stringWithFormat:@"%.0fpt", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_topbar_text_off"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)syncIconChanged:(UISlider *)sl {
    self.syncIconValueLabel.text = [NSString stringWithFormat:@"%.0fpt", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_sync_icon_size"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}



- (void)iconModeChanged:(UISegmentedControl *)seg {
    BOOL png = seg.selectedSegmentIndex == 1;
    [MTFileVectorIcon setUsesPNGIcons:png];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"MTIconModeChanged" object:nil];
    [self showToast:png ? @"已切换为 PNG 图标，重启应用生效" : @"已切换为 SVG 解析，重启应用生效"];
}

- (void)iconChanged:(UISlider *)sl {
    self.iconValueLabel.text = [NSString stringWithFormat:@"%.0fpt", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_icon_size"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)textSizeChanged:(UISlider *)sl {
    self.textSizeValueLabel.text = [NSString stringWithFormat:@"%.0fpt", sl.value];
    [[NSUserDefaults standardUserDefaults] setFloat:sl.value forKey:@"mt_text_size"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)monoChanged:(UISwitch *)sw {
    [[NSUserDefaults standardUserDefaults] setBool:sw.on forKey:@"mt_text_mono"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}



- (void)lockIconChanged:(UISwitch *)sw {
    [[NSUserDefaults standardUserDefaults] setBool:sw.on forKey:@"mt_lock_icon"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)m3ControlsChanged:(UISwitch *)sw {
    [[NSUserDefaults standardUserDefaults] setBool:sw.on forKey:@"mt_m3_controls"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    @try { MTM3Install(); } @catch (NSException *e) {}
    MTM3RefreshAll();
}

- (void)androidAlertChanged:(UISwitch *)sw {
    [[NSUserDefaults standardUserDefaults] setBool:sw.on forKey:@"mt_android_alert"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)textChanged:(UISwitch *)sw {
    [[NSUserDefaults standardUserDefaults] setBool:sw.on forKey:@"mt_toolbar_text"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
}

- (void)edgeBack:(UIScreenEdgePanGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateRecognized) [self done];
}

- (void)done {
    // 关闭前取消所有滑杆拖动状态（根治 iOS15 拖动气泡/高亮残留）
    for (UIView *sub in self.scroll.subviews) {
        if ([sub isKindOfClass:[UISlider class]]) {
            [(UISlider *)sub cancelTrackingWithEvent:nil];
        }
    }
    if (self.onClose) self.onClose();
    else [self dismissViewControllerAnimated:YES completion:nil];
}

@end
