#import <Foundation/Foundation.h>

// 越狱根目录：rootless = /var/jb，roothide = .../.jbroot-XXXX，rootful = @""（系统根）
NSString *MTJBRoot(void);
// 把 rootless 风格相对路径（如 @"usr/bin/zip"）映射到当前架构的真实路径
NSString *MTJBPath(NSString *rel);
BOOL MTIsRoothide(void);
// TrollStore（IPA 直接装到 /var/containers/Bundle/Application，没有越狱根）
BOOL MTIsTrollStore(void);
