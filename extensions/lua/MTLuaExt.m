#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import "MTLuaAPI.h"
#include <dlfcn.h>
#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"

// ============================================================
//  Lua 扩展：把 lua 5.4.7 静态编进 dylib（vendor/liblua.a），
//  UI 是一个脚本编辑 + 运行面板，并接管 .lua 文件的编辑器。
//  脚本目录：Documents/MTFile/lua
// ============================================================

static UIColor *LuaColor(NSString *sel, UIColor *fb) {
    id cls = NSClassFromString(@"MTTheme");
    SEL s = NSSelectorFromString(sel);
    if (![cls respondsToSelector:s]) return fb;
    IMP imp = [cls methodForSelector:s];
    UIColor *(*fn)(id, SEL) = (void *)imp;
    return fn(cls, s) ?: fb;
}
static UIColor *LuaBg(void)     { return LuaColor(@"bg", [UIColor colorWithWhite:0.09 alpha:1]); }
static UIColor *LuaPanel(void)  { return LuaColor(@"panel", [UIColor colorWithWhite:0.155 alpha:1]); }
static UIColor *LuaCell(void)   { return LuaColor(@"cell", [UIColor colorWithWhite:0.15 alpha:1]); }
static UIColor *LuaText(void)   { return LuaColor(@"text", [UIColor whiteColor]); }
static UIColor *LuaDim(void)    { return LuaColor(@"textDim", [UIColor colorWithWhite:0.62 alpha:1]); }
static UIColor *LuaAccent(void) { return LuaColor(@"accent", [UIColor colorWithRed:0.24 green:0.51 blue:0.96 alpha:1]); }

static NSString *LuaScriptDir(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *base = nil;
    for (NSString *p in @[@"/var/mobile/Documents/MTFile/lua",
                          [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/MTFile/lua"]]) {
        NSError *e = nil;
        if ([fm createDirectoryAtPath:p withIntermediateDirectories:YES attributes:nil error:&e]) { base = p; break; }
    }
    if (!base) base = NSTemporaryDirectory();
    return base;
}

static NSMutableString *gLuaOut = nil;

static int lua_capture_print(lua_State *L) {
    int n = lua_gettop(L);
    NSString *line = @"";
    for (int i = 1; i <= n; i++) {
        const char *s = luaL_tolstring(L, i, NULL);
        NSString *part = s ? [NSString stringWithUTF8String:s] : @"";
        lua_pop(L, 1);
        line = [line stringByAppendingString:(i == 1 ? part : [@"\t" stringByAppendingString:part])];
    }
    @synchronized (gLuaOut ?: [NSNull null]) {
        [gLuaOut appendFormat:@"%@\n", line];
    }
    return 0;
}

static int lua_host_shell(lua_State *L) {
    // host.shell(cmd) → 调用宿主终端接口（需要用户同意），返回退出码
    const char *cmd = luaL_checkstring(L, 1);
    typedef pid_t (*MT_ShellRun)(NSString *, NSString *, NSString *, void (^)(NSString *, BOOL), void (^)(int));
    MT_ShellRun run = (MT_ShellRun)dlsym(RTLD_DEFAULT, "MTExtShellRun");
    if (!run) { lua_pushinteger(L, -1); return 1; }
    __block int status = -1;
    run(@"com.lgyz.mtext.lua", [NSString stringWithUTF8String:cmd], @"/var/mobile", ^(NSString *chunk, BOOL isErr) {
        @synchronized (gLuaOut ?: [NSNull null]) { [gLuaOut appendString:chunk ?: @""]; }
    }, ^(int st) { status = st; });
    lua_pushinteger(L, status);
    return 1;
}

@interface MTLuaVC : UIViewController
@property (nonatomic, strong) UITextView *editor;
@property (nonatomic, strong) UITextView *output;
@property (nonatomic, strong) NSString *path;
@end

@implementation MTLuaVC

- (instancetype)initWithPath:(NSString *)path {
    self = [super init];
    if (self) _path = [path copy];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.edgesForExtendedLayout = UIRectEdgeNone;
    self.view.backgroundColor = LuaBg();

    if (!self.path.length) {
        self.path = [LuaScriptDir() stringByAppendingPathComponent:@"hello.lua"];
        if (![[NSFileManager defaultManager] fileExistsAtPath:self.path]) {
            NSString *demo = @"-- 点右上角「运行」执行。print 会输出到下面。\n"
                              "local t = {}\n"
                              "for i = 1, 5 do t[#t+1] = i * i end\n"
                              "print(\"平方数: \" .. table.concat(t, \", \"))\n"
                              "print(\"5.4 版本检查:\", _VERSION)\n"
                              "-- host.shell 走宿主终端（会先弹窗要权限）\n"
                              "print(\"uname 退出码:\", host and host.shell(\"uname -a\") or \"无 host\")\n";
            [demo writeToFile:self.path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        }
    }
    self.title = self.path.lastPathComponent ?: @"Lua";

    CGFloat w = self.view.bounds.size.width, h = self.view.bounds.size.height;
    self.editor = [[UITextView alloc] initWithFrame:CGRectMake(0, 0, w, h * 0.52)];
    self.editor.backgroundColor = LuaPanel();
    self.editor.textColor = LuaText();
    self.editor.font = [UIFont fontWithName:@"Menlo" size:12] ?: [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    self.editor.text = [NSString stringWithContentsOfFile:self.path encoding:NSUTF8StringEncoding error:NULL] ?: @"";
    self.editor.autocorrectionType = UITextAutocorrectionTypeNo;
    self.editor.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.editor.keyboardType = UIKeyboardTypeASCIICapable;
    [self.view addSubview:self.editor];

    self.output = [[UITextView alloc] initWithFrame:CGRectMake(0, h * 0.52, w, h * 0.48)];
    self.output.editable = NO;
    self.output.backgroundColor = [UIColor colorWithWhite:0.06 alpha:1];
    self.output.textColor = [UIColor colorWithWhite:0.8 alpha:1];
    self.output.font = self.editor.font;
    self.output.text = @"// 输出\n";
    [self.view addSubview:self.output];

    self.navigationItem.rightBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithTitle:@"运行" style:UIBarButtonItemStyleDone target:self action:@selector(runTapped)],
        [[UIBarButtonItem alloc] initWithTitle:@"保存" style:UIBarButtonItemStylePlain target:self action:@selector(saveTapped)],
    ];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(kb:) name:UIKeyboardWillChangeFrameNotification object:nil];
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }

- (void)kb:(NSNotification *)n {
    CGRect r = [n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGFloat kbH = MAX(0, self.view.bounds.size.height - r.origin.y);
    CGFloat h = self.view.bounds.size.height;
    self.editor.frame = CGRectMake(0, 0, self.view.bounds.size.width, MAX(80, h * 0.52 - kbH * 0.6));
}

- (void)saveTapped {
    NSError *e = nil;
    if (![self.editor.text writeToFile:self.path atomically:YES encoding:NSUTF8StringEncoding error:&e])
        [self toast:[NSString stringWithFormat:@"保存失败：%@", e.localizedDescription]];
    else [self toast:@"已保存"];
}

- (void)toast:(NSString *)msg {
    id cls = NSClassFromString(@"MTAlertCenter");
    SEL s = NSSelectorFromString(@"showWithTitle:message:");
    if ([cls respondsToSelector:s]) {
        void (*fn)(id, SEL, NSString *, NSString *) = (void *)[cls methodForSelector:s];
        fn(cls, s, @"Lua", msg);
    } else {
        self.output.text = [self.output.text stringByAppendingFormat:@"\n%@", msg];
    }
}

- (void)runTapped {
    [self.view endEditing:YES];
    [self saveTapped];
    NSString *src = self.editor.text ?: @"";
    NSString *path = self.path;
    self.output.text = @"// 运行中…\n";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        gLuaOut = [NSMutableString string];
        lua_State *L = luaL_newstate();
        luaL_openlibs(L);
        lua_pushcfunction(L, lua_capture_print);
        lua_setglobal(L, "print");

        // host.shell 表
        lua_newtable(L);
        lua_pushcfunction(L, lua_host_shell);
        lua_setfield(L, -2, "shell");
        lua_setglobal(L, "host");

        NSString *errText = nil;
        if (luaL_loadbufferx(L, src.UTF8String, src.length, path.lastPathComponent.UTF8String, "t") != LUA_OK) {
            errText = [NSString stringWithUTF8String:lua_tostring(L, -1) ?: "load error"];
            lua_pop(L, 1);
        } else if (lua_pcall(L, 0, 0, 0) != LUA_OK) {
            errText = [NSString stringWithUTF8String:lua_tostring(L, -1) ?: "runtime error"];
            lua_pop(L, 1);
        }
        NSString *out = [gLuaOut copy];
        lua_close(L);
        dispatch_async(dispatch_get_main_queue(), ^{
            NSMutableString *s = [NSMutableString stringWithString:@"// 输出\n"];
            if (out.length) [s appendString:out];
            if (errText.length) [s appendFormat:@"\n[错误] %@\n", errText];
            if (!out.length && !errText.length) [s appendString:@"（没有输出）\n"];
            self.output.text = s;
        });
    });
}
@end

#pragma mark - 扩展入口

@interface MTLuaExt : NSObject <MTExtV2Extension>
@end

@implementation MTLuaExt
- (UIViewController *)mt_makePageForItem:(NSString *)itemID context:(NSDictionary *)ctx {
    if ([itemID isEqualToString:@"scripts"]) {
        return [[MTLuaVC alloc] initWithPath:nil];
    }
    // open：如果上下文有 .lua 路径就直接编辑它
    NSString *p = ctx[@"path"];
    if ([p isKindOfClass:[NSString class]] && [p.pathExtension.lowercaseString isEqualToString:@"lua"])
        return [[MTLuaVC alloc] initWithPath:p];
    return [[MTLuaVC alloc] initWithPath:nil];
}

- (UIViewController *)mt_makeEditorForPath:(NSString *)path {
    if (!path.length || ![path.pathExtension.lowercaseString isEqualToString:@"lua"]) return nil;
    return [[MTLuaVC alloc] initWithPath:path];
}
@end

id<MTExtV2Extension> MTCreateExtension(void) { return [MTLuaExt new]; }
