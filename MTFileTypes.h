//
//  MTFileTypes.h — 文件类型判定的小工具（各模块共用）
//
//  .tipa：TrollStore 生态里常用的「已经带签名的 IPA」命名，内容与 ipa 完全一致
//  （Payload/xxx.app 的 zip 包）。这里统一按 ipa 处理：同样的图标、同样的
//  IPA 详情 / 查看 / 安装入口，不再落到压缩包或文本预览里。
//

#import <Foundation/Foundation.h>

/// 扩展名是否属于「iOS 安装包」（ipa / tipa，大小写不敏感）
static inline BOOL MTIsIPAExtension(NSString *ext) {
    if (!ext.length) return NO;
    NSString *e = ext.lowercaseString;
    return [e isEqualToString:@"ipa"] || [e isEqualToString:@"tipa"];
}

/// 路径是否是 iOS 安装包
static inline BOOL MTIsIPAPath(NSString *path) {
    return MTIsIPAExtension(path.pathExtension);
}

/// 安装包 / 压缩包判定里共用的「安装包扩展名」列表（zip 类容器但不按压缩包打开）
static inline NSArray<NSString *> *MTIPAExtensionList(void) {
    return @[@"ipa", @"tipa"];
}
