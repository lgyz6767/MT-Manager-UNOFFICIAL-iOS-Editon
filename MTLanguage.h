#import <Foundation/Foundation.h>

// 极简多语言：默认跟随系统。中文环境不做事；英文环境在控件设置文案时按表翻译。
// 之所以用运行时 swizzle 而不是逐处改调用点，是因为现有工程几百处中文字面量，
// 逐处包一层 MTLocalized() 既容易漏，也会把动态文本（路径、文件名）误翻。
void MTLanguageInstall(void);
BOOL MTLanguageIsEnglish(void);
NSString *MTLoc(NSString *text);
