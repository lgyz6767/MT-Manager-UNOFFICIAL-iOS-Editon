#import "MTFileTypes.h"
#import "MTInfoController.h"
#import "MTTheme.h"
#import "MTAlertCenter.h"
#import <sys/stat.h>
#import <unistd.h>

// 参考 Filos InfoViewer：完整文件信息 + POSIX 权限详情，点击行复制值
@interface MTInfoController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSString *path;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSDictionary *attrs;
@property (nonatomic, strong) NSMutableArray<NSArray<NSArray *> *> *sections;
@property (nonatomic, assign) NSUInteger sizeRowIndex; // 每段: (label, value)
@end

@implementation MTInfoController

- (instancetype)initWithPath:(NSString *)path {
    self = [super init];
    if (self) {
        _path = [path copy];
        _sizeRowIndex = NSNotFound;
        self.title = @"信息";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [MTTheme bg];
    _tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleGrouped];
    _tableView.backgroundColor = [MTTheme bg];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    [self.view addSubview:_tableView];

    UIBarButtonItem *close = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(closeTapped)];
    self.navigationItem.rightBarButtonItems = @[close];
    [self collectInfo];
}

// Filos InfoHelpers 移植：Bundle/Container 目录显示 App 名 / Bundle ID
static NSString *MTAppLabelForPath(NSString *path) {
    NSString *parent = [path stringByDeletingLastPathComponent];
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([parent isEqualToString:@"/private/var/containers/Bundle/Application"] ||
        [parent isEqualToString:@"/var/containers/Bundle/Application"]) {
        // 枚举 .app 读 Info.plist
        NSArray *contents = [fm contentsOfDirectoryAtPath:path error:NULL];
        for (NSString *item in contents) {
            if ([item hasSuffix:@".app"]) {
                NSString *infoPath = [path stringByAppendingPathComponent:item];
                infoPath = [infoPath stringByAppendingPathComponent:@"Info.plist"];
                NSDictionary *plist = [NSDictionary dictionaryWithContentsOfFile:infoPath];
                return plist[@"CFBundleDisplayName"] ?: plist[@"CFBundleName"] ?: plist[@"CFBundleExecutable"] ?: path.lastPathComponent;
            }
        }
        return path.lastPathComponent;
    }
    if ([parent isEqualToString:@"/private/var/mobile/Containers/Data/Application"] ||
        [parent isEqualToString:@"/var/mobile/Containers/Data/Application"]) {
        NSString *meta = [path stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"];
        NSDictionary *plist = [NSDictionary dictionaryWithContentsOfFile:meta];
        return plist[@"MCMMetadataIdentifier"] ?: path.lastPathComponent;
    }
    return nil;
}

- (void)collectInfo {
    _attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:self.path error:NULL];
    NSMutableArray *sec = [NSMutableArray array];
    NSMutableArray *fileRows = [NSMutableArray array];
    [fileRows addObject:@[@"名称", self.path.lastPathComponent]];
    [fileRows addObject:@[@"路径", self.path]];
    NSString *appLabel = MTAppLabelForPath(self.path);
    if (appLabel) [fileRows addObject:@[@"App 标识", appLabel]];
    if (_attrs[NSFileType] == NSFileTypeSymbolicLink) {
        [fileRows addObject:@[@"链接目标", [[NSFileManager defaultManager] destinationOfSymbolicLinkAtPath:self.path error:NULL] ?: @""]];
    }
    if (_attrs[NSFileType] != NSFileTypeDirectory) {
        [fileRows addObject:@[@"大小", [self sizeString:[_attrs[NSFileSize] longLongValue]]]];
    } else {
        // 文件夹：先占位，后台递归统计（含子目录、含隐藏文件，与 MT / Filza 一致）
        [fileRows addObject:@[@"大小", @"计算中…"]];
        [fileRows addObject:@[@"包含", @"计算中…"]];
        self.sizeRowIndex = (NSUInteger)fileRows.count - 2;
    }
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    if (_attrs[NSFileCreationDate]) [fileRows addObject:@[@"创建时间", [df stringFromDate:_attrs[NSFileCreationDate]]]];
    if (_attrs[NSFileModificationDate]) [fileRows addObject:@[@"修改时间", [df stringFromDate:_attrs[NSFileModificationDate]]]];
    NSString *uttype = [self uttypeString];
    if (uttype) [fileRows addObject:@[@"UTType", uttype]];
    [sec addObject:fileRows];

    // 权限段
    NSMutableArray *permRows = [NSMutableArray array];
    short mode = [_attrs[NSFilePosixPermissions] shortValue];
    NSString *rwx = [NSString stringWithFormat:@"%c%c%c %c%c%c %c%c%c",
                     (mode & S_IRUSR) ? 'r' : '-', (mode & S_IWUSR) ? 'w' : '-', (mode & S_IXUSR) ? 'x' : '-',
                     (mode & S_IRGRP) ? 'r' : '-', (mode & S_IWGRP) ? 'w' : '-', (mode & S_IXGRP) ? 'x' : '-',
                     (mode & S_IROTH) ? 'r' : '-', (mode & S_IWOTH) ? 'w' : '-', (mode & S_IXOTH) ? 'x' : '-'];
    [permRows addObject:@[@"POSIX 权限", [NSString stringWithFormat:@"%04o（%@）", mode, rwx]]];
    if (_attrs[NSFileOwnerAccountName]) [permRows addObject:@[@"属主", _attrs[NSFileOwnerAccountName]]];
    if (_attrs[NSFileGroupOwnerAccountName]) [permRows addObject:@[@"用户组", _attrs[NSFileGroupOwnerAccountName]]];
    [permRows addObject:@[@"可读", access(self.path.UTF8String, R_OK) == 0 ? @"是" : @"否"]];
    [permRows addObject:@[@"可写", access(self.path.UTF8String, W_OK) == 0 ? @"是" : @"否"]];
    [permRows addObject:@[@"可执行", access(self.path.UTF8String, X_OK) == 0 ? @"是" : @"否"]];
    [sec addObject:permRows];
    _sections = sec;
    if (self.sizeRowIndex != NSNotFound) [self startFolderSizeTask];
}

- (void)startFolderSizeTask {
    __weak typeof(self) ws = self;
    NSString *path = self.path;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        long long total = 0;
        NSUInteger files = 0, dirs = 0;
        [ws walkFolder:path size:&total files:&files dirs:&dirs depth:0];
        dispatch_async(dispatch_get_main_queue(), ^{
            NSMutableArray *rows = [ws.sections.firstObject mutableCopy];
            if (ws.sizeRowIndex + 1 < rows.count) {
                rows[ws.sizeRowIndex] = @[@"大小", [ws sizeString:total]];
                rows[ws.sizeRowIndex + 1] = @[@"包含", [NSString stringWithFormat:@"%lu 个文件，%lu 个文件夹", (unsigned long)files, (unsigned long)dirs]];
            }
            NSMutableArray *sec = [ws.sections mutableCopy];
            sec[0] = rows;
            ws.sections = sec;
            [ws.tableView reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone];
        });
    });
}

// 递归统计（深度上限 12 层，避免符号链接死循环）
- (void)walkFolder:(NSString *)dir size:(long long *)total files:(NSUInteger *)files dirs:(NSUInteger *)dirs depth:(NSInteger)depth {
    if (depth > 12) return;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSDictionary *a = [fm attributesOfItemAtPath:dir error:NULL];
    if ([a[NSFileType] isEqualToString:NSFileTypeSymbolicLink]) return;
    NSArray *names = [fm contentsOfDirectoryAtPath:dir error:NULL] ?: @[];
    for (NSString *n in names) {
        NSString *p = [dir stringByAppendingPathComponent:n];
        NSDictionary *at = [fm attributesOfItemAtPath:p error:NULL];
        NSString *t = at[NSFileType];
        if ([t isEqualToString:NSFileTypeDirectory]) {
            (*dirs)++;
            [self walkFolder:p size:total files:files dirs:dirs depth:depth + 1];
        } else if ([t isEqualToString:NSFileTypeRegular]) {
            (*files)++;
            *total += [at[NSFileSize] longLongValue];
        }
    }
}

- (NSString *)sizeString:(long long)size {
    static NSByteCountFormatter *bf;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ bf = [[NSByteCountFormatter alloc] init]; bf.countStyle = NSByteCountFormatterCountStyleFile; });
    return [bf stringFromByteCount:size];
}

- (NSString *)uttypeString {
    // MobileCoreServices UTI（无需额外 framework 语义：按扩展名常见映射）
    NSString *ext = self.path.pathExtension.lowercaseString;
    if (ext.length == 0) return @"public.folder (目录)";
    static NSDictionary *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = @{@"plist": @"com.apple.property-list", @"png": @"public.png", @"jpg": @"public.jpeg",
                @"jpeg": @"public.jpeg", @"gif": @"com.compuserve.gif", @"mp3": @"public.mp3",
                @"m4a": @"public.mpeg-4-audio", @"wav": @"com.microsoft.waveform-audio",
                @"mp4": @"public.mpeg-4", @"mov": @"com.apple.quicktime-movie", @"zip": @"public.zip-archive",
                @"deb": @"com.debian.package", @"txt": @"public.plain-text", @"log": @"public.plain-text",
                @"json": @"public.json", @"xml": @"public.xml", @"html": @"public.html", @"css": @"public.css",
                @"js": @"com.netscape.javascript-source", @"sh": @"public.shell-script", @"dylib": @"public.mach-o",
                @"app": @"com.apple.application-bundle", @"framework": @"com.apple.framework",
                @"ipa": @"com.apple.itunes.ipa", @"tipa": @"com.apple.itunes.ipa",
                @"pdf": @"com.adobe.pdf", @"svg": @"public.svg-image"};
    });
    return map[ext] ?: [NSString stringWithFormat:@"public.data（.%@）", ext];
}

#pragma mark - TableView

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.sections.count; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? @"文件" : @"权限";
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.sections[section].count; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"info";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue2 reuseIdentifier:cid];
    NSArray *row = self.sections[indexPath.section][indexPath.row];
    cell.textLabel.text = row[0];
    cell.textLabel.textColor = [MTTheme textDim];
    cell.textLabel.font = [UIFont systemFontOfSize:14];
    cell.detailTextLabel.text = row[1];
    cell.detailTextLabel.textColor = [MTTheme text];
    cell.detailTextLabel.font = [UIFont systemFontOfSize:13];
    cell.detailTextLabel.numberOfLines = 0;
    cell.backgroundColor = [MTTheme cell];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSArray *row = self.sections[indexPath.section][indexPath.row];
    if (row.count > 1) {
        UIPasteboard.generalPasteboard.string = row[1];
        [MTAlertCenter showWithTitle:@"已复制" message:row[1]];
    }
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
