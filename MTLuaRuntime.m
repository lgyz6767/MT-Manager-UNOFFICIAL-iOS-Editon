#import "MTLuaRuntime.h"
#import "MTExtV2.h"
#import "MTExtSafety.h"
#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"
#include <dlfcn.h>
#import <objc/runtime.h>

static UIViewController *ctrlTopVC(void);

// ============================================================
//  内置 Lua 运行时（宿主链接 lua 5.4 静态目标文件）
//  只暴露白名单 API；io / os.execute / dofile / loadfile 全部摘掉。
// ============================================================

static UIColor *LC(NSString *sel, UIColor *fb) {
    id cls = NSClassFromString(@"MTTheme");
    SEL s = NSSelectorFromString(sel);
    if (![cls respondsToSelector:s]) return fb;
    UIColor *(*fn)(id, SEL) = (void *)[cls methodForSelector:s];
    return fn(cls, s) ?: fb;
}
static UIColor *LBg(void)     { return LC(@"bg", [UIColor colorWithWhite:0.09 alpha:1]); }
static UIColor *LPanel(void)  { return LC(@"panel", [UIColor colorWithWhite:0.155 alpha:1]); }
static UIColor *LCell(void)   { return LC(@"cell", [UIColor colorWithWhite:0.15 alpha:1]); }
static UIColor *LText(void)   { return LC(@"text", [UIColor whiteColor]); }
static UIColor *LDim(void)    { return LC(@"textDim", [UIColor colorWithWhite:0.62 alpha:1]); }
static UIColor *LAccent(void) { return LC(@"accent", [UIColor colorWithRed:0.24 green:0.51 blue:0.96 alpha:1]); }

static const char *kCtrlKey = "__mt_lua_ctrl";

@interface MTLuaPageController ()
@property (nonatomic, strong) NSDictionary *ext;
@property (nonatomic, copy) NSString *itemID;
@property (nonatomic, strong) NSDictionary *context;
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIStackView *stack;
@property (nonatomic, strong) NSMutableDictionary *values;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *refs;
@property (nonatomic, assign) lua_State *L;
@property (nonatomic, strong) NSArray *elements;
@property (nonatomic, copy) NSString *errorText;
@end

@implementation MTLuaPageController

- (instancetype)initWithExtension:(NSDictionary *)ext itemID:(NSString *)itemID context:(NSDictionary *)ctx {
    self = [super init];
    if (self) {
        _ext = ext; _itemID = [itemID copy]; _context = ctx ?: @{};
        _values = [NSMutableDictionary dictionary];
        _refs = [NSMutableArray array];
    }
    return self;
}

- (void)dealloc {
    if (_L) {
        for (NSNumber *r in _refs) luaL_unref(_L, LUA_REGISTRYINDEX, r.intValue);
        lua_close(_L);
        _L = NULL;
    }
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    // Lua 脚本如果在主线程死循环，宿主会被 watchdog 杀掉；用 active 标记让下次启动能判定并禁用
    MTExtSafetyMarkActive(self.ext[@"id"]);
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    MTExtSafetyClearActive();
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.edgesForExtendedLayout = UIRectEdgeNone;
    self.view.backgroundColor = LBg();
    self.title = self.ext[@"name"] ?: @"Lua 扩展";

    self.scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    self.scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.scroll.alwaysBounceVertical = YES;
    [self.view addSubview:self.scroll];

    self.stack = [[UIStackView alloc] initWithFrame:CGRectMake(16, 16, self.view.bounds.size.width - 32, 100)];
    self.stack.axis = UILayoutConstraintAxisVertical;
    self.stack.spacing = 10;
    self.stack.alignment = UIStackViewAlignmentFill;
    [self.scroll addSubview:self.stack];

    [self boot];
}

#pragma mark - Lua 环境

- (void)boot {
    NSString *dir = self.ext[@"dir"];
    NSString *entry = self.ext[@"entry"] ?: @"main.lua";
    NSString *path = [dir stringByAppendingPathComponent:entry];
    NSString *src = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
    if (!src.length) {
        self.errorText = [NSString stringWithFormat:@"脚本不存在或为空：%@", path];
        [self renderError];
        return;
    }

    self.L = luaL_newstate();
    if (!self.L) { self.errorText = @"无法创建 Lua 状态"; [self renderError]; return; }
    luaL_openlibs(self.L);
    [self stripDangerous];

    lua_pushlightuserdata(self.L, (__bridge void *)self);
    lua_setfield(self.L, LUA_REGISTRYINDEX, kCtrlKey);
    [self installHostAPI];

    // 扩展信息
    lua_newtable(self.L);
    lua_pushstring(self.L, [self.ext[@"id"] description].UTF8String);
    lua_setfield(self.L, -2, "id");
    lua_pushstring(self.L, [self.ext[@"version"] description].UTF8String);
    lua_setfield(self.L, -2, "version");
    lua_pushstring(self.L, [self.itemID description].UTF8String);
    lua_setfield(self.L, -2, "item");
    lua_setglobal(self.L, "ext");

    if (luaL_loadbufferx(self.L, src.UTF8String, src.length, entry.UTF8String, "t") != LUA_OK) {
        self.errorText = [NSString stringWithFormat:@"语法错误：%@", [self popError] ?: @"未知"];
        [self renderError];
        return;
    }
    if (lua_pcall(self.L, 0, 1, 0) != LUA_OK) {
        self.errorText = [NSString stringWithFormat:@"脚本执行失败：%@", [self popError] ?: @"未知"];
        [self renderError];
        return;
    }
    if (!lua_istable(self.L, -1)) {
        self.errorText = @"main.lua 必须 return 一个模块表（{ build = function(ctx) ... end }）";
        [self renderError];
        return;
    }
    lua_setglobal(self.L, "__mt_module");
    [self buildUI];
}

- (NSString *)popError {
    NSString *s = nil;
    if (lua_isstring(self.L, -1)) s = [NSString stringWithUTF8String:lua_tostring(self.L, -1)];
    lua_pop(self.L, 1);
    return s ?: @"未知错误";
}

- (void)stripDangerous {
    const char *dangerous[] = {"io", "package", "dofile", "loadfile"};
    for (size_t i = 0; i < sizeof(dangerous)/sizeof(*dangerous); i++) {
        const char *name = dangerous[i];
        lua_pushnil(self.L);
        lua_setglobal(self.L, name);
    }
    lua_getglobal(self.L, "os");
    if (lua_istable(self.L, -1)) {
        const char *osKill[] = {"execute", "exit", "remove", "rename", "setlocale"};
        for (size_t i = 0; i < sizeof(osKill)/sizeof(*osKill); i++) {
            const char *k = osKill[i];
            lua_pushnil(self.L);
            lua_setfield(self.L, -2, k);
        }
    }
    lua_pop(self.L, 1);
}

#pragma mark - 宿主 API

static MTLuaPageController *Ctrl(lua_State *L) {
    lua_getfield(L, LUA_REGISTRYINDEX, kCtrlKey);
    MTLuaPageController *c = (__bridge MTLuaPageController *)lua_touserdata(L, -1);
    lua_pop(L, 1);
    return c;
}

static int l_print(lua_State *L) {
    NSMutableString *s = [NSMutableString string];
    int n = lua_gettop(L);
    for (int i = 1; i <= n; i++) {
        size_t len = 0;
        const char *p = luaL_tolstring(L, i, &len);
        if (p) { if (s.length) [s appendString:@"\t"]; [s appendString:[NSString stringWithUTF8String:p]]; }
        lua_pop(L, 1);
    }
    NSLog(@"[LuaExt] %@", s);
    return 0;
}

static int l_alert(lua_State *L) {
    const char *title = luaL_optstring(L, 1, "提示");
    const char *msg = luaL_optstring(L, 2, "");
    dispatch_async(dispatch_get_main_queue(), ^{
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:[NSString stringWithUTF8String:title]
                                                                   message:[NSString stringWithUTF8String:msg]
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        UIViewController *top = ctrlTopVC();
        if (top) [top presentViewController:ac animated:YES completion:nil];
    });
    return 0;
}

static UIViewController *ctrlTopVC(void) {
    UIWindow *win = nil;
    for (UIWindow *w in UIApplication.sharedApplication.windows) if (w.isKeyWindow) { win = w; break; }
    UIViewController *vc = win.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

static int l_read(lua_State *L) {
    const char *p = luaL_checkstring(L, 1);
    NSString *path = [NSString stringWithUTF8String:p];
    NSData *d = [NSData dataWithContentsOfFile:path];
    if (!d) { lua_pushnil(L); lua_pushstring(L, "读不到文件"); return 2; }
    lua_pushstring(L, d.length ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding].UTF8String ?: "" : "");
    return 1;
}

static int l_exists(lua_State *L) {
    const char *p = luaL_checkstring(L, 1);
    lua_pushboolean(L, [[NSFileManager defaultManager] fileExistsAtPath:[NSString stringWithUTF8String:p]]);
    return 1;
}

static int l_list(lua_State *L) {
    const char *p = luaL_checkstring(L, 1);
    NSString *dir = [NSString stringWithUTF8String:p];
    NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL] ?: @[];
    names = [names sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
    lua_newtable(L);
    int i = 1;
    for (NSString *n in names) { lua_pushstring(L, n.UTF8String); lua_rawseti(L, -2, i++); }
    return 1;
}

static int l_write(lua_State *L) {
    const char *p = luaL_checkstring(L, 1);
    const char *data = luaL_checkstring(L, 2);
    MTLuaPageController *c = Ctrl(L);
    NSString *eid = [c.ext[@"id"] description] ?: @"";
    NSData *d = [NSData dataWithBytes:data length:strlen(data)];
    BOOL ok = MTExtCreateFile(eid, [NSString stringWithUTF8String:p], d, NULL);
    lua_pushboolean(L, ok);
    return 1;
}

static int l_delete(lua_State *L) {
    const char *p = luaL_checkstring(L, 1);
    MTLuaPageController *c = Ctrl(L);
    NSString *eid = [c.ext[@"id"] description] ?: @"";
    lua_pushboolean(L, MTExtDeleteFile(eid, [NSString stringWithUTF8String:p], NULL));
    return 1;
}

static int l_shell(lua_State *L) {
    const char *cmd = luaL_checkstring(L, 1);
    MTLuaPageController *c = Ctrl(L);
    NSString *eid = [c.ext[@"id"] description] ?: @"";
    typedef pid_t (*ShellRun)(NSString *, NSString *, NSString *, void (^)(NSString *, BOOL), void (^)(int));
    ShellRun run = (ShellRun)dlsym(RTLD_DEFAULT, "MTExtShellRun");
    if (!run) { lua_pushinteger(L, -1); return 1; }
    // 回调可选；没有回调时同步等结果（内部会弹权限窗 + 跑命令）
    BOOL hasCB = lua_isfunction(L, 2);
    int cbRef = hasCB ? luaL_ref(L, LUA_REGISTRYINDEX) : LUA_NOREF;
    __block int status = -1;
    __block NSMutableString *buf = [NSMutableString string];
    pid_t pid = run(eid, [NSString stringWithUTF8String:cmd], @"/var/mobile", ^(NSString *chunk, BOOL isErr) {
        if (buf.length < 20000) [buf appendString:chunk ?: @""];
    }, ^(int st) {
        status = st;
        if (hasCB) {
            MTLuaPageController *cc = c;
            dispatch_async(dispatch_get_main_queue(), ^{
                lua_State *LL = cc.L;
                if (!LL || cbRef == LUA_NOREF) return;
                lua_rawgeti(LL, LUA_REGISTRYINDEX, cbRef);
                lua_pushinteger(LL, st);
                lua_pushstring(LL, buf.UTF8String);
                if (lua_pcall(LL, 2, 0, 0) != LUA_OK) {
                    NSLog(@"[LuaExt] shell 回调错误：%@", lua_tostring(LL, -1));
                    lua_pop(LL, 1);
                }
                luaL_unref(LL, LUA_REGISTRYINDEX, cbRef);
            });
        }
    });
    if (hasCB) { lua_pushinteger(L, pid); return 1; }
    lua_pushinteger(L, status);
    lua_pushstring(L, buf.UTF8String ?: "");
    return 2;
}

static int l_http(lua_State *L) {
    const char *url = luaL_checkstring(L, 1);
    MTLuaPageController *c = Ctrl(L);
    NSString *eid = [c.ext[@"id"] description] ?: @"";
    BOOL hasCB = lua_isfunction(L, 2);
    int cbRef = hasCB ? luaL_ref(L, LUA_REGISTRYINDEX) : LUA_NOREF;
    MTExtNetRequest(eid, [NSString stringWithUTF8String:url], nil, ^(NSData *d, NSInteger code, NSError *e) {
        if (!hasCB) return;
        MTLuaPageController *cc = c;
        dispatch_async(dispatch_get_main_queue(), ^{
            lua_State *LL = cc.L;
            if (!LL) return;
            lua_rawgeti(LL, LUA_REGISTRYINDEX, cbRef);
            lua_pushinteger(LL, code);
            if (d) lua_pushstring(LL, ([[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"").UTF8String);
            else lua_pushnil(LL);
            lua_pushstring(LL, e.localizedDescription.UTF8String ?: "");
            if (lua_pcall(LL, 3, 0, 0) != LUA_OK) {
                NSLog(@"[LuaExt] http 回调错误：%@", lua_tostring(LL, -1));
                lua_pop(LL, 1);
            }
            luaL_unref(LL, LUA_REGISTRYINDEX, cbRef);
        });
    });
    return 0;
}

static int l_values(lua_State *L) {
    MTLuaPageController *c = Ctrl(L);
    lua_newtable(L);
    [c.values enumerateKeysAndObjectsUsingBlock:^(NSString *k, id v, BOOL *stop) {
        if ([v isKindOfClass:[NSString class]]) {
            lua_pushstring(L, [v description].UTF8String);
            lua_setfield(L, -2, k.UTF8String);
        }
    }];
    return 1;
}

static int l_refresh(lua_State *L) {
    MTLuaPageController *c = Ctrl(L);
    dispatch_async(dispatch_get_main_queue(), ^{ [c rebuild]; });
    return 0;
}

- (void)installHostAPI {
    struct { const char *name; lua_CFunction fn; } api[] = {
        {"print", l_print}, {"alert", l_alert}, {"read", l_read}, {"exists", l_exists},
        {"list", l_list}, {"write", l_write}, {"delete", l_delete},
        {"shell", l_shell}, {"http", l_http}, {"values", l_values}, {"refresh", l_refresh},
    };
    lua_newtable(self.L);
    for (size_t i = 0; i < sizeof(api)/sizeof(api[0]); i++) {
        lua_pushcfunction(self.L, api[i].fn);
        lua_setfield(self.L, -2, api[i].name);
    }
    lua_setglobal(self.L, "mt");
}

#pragma mark - 构建 UI

- (NSArray *)callBuild {
    lua_State *L = self.L;
    lua_getglobal(L, "__mt_module");
    if (!lua_istable(L, -1)) { lua_pop(L, 1); return @[]; }
    lua_getfield(L, -1, "build");
    if (!lua_isfunction(L, -1)) {
        lua_pop(L, 2);
        // 没有 build：允许模块直接给 elements 表
        lua_getglobal(L, "__mt_module");
        lua_getfield(L, -1, "elements");
        NSArray *e = lua_istable(L, -1) ? [self objFromLua:-1] : @[];
        lua_pop(L, 2);
        return [e isKindOfClass:[NSArray class]] ? e : @[];
    }
    // ctx
    lua_newtable(L);
    lua_pushstring(L, [self.itemID description].UTF8String);
    lua_setfield(L, -2, "item");
    for (NSString *k in self.context) {
        id v = self.context[k];
        if ([v isKindOfClass:[NSString class]]) { lua_pushstring(L, [v description].UTF8String); lua_setfield(L, -2, k.UTF8String); }
    }
    if (lua_pcall(L, 1, 1, 0) != LUA_OK) {
        NSString *err = [self popError];
        self.errorText = [NSString stringWithFormat:@"build() 失败：%@", err ?: @"未知"];
        lua_pop(L, 1);   // 弹出模块表
        return @[];
    }
    NSArray *elems = nil;
    if (lua_istable(L, -1)) {
        id v = [self objFromLua:-1];
        elems = [v isKindOfClass:[NSArray class]] ? v : @[];
    }
    lua_pop(L, 2);
    return elems ?: @[];
}

- (void)buildUI {
    self.errorText = nil;
    NSArray *elems = [self callBuild];
    self.elements = elems;
    if (self.errorText) { [self renderError]; return; }
    if (!elems.count) {
        self.errorText = @"build() 没有返回任何元素（应返回 { {type='label', text='...'}, ... }）";
        [self renderError];
        return;
    }
    [self renderElements:elems];
}

- (void)rebuild {
    [self.stack.arrangedSubviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
    self.values = [NSMutableDictionary dictionary];
    [self buildUI];
}

- (void)renderError {
    [self.stack.arrangedSubviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
    UILabel *l = [[UILabel alloc] init];
    l.numberOfLines = 0;
    l.textColor = [UIColor colorWithRed:1 green:0.45 blue:0.45 alpha:1];
    l.font = [UIFont fontWithName:@"Menlo" size:12] ?: [UIFont systemFontOfSize:12];
    l.text = self.errorText ?: @"未知错误";
    [self.stack addArrangedSubview:l];
    [self relayout];
}

- (void)renderElements:(NSArray *)elems {
    for (id raw in elems) {
        if (![raw isKindOfClass:[NSDictionary class]]) continue;
        NSDictionary *e = raw;
        NSString *type = [e[@"type"] description] ?: @"label";
        if ([type isEqualToString:@"header"]) {
            UILabel *l = [[UILabel alloc] init];
            l.text = [e[@"text"] description] ?: @"";
            l.font = [UIFont boldSystemFontOfSize:20];
            l.textColor = LText();
            [self.stack addArrangedSubview:l];
        } else if ([type isEqualToString:@"label"] || [type isEqualToString:@"text"]) {
            UILabel *l = [[UILabel alloc] init];
            l.numberOfLines = 0;
            l.text = [e[@"text"] description] ?: @"";
            l.font = [UIFont systemFontOfSize:[e[@"size"] floatValue] ?: 14];
            l.textColor = LText();
            [self.stack addArrangedSubview:l];
        } else if ([type isEqualToString:@"dim"]) {
            UILabel *l = [[UILabel alloc] init];
            l.numberOfLines = 0;
            l.text = [e[@"text"] description] ?: @"";
            l.font = [UIFont systemFontOfSize:12];
            l.textColor = LDim();
            [self.stack addArrangedSubview:l];
        } else if ([type isEqualToString:@"button"]) {
            UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
            b.backgroundColor = LAccent();
            b.layer.cornerRadius = 10;
            b.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
            [b setTitle:[e[@"text"] description] ?: @"按钮" forState:UIControlStateNormal];
            [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
            [b.heightAnchor constraintEqualToConstant:44].active = YES;
            [b addTarget:self action:@selector(tapButton:) forControlEvents:UIControlEventTouchUpInside];
            objc_setAssociatedObject(b, "mt_lua_action", e[@"actionIndex"], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [self.stack addArrangedSubview:b];
        } else if ([type isEqualToString:@"textfield"] || [type isEqualToString:@"input"]) {
            UITextField *tf = [[UITextField alloc] init];
            tf.backgroundColor = LCell();
            tf.textColor = LText();
            tf.font = [UIFont fontWithName:@"Menlo" size:13] ?: [UIFont systemFontOfSize:13];
            tf.placeholder = [e[@"placeholder"] description] ?: @"";
            tf.layer.cornerRadius = 8;
            UIView *pad = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 10, 36)];
            tf.leftView = pad;
            tf.leftViewMode = UITextFieldViewModeAlways;
            [tf.heightAnchor constraintEqualToConstant:36].active = YES;
            [tf addTarget:self action:@selector(fieldChanged:) forControlEvents:UIControlEventEditingChanged];
            objc_setAssociatedObject(tf, "mt_lua_id", e[@"id"] ?: @"value", OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if ([e[@"value"] isKindOfClass:[NSString class]]) tf.text = e[@"value"];
            [self.stack addArrangedSubview:tf];
        } else if ([type isEqualToString:@"spacer"]) {
            UIView *v = [[UIView alloc] init];
            CGFloat h = [e[@"height"] floatValue] > 0 ? [e[@"height"] floatValue] : 12;
            [v.heightAnchor constraintEqualToConstant:h].active = YES;
            [self.stack addArrangedSubview:v];
        } else if ([type isEqualToString:@"divider"]) {
            UIView *v = [[UIView alloc] init];
            v.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
            [v.heightAnchor constraintEqualToConstant:1].active = YES;
            [self.stack addArrangedSubview:v];
        }
    }
    [self relayout];
}

- (void)relayout {
    CGSize fit = [self.stack systemLayoutSizeFittingSize:CGSizeMake(self.view.bounds.size.width - 32, 0)
                                withHorizontalFittingPriority:UILayoutPriorityRequired
                                      verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    self.stack.frame = CGRectMake(16, 16, self.view.bounds.size.width - 32, fit.height);
    self.scroll.contentSize = CGSizeMake(self.view.bounds.size.width, fit.height + 40);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self relayout];
}

- (void)fieldChanged:(UITextField *)tf {
    NSString *key = objc_getAssociatedObject(tf, "mt_lua_id") ?: @"value";
    if (tf.text) self.values[key] = tf.text;
}

- (void)tapButton:(UIButton *)b {
    NSNumber *idx = objc_getAssociatedObject(b, "mt_lua_action");
    if (!idx || !self.L) return;
    lua_State *L = self.L;
    lua_rawgeti(L, LUA_REGISTRYINDEX, idx.intValue);
    lua_newtable(L);
    [self.values enumerateKeysAndObjectsUsingBlock:^(NSString *k, id v, BOOL *stop) {
        lua_pushstring(L, [v description].UTF8String);
        lua_setfield(L, -2, k.UTF8String);
    }];
    if (lua_pcall(L, 1, 0, 0) != LUA_OK) {
        NSString *err = [self popError];
        NSLog(@"[LuaExt] 按钮回调错误：%@", err);
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"脚本出错" message:err preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
    }
}

#pragma mark - Lua → ObjC

 - (id)objFromLua:(int)idx {
    lua_State *L = self.L;
    int absIdx = idx < 0 ? lua_gettop(L) + idx + 1 : idx;
    int t = lua_type(L, absIdx);
    if (t == LUA_TSTRING) return [NSString stringWithUTF8String:lua_tostring(L, absIdx)];
    if (t == LUA_TNUMBER) return @(lua_tonumber(L, absIdx));
    if (t == LUA_TBOOLEAN) return @(lua_toboolean(L, absIdx) ? YES : NO);
    if (t == LUA_TTABLE) {
        // 有 1 号键当数组，否则当字典
        lua_rawgeti(L, absIdx, 1);
        BOOL isArray = !lua_isnil(L, -1);
        lua_pop(L, 1);
        if (isArray) {
            NSMutableArray *a = [NSMutableArray array];
            lua_pushnil(L);
            while (lua_next(L, absIdx) != 0) {
                id v = [self objFromLua:-1];
                if (v) [a addObject:v];
                lua_pop(L, 1);
            }
            return a;
        }
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        lua_pushnil(L);
        while (lua_next(L, absIdx) != 0) {
            NSString *key = nil;
            if (lua_type(L, -2) == LUA_TSTRING) key = [NSString stringWithUTF8String:lua_tostring(L, -2)];
            if (key.length) {
                if (lua_isfunction(L, -1)) {
                    int ref = luaL_ref(L, LUA_REGISTRYINDEX);   // 会弹出函数
                    [self.refs addObject:@(ref)];
                    if ([key isEqualToString:@"onTap"] || [key isEqualToString:@"action"]) d[@"actionIndex"] = @(ref);
                    continue;   // ref 已弹值，key 还在栈顶，下一轮 lua_next 用
                }
                id v = [self objFromLua:-1];
                if (v) d[key] = v;
            }
            lua_pop(L, 1);      // 弹值，保留 key 给 lua_next
        }
        return d;
    }
    return nil;
}

@end
