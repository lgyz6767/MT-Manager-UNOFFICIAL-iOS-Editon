// AndroidBackPrefsListController —— 偏好设置控制器
// - 设置面板 8 语言本地化：从 bundle 的 Localizable.strings 按系统语言读取（与 tweak 共用同一套文案）
// - 多选项（返回策略/黑白名单/样式）用标准 PSListItemsController 弹窗列表
//   （validTitles 使用 "Localizable:KEY" 前缀，Preferences 原生本地化，无需子类）
// - 按钮：复制日志到剪贴板 / Filza 打开日志（filza:// 协议）
// - 写入 suite 并广播即时生效（com.local.androidback/prefsChanged）
#import <Preferences/Preferences.h>

static NSString *ABLang(void) {
    NSString *pref = [[NSLocale preferredLanguages] firstObject] ?: @"en";
    NSString *lower = pref.lowercaseString;
    if ([lower hasPrefix:@"zh-hans"] || [lower hasPrefix:@"zh-cn"] || [lower hasPrefix:@"zh-sg"]) return @"zh-Hans";
    if ([lower hasPrefix:@"zh"] || [lower hasPrefix:@"zh-hant"] || [lower hasPrefix:@"zh-tw"] || [lower hasPrefix:@"zh-hk"]) return @"zh-Hant";
    if ([lower hasPrefix:@"ja"]) return @"ja";
    if ([lower hasPrefix:@"ko"]) return @"ko";
    if ([lower hasPrefix:@"fr"]) return @"fr";
    if ([lower hasPrefix:@"de"]) return @"de";
    if ([lower hasPrefix:@"es"]) return @"es";
    return @"en";
}

@interface AndroidBackPrefsListController : PSListController
@end

// 全局本地化查询：bundle 的 Localizable.strings 按系统语言读取（全程 @try，绝不干扰页面加载）
static NSString *ABPrefsLoc(NSString *key) {
    @try {
        static NSBundle *langBundle = nil;
        if (!langBundle) {
            NSBundle *selfBundle = [NSBundle bundleForClass:[AndroidBackPrefsListController class]];
            NSString *lang = ABLang();
            NSString *path = [selfBundle pathForResource:@"Localizable" ofType:@"strings"
                                              inDirectory:[NSString stringWithFormat:@"%@.lproj", lang]];
            if (!path) path = [selfBundle pathForResource:@"Localizable" ofType:@"strings" inDirectory:@"en.lproj"];
            NSString *dir = path ? [path stringByDeletingLastPathComponent] : selfBundle.bundlePath;
            langBundle = [NSBundle bundleWithPath:dir] ?: selfBundle;
        }
        NSString *v = [langBundle localizedStringForKey:key value:key table:@"Localizable"];
        return v ?: key;
    } @catch (NSException *e) {
        return key;
    }
}

@implementation AndroidBackPrefsListController

- (NSString *)loc:(NSString *)key { return ABPrefsLoc(key); }

- (id)specifiers {
    if (!_specifiers) {
        NSMutableArray *arr = [[self loadSpecifiersFromPlistName:@"Root" target:self] mutableCopy];
        for (PSSpecifier *spec in arr) {
            NSString *labelKey = [spec propertyForKey:@"labelKey"];
            if (labelKey.length) [spec setName:[self loc:labelKey]];
            NSString *footerKey = [spec propertyForKey:@"footerKey"];
            if (footerKey.length) [spec setProperty:[self loc:footerKey] forKey:@"footerText"];
            NSArray *titles = [spec propertyForKey:@"validTitles"];
            if (titles.count) {
                NSMutableArray *tr = [NSMutableArray arrayWithCapacity:titles.count];
                for (NSString *t in titles) [tr addObject:[self loc:t]];
                // PSSegmentCell/PSMultiValueCell 显示走 spec.titles（KVC 属性），plist property 双写保证生效
                @try { [spec setValue:tr forKey:@"titles"]; } @catch (NSException *e) {}
                @try { [spec setValue:tr forKey:@"validTitles"]; } @catch (NSException *e) {}
                [spec setProperty:tr forKey:@"titles"];
                [spec setProperty:tr forKey:@"validTitles"];
            }
        }
        _specifiers = arr;
    }
    return _specifiers;
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    [super setPreferenceValue:value specifier:specifier];
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         CFSTR("com.local.androidback/prefsChanged"),
                                         NULL, NULL, YES);
}

// ── 日志按钮 ──
- (void)copyLog {
    NSString *path = @"/var/mobile/Documents/AndroidBack.log";
    NSString *content = [[NSString alloc] initWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
    if (content.length) {
        [UIPasteboard generalPasteboard].string = content;
        [self showAlert:[self loc:@"LOG_COPIED"]];
    } else {
        [self showAlert:[self loc:@"LOG_EMPTY"]];
    }
}

- (void)openLogInFilza {
    NSString *url = @"filza://view/var/mobile/Documents/AndroidBack.log";
    if ([[UIApplication sharedApplication] canOpenURL:[NSURL URLWithString:url]]) {
        [[UIApplication sharedApplication] openURL:[NSURL URLWithString:url]
                                           options:@{}
                                 completionHandler:nil];
    } else {
        [self showAlert:[self loc:@"FILZA_NOT_FOUND"]];
    }
}

- (void)showAlert:(NSString *)msg {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"AndroidBack"
                                                                message:msg
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end
