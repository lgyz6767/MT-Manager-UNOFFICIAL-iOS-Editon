#import "MTThemeCustomizeController.h"
#import "MTTheme.h"

extern NSString *const MTThemeSettingsChangedNotification;

@interface MTThemeCustomizeController () <UITableViewDataSource, UITableViewDelegate, UIColorPickerViewControllerDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray<NSDictionary *> *items;   // {key, label}
@property (nonatomic, assign) NSInteger editingRow;
@end

@implementation MTThemeCustomizeController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"自定义主题";
    self.view.backgroundColor = [MTTheme bg];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                           target:self action:@selector(closeTapped)];
    self.items = @[
        @{@"key": @"bg",           @"label": @"背景"},
        @{@"key": @"panel",        @"label": @"面板"},
        @{@"key": @"cell",         @"label": @"单元格"},
        @{@"key": @"cellSelected", @"label": @"选中高亮"},
        @{@"key": @"separator",    @"label": @"分割线"},
        @{@"key": @"text",         @"label": @"主文字"},
        @{@"key": @"textDim",      @"label": @"次要文字"},
        @{@"key": @"accent",       @"label": @"强调色"},
        @{@"key": @"accentDim",    @"label": @"强调淡色"},
        @{@"key": @"danger",       @"label": @"危险色"},
        @{@"key": @"folderIcon",   @"label": @"文件夹图标底"},
        @{@"key": @"fileIcon",     @"label": @"文件图标底"},
        @{@"key": @"glyph",        @"label": @"图标内填充"},
        @{@"key": @"topBar",       @"label": @"顶栏背景"},
        @{@"key": @"topBarText",   @"label": @"顶栏文字"},
        @{@"key": @"bottomBar",    @"label": @"底栏背景"},
        @{@"key": @"bottomBarText",@"label": @"底栏文字"},
    ];
    _tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleGrouped];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.backgroundColor = [MTTheme bg];
    _tableView.separatorColor = [MTTheme separator];
    [self.view addSubview:_tableView];
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

// 当前生效色（自定义 > 主题默认）
- (UIColor *)currentColorForKey:(NSString *)key {
    return [self.class resolvedColorForKey:key];
}

+ (UIColor *)resolvedColorForKey:(NSString *)key {
    NSDictionary *custom = [self customDict];
    NSArray *v = custom[key];
    if (v.count == 4) {
        return [UIColor colorWithRed:[v[0] floatValue] green:[v[1] floatValue] blue:[v[2] floatValue] alpha:[v[3] floatValue]];
    }
    NSDictionary *defs = @{
        @"bg": [MTTheme bg], @"panel": [MTTheme panel], @"cell": [MTTheme cell],
        @"cellSelected": [MTTheme cellSelected], @"separator": [MTTheme separator],
        @"text": [MTTheme text], @"textDim": [MTTheme textDim], @"accent": [MTTheme accent],
        @"accentDim": [MTTheme accentDim], @"danger": [MTTheme danger],
        @"folderIcon": [MTTheme folderIconColor], @"fileIcon": [MTTheme fileIconColor],
        @"glyph": [MTTheme iconGlyphColor], @"topBar": [MTTheme topBarColor],
        @"topBarText": [MTTheme topBarTextColor], @"syncDim": [MTTheme syncDimColor],
        @"sidebarTop": [MTTheme sidebarTopColor],
    };
    return defs[key];
}

+ (NSMutableDictionary *)customDict {
    NSDictionary *d = [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"mt_theme_custom"];
    return [d mutableCopy] ?: [NSMutableDictionary dictionary];
}

+ (BOOL)customEnabled {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"mt_theme_custom_enabled"];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 3;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 1;
    if (section == 1) return self.items.count;
    return 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"启用";
    if (section == 1) return @"颜色";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"tc"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"tc"];
    cell.backgroundColor = [MTTheme cell];
    cell.textLabel.textColor = [MTTheme text];
    cell.detailTextLabel.textColor = [MTTheme textDim];
    if (indexPath.section == 0) {
        cell.textLabel.text = @"使用自定义颜色";
        cell.detailTextLabel.text = @"关闭后恢复所选主题原色";
        UISwitch *sw = [[UISwitch alloc] init];
        sw.on = [self.class customEnabled];
        [sw addTarget:self action:@selector(enabledToggled:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        return cell;
    }
    if (indexPath.section == 1) {
        NSDictionary *it = self.items[indexPath.row];
        cell.textLabel.text = it[@"label"];
        UIColor *c = [self currentColorForKey:it[@"key"]];
        cell.detailTextLabel.text = @"点击选择颜色";
        // 色块
        UIView *swatch = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 26, 26)];
        swatch.backgroundColor = c;
        swatch.layer.cornerRadius = 5;
        swatch.layer.borderColor = [UIColor colorWithWhite:0.5 alpha:0.5].CGColor;
        swatch.layer.borderWidth = 0.5;
        cell.accessoryView = swatch;
        return cell;
    }
    cell.textLabel.text = @"恢复默认颜色";
    cell.textLabel.textColor = [MTTheme danger];
    cell.detailTextLabel.text = nil;
    cell.accessoryView = nil;
    return cell;
}

- (void)enabledToggled:(UISwitch *)sw {
    [[NSUserDefaults standardUserDefaults] setBool:sw.on forKey:@"mt_theme_custom_enabled"];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
    [self.tableView reloadData];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0 || indexPath.section == 2) {
        if (indexPath.section == 2) {
            [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"mt_theme_custom"];
            [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
            [self.tableView reloadData];
        }
        return;
    }
    NSDictionary *it = self.items[indexPath.row];
    self.editingRow = indexPath.row;
    UIColorPickerViewController *p = [[UIColorPickerViewController alloc] init];
    p.selectedColor = [self currentColorForKey:it[@"key"]];
    p.supportsAlpha = YES;
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}

- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)viewController {
    NSDictionary *it = self.items[self.editingRow];
    NSMutableDictionary *custom = [self.class customDict];
    CGFloat r, g, b, a;
    [viewController.selectedColor getRed:&r green:&g blue:&b alpha:&a];
    custom[it[@"key"]] = @[@(r), @(g), @(b), @(a)];
    [[NSUserDefaults standardUserDefaults] setObject:custom forKey:@"mt_theme_custom"];
    [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"mt_theme_custom_enabled"];
    [[NSNotificationCenter defaultCenter] postNotificationName:MTThemeSettingsChangedNotification object:nil];
    [self.tableView reloadData];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)viewController {
}

@end
