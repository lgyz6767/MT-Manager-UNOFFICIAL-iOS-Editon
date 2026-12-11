#import <Foundation/Foundation.h>

@interface MTIPATool : NSObject

// 读取 IPA 信息：bundleID / name / version / executable / appPath（Payload/X.app）/ entries
+ (NSDictionary *)inspect:(NSString *)ipaPath;

// 打补丁：改包名 / 改显示名 / 注入 dylib / 重签，产出 <原名>-patched.ipa
// dylibPath 为空表示不注入；resign 为 YES 时调用 ldid 签主二进制
+ (NSString *)patch:(NSString *)ipaPath
            bundleID:(NSString *)bundleID
         displayName:(NSString *)displayName
               dylib:(NSString *)dylibPath
              resign:(BOOL)resign
               error:(NSString **)error;

@end
