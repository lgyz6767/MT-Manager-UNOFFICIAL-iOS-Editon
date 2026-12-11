#import "MTLanguage.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static NSDictionary<NSString *, NSString *> *gMap = nil;
static BOOL gEnglish = NO;

static NSDictionary *MTLanguageTable(void) {
    static NSDictionary *d = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        d = @{
            // ── 通用按钮 / 弹窗 ──
            @"关闭": @"Close", @"取消": @"Cancel", @"确定": @"OK", @"保存": @"Save",
            @"拷贝": @"Copy", @"拷贝输出": @"Copy output", @"复制": @"Copy",
            @"全部": @"All", @"是": @"Yes", @"否": @"No", @"完成": @"Done",
            @"删除": @"Delete", @"重命名": @"Rename", @"属性": @"Properties",
            @"分享": @"Share", @"刷新": @"Refresh", @"更多": @"More", @"返回": @"Back",
            @"稍后": @"Later", @"放弃修改": @"Discard", @"保存并退出": @"Save & Exit",
            @"确定退出？": @"Quit?", @"未保存的修改": @"Unsaved changes",
            @"处理中…": @"Working…", @"未知错误": @"Unknown error",
            @"无权限": @"Permission denied", @"失败": @"Failed",
            @"安装": @"Install", @"安装完成": @"Installed", @"安装失败": @"Install failed",
            @"正在执行…": @"Running…", @"执行": @"Run", @"运行": @"Run",
            @"新建": @"New", @"添加": @"Add", @"编辑": @"Edit", @"查看": @"View",
            @"查找": @"Find", @"替换": @"Replace", @"全选": @"Select all",
            @"跳转": @"Go to", @"路径": @"Path", @"排序方式": @"Sort by",
            @"按名称": @"Name", @"按修改时间": @"Date modified", @"按大小": @"Size", @"按类型": @"Type",
            @"最近": @"Recent", @"更多工具": @"More tools",
            @"新建文件夹": @"New folder", @"新建文件": @"New file",
            @"显示隐藏文件": @"Show hidden files", @"隐藏隐藏文件": @"Hide hidden files",
            @"上级": @"Up", @"书签": @"Bookmarks", @"搜索": @"Search", @"过滤": @"Filter",

            // ── 长按菜单 ──
            @"复制 ->": @"Copy →", @"移动 ->": @"Move →", @"工具": @"Tools",
            @"压缩": @"Compress", @"打开方式…": @"Open with…", @"打开方式...": @"Open with…",
            @"添加书签": @"Add bookmark", @"包信息": @"Package info",
            @"终端安装": @"Install via terminal", @"Sileo 安装": @"Install via Sileo",
            @"解压到副文件夹": @"Extract to other pane", @"预览": @"Preview",
            @"压缩为 zip": @"Compress to zip", @"查看压缩包": @"View archive",
            @"计算 MD5": @"MD5", @"计算 SHA1": @"SHA1", @"计算 SHA256": @"SHA256",
            @"以 root 运行": @"Run as root", @"以 root 运行命令…": @"Run command as root…",
            @"以 root 运行命令…（未装提权助手）": @"Run command as root… (helper missing)",
            @"查看属性": @"Show properties", @"移动到另一窗口": @"Move to other pane",
            @"复制到另一窗口": @"Copy to other pane", @"同步到另一窗口": @"Sync to other pane",

            // ── 侧栏 / 关于 ──
            @"MT 管理器": @"MT Manager", @"使用文档": @"Documentation", @"捐赠": @"Donate",
            @"更新内容": @"Changelog", @"检测更新": @"Check for updates", @"关于": @"About",
            @"我的 iPhone": @"On My iPhone", @"iCloud 云盘": @"iCloud Drive",
            @"内部储存": @"Internal storage", @"设置": @"Settings",

            // ── 设置页 ──
            @"搜索设置项": @"Search settings", @"压缩包引擎": @"Archive engine",
            @"自动（推荐）": @"Auto (recommended)", @"内置 zip": @"Built-in zip",
            @"内置 7z": @"Built-in 7z", @"主题": @"Theme", @"跟随系统": @"Follow system",
            @"MT黑色": @"MT Dark", @"浅色主题": @"Light theme",
            @"自定义主题": @"Custom theme", @"自定义主题 ›": @"Custom theme ›",
            @"应用图标（切换后 Respring 生效）": @"App icon (respring to apply)",
            @"原生图标": @"Native icon", @"液态玻璃": @"Liquid glass",
            @"面板圆角": @"Panel corner radius", @"中间分割栏宽度": @"Divider width",
            @"副栏阴影扩散度": @"Shadow blur", @"副栏阴影深度": @"Shadow depth",
            @"侧边栏宽度": @"Sidebar width", @"顶栏高度": @"Top bar height",
            @"底栏高度": @"Bottom bar height", @"顶栏文字偏移": @"Top bar text offset",
            @"顶栏/底栏图标大小": @"Toolbar icon size", @"图标二次缩放": @"Icon secondary scale",
            @"长按振动大小": @"Long-press haptic strength", @"语言": @"Language",
            @"简体中文": @"Chinese (Simplified)", @"导出设置": @"Export settings",
            @"列表字体大小": @"List font size", @"列表行高": @"List row height",
            @"同步图标大小": @"Sync icon size", @"图标模式": @"Icon mode",
            @"自动换行 开": @"Word wrap on", @"自动换行 关": @"Word wrap off",
            @"只读模式 开": @"Read-only on", @"只读模式 关": @"Read-only off",
            @"计算中…": @"Calculating…", @"包含": @"Contains", @"大小": @"Size",
            @"名称": @"Name", @"修改时间": @"Modified", @"创建时间": @"Created",
            @"权限": @"Permissions", @"属主": @"Owner", @"用户组": @"Group",
            @"可读": @"Readable", @"可写": @"Writable", @"可执行": @"Executable",
            @"下载失败": @"Download failed",
            @"请手动在“文件”app内下载这个文件，然后再回来打开。": @"Please download this file in the Files app, then come back and open it.",
            @"正在读取更新内容…": @"Loading changelog…", @"已是最新版本": @"You're up to date",
            @"检查更新失败": @"Update check failed",
        };
    });
    return d;
}

BOOL MTLanguageIsEnglish(void) {
    NSString *v = [[NSUserDefaults standardUserDefaults] stringForKey:@"mt_language"];
    if ([v isEqualToString:@"en"]) return YES;
    if ([v isEqualToString:@"zh"]) return NO;
    // 跟随系统：取首选语言，非 zh 一律走英文
    NSString *pref = [NSLocale preferredLanguages].firstObject ?: @"en";
    return ![pref.lowercaseString hasPrefix:@"zh"];
}

NSString *MTLoc(NSString *text) {
    if (!gEnglish || text.length == 0) return text;
    NSString *t = MTLanguageTable()[text];
    return t ?: text;
}

// ── swizzle ──
@implementation UILabel (MTLanguage)
- (void)mt_setText:(NSString *)text { [self mt_setText:MTLoc(text)]; }
@end

@implementation UIButton (MTLanguage)
- (void)mt_setTitle:(NSString *)title forState:(UIControlState)state { [self mt_setTitle:MTLoc(title) forState:state]; }
@end

@implementation UINavigationItem (MTLanguage)
- (void)mt_setTitle:(NSString *)title { [self mt_setTitle:MTLoc(title)]; }
@end

@implementation UITextField (MTLanguage)
- (void)mt_setPlaceholder:(NSString *)p { [self mt_setPlaceholder:MTLoc(p)]; }
@end

@implementation UISegmentedControl (MTLanguage)
- (void)mt_setTitle:(NSString *)title forSegmentAtIndex:(NSUInteger)idx { [self mt_setTitle:MTLoc(title) forSegmentAtIndex:idx]; }
@end

@implementation UIAlertController (MTLanguage)
- (instancetype)mt_initWithTitle:(NSString *)title message:(NSString *)message preferredStyle:(UIAlertControllerStyle)style {
    return [self mt_initWithTitle:MTLoc(title) message:MTLoc(message) preferredStyle:style];
}
@end

@implementation UIAlertAction (MTLanguage)
+ (instancetype)mt_actionWithTitle:(NSString *)title style:(UIAlertActionStyle)style handler:(void (^)(UIAlertAction *))handler {
    return [self mt_actionWithTitle:MTLoc(title) style:style handler:handler];
}
@end

@implementation UIBarButtonItem (MTLanguage)
- (instancetype)mt_initWithTitle:(NSString *)title style:(UIBarButtonItemStyle)style target:(id)target action:(SEL)action {
    return [self mt_initWithTitle:MTLoc(title) style:style target:target action:action];
}
@end

static void MTSwizzle(Class cls, SEL a, SEL b) {
    Method ma = class_getInstanceMethod(cls, a), mb = class_getInstanceMethod(cls, b);
    if (ma && mb) method_exchangeImplementations(ma, mb);
}

void MTLanguageInstall(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gEnglish = MTLanguageIsEnglish();
        gMap = MTLanguageTable();
        if (!gEnglish) return;   // 中文环境什么都不做，零风险
        MTSwizzle([UILabel class], @selector(setText:), @selector(mt_setText:));
        MTSwizzle([UIButton class], @selector(setTitle:forState:), @selector(mt_setTitle:forState:));
        MTSwizzle([UINavigationItem class], @selector(setTitle:), @selector(mt_setTitle:));
        MTSwizzle([UITextField class], @selector(setPlaceholder:), @selector(mt_setPlaceholder:));
        MTSwizzle([UISegmentedControl class], @selector(setTitle:forSegmentAtIndex:), @selector(mt_setTitle:forSegmentAtIndex:));
        MTSwizzle([UIAlertController class], @selector(initWithTitle:message:preferredStyle:), @selector(mt_initWithTitle:message:preferredStyle:));
        MTSwizzle([UIBarButtonItem class], @selector(initWithTitle:style:target:action:), @selector(mt_initWithTitle:style:target:action:));
        // UIAlertAction 是类方法，需要换元类
        Method ma = class_getClassMethod([UIAlertAction class], @selector(actionWithTitle:style:handler:));
        Method mb = class_getClassMethod([UIAlertAction class], @selector(mt_actionWithTitle:style:handler:));
        if (ma && mb) method_exchangeImplementations(ma, mb);
    });
}
