#import "MTExtensionsHubController.h"
#import "MTFilzaScripts.h"
#import "MTTheme.h"
#import "MTExtensionManagerController.h"
#import "MTExtensionMarketController.h"
#import "MTExtV2.h"
#import "MTAlertCenter.h"

@interface MTExtensionsHubController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) NSArray<MTFilzaScript *> *scripts;
@property (nonatomic, strong) NSArray *extGroups;
@end

@implementation MTExtensionsHubController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"扩展";
    self.view.backgroundColor = [MTTheme bg];
    self.scripts = [MTFilzaScript allScripts];
    self.extGroups = [MTExtV2Store sidebarGroups];

    self.table = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    self.table.dataSource = self;
    self.table.delegate = self;
    self.table.backgroundColor = [MTTheme bg];
    self.table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.table];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return 2; }

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    if (s == 0) return 2 + (self.extGroups.count ? 1 : 0);
    return self.scripts.count ?: 1;
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    return s == 0 ? @"Dylib 扩展" : @"Filza 脚本";
}

- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s {
    if (s == 1) return [NSString stringWithFormat:@"把 .script 放进 %@ 即可在这里和长按菜单的「工具」里运行。", [MTFilzaScript scriptsDirectory]];
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"c"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"c"];
    cell.backgroundColor = [MTTheme cell];
    cell.textLabel.textColor = [MTTheme text];
    cell.detailTextLabel.textColor = [MTTheme textDim];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    if (ip.section == 0) {
        if (ip.row == 0) {
            cell.textLabel.text = @"扩展市场";
            cell.detailTextLabel.text = @"在线浏览并安装扩展 / Lua 扩展，装完即出现在侧栏";
            cell.imageView.image = [UIImage systemImageNamed:@"bag"];
        } else if (ip.row == 1) {
            cell.textLabel.text = @"扩展管理";
            cell.detailTextLabel.text = @"安装 / 卸载 / 查看已加载的扩展";
            cell.imageView.image = [UIImage systemImageNamed:@"puzzlepiece.extension"];
        } else {
            cell.textLabel.text = @"扩展面板";
            cell.detailTextLabel.text = @"扩展注入到侧栏的 UI 入口";
            cell.imageView.image = [UIImage systemImageNamed:@"square.grid.2x2"];
        }
    } else {
        if (!self.scripts.count) {
            cell.textLabel.text = @"未安装脚本";
            cell.detailTextLabel.text = [MTFilzaScript scriptsDirectory];
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.imageView.image = [UIImage systemImageNamed:@"doc.text"];
        } else {
            MTFilzaScript *s = self.scripts[ip.row];
            cell.textLabel.text = s.name;
            NSMutableArray *bits = [NSMutableArray array];
            if (s.warning.length) [bits addObject:@"执行前确认"];
            if (s.inputs.count) [bits addObject:[NSString stringWithFormat:@"%lu 个输入项", (unsigned long)s.inputs.count]];
            cell.detailTextLabel.text = bits.count ? [bits componentsJoinedByString:@" · "] : @"无交互参数";
            cell.imageView.image = [UIImage systemImageNamed:@"terminal"];
        }
    }
    cell.imageView.tintColor = [MTTheme accent];
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == 0) {
        if (ip.row == 0) {
            [self.navigationController pushViewController:[MTExtensionMarketController new] animated:YES];
            return;
        }
        if (ip.row == 1) {
            MTExtensionManagerController *m = [[MTExtensionManagerController alloc] init];
            m.title = @"扩展管理";
            [self.navigationController pushViewController:m animated:YES];
        } else {
            UIViewController *panel = nil;
            Class cls = NSClassFromString(@"MTExtensionPanelVC");
            if (cls) panel = [(UIViewController *)[cls alloc] init];
            if (panel) {
                panel.title = @"扩展面板";
                [self.navigationController pushViewController:panel animated:YES];
            } else {
                [MTAlertCenter showWithTitle:@"扩展面板" message:@"当前没有扩展注入侧栏 UI。"];
            }
        }
        return;
    }
    if (!self.scripts.count) return;
    MTFilzaScript *s = self.scripts[ip.row];
    NSMutableString *body = [NSMutableString stringWithFormat:@"路径：%@\n", s.path];
    if (s.warning.length) [body appendFormat:@"确认文案：%@\n", s.warning];
    if (s.inputs.count) [body appendFormat:@"输入项：%@\n", [s.inputs componentsJoinedByString:@" / "]];
    [body appendString:@"\n在文件上长按 → 工具 → Filza 脚本 即可运行。"];
    [MTAlertCenter showWithTitle:s.name message:body];
}

@end
