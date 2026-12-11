#import <UIKit/UIKit.h>

// ============================================================
//  Lua 加载型扩展（runtime = "lua"）
//
//  扩展包里没有 dylib，只有一个 main.lua + manifest.json。
//  宿主用内置 Lua 5.4 解释脚本、生成原生 UI，不 dlopen、不申请可执行内存，
//  所以 IPA / TrollGoStore 沙盒版也能跑。
//
//  manifest 里写：
//      "runtime": "lua",
//      "entry": "main.lua",
//      "sidebar": { "category": "...", "items": [{ "id": "main", "title": "...", "icon": "..." }] }
// ============================================================

@interface MTLuaPageController : UIViewController
- (instancetype)initWithExtension:(NSDictionary *)ext itemID:(NSString *)itemID context:(NSDictionary *)ctx;
@end
