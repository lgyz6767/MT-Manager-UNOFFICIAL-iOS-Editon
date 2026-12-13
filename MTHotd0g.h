//
//  MTHotd0g.h
//  MTFile — hotd0g 沙盒逃逸后端
//
//  hotd0g（Simon Münch / lostfnm，https://github.com/lostfnm/hotd0g，GPL-3.0-or-later）
//  原理：siriactionsd 的 VoiceShortcuts XPC 里 resolveBookmarkData: 缺权限校验，
//  再用 PhotosFileProvider 的路径穿越把范围扩到 /private/var/mobile/Containers 与 Media。
//  不需要 App Group，覆盖 iOS 15.0 – 27.3（RC）。
//

#import <Foundation/Foundation.h>

/// 与 siriactionsd 建链是否成功（首次调用会真的连一次 XPC）
BOOL MTHotdAvailable(void);
/// 对某个路径申请访问权；内部依次试 bookmark / PhotosFileProvider 穿越 / LocalStorage fid
BOOL MTHotdGrant(NSString *path);
/// 常用根目录一次拿齐
void MTHotdGrantRoots(void);
/// 供设置页显示
NSString *MTHotdStatusText(void);
/// shim 内部日志（最近 300 行），用于定位「连上了但授权失败」这类问题
NSString *MTHotdLogText(void);
/// 逐步骤自检：identity / connect / status / grant / readdir，返回可直接展示的多行文本
NSString *MTHotdSelftest(void);