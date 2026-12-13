//
//  MTStyleGuard.m
//  MTFile
//
//  崩溃日志里发现：UIKit 给按钮上的 SF Symbol 做样式时会走
//  CUICatalog -imageByStylingImage:stylePresetName:styleConfiguration:foregroundColor:scale:
//  → CUIShapeEffectStack +sharedCIContext → CIContext → CI::GLContext，
//  在某些设备上（GPU/CoreImage 上下文坏掉，例如越狱环境）这里直接空指针 SIGSEGV。
//
//  这条路径我们左右不了，但可以在入口处截断：把
//  -[UIImage _imageWithStylePresets:tintColor:traitCollection:]
//  换成直接返回原图，UIKit 就不会去建 CoreImage 上下文，图标只是少了系统样式
//  （符号本身仍是矢量、仍能按 tintColor 染色）。
//

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <dlfcn.h>

static IMP gOriginalStyleIMP = NULL;

static UIImage *MTStylePassthrough(id self, SEL _cmd, id presets, UIColor *tint, id trait) {
    // 直接返回原图：跳过 CUICatalog 的样式渲染（也就是跳过 CoreImage）
    return (UIImage *)self;
}


#pragma mark - 兜底：把 CoreImage 整个掐掉

// 实测（iPad12,1 / iOS 18.1.1，以及 iPhone9,1 / 15.8.4）：
//   [CIContext context]                               → 崩在 CI::GLContext
//   [CIContext contextWithOptions:软件渲染]            → 同样崩
// 也就是说这些环境里 CoreImage 不是"GL 建不出来"，是整个上下文都建不出来，
// 塞 kCIContextUseSoftwareRenderer 没用。
//
// 所以这里改成直接返回 nil：调用方拿到 nil 一般会自行放弃（createCGImage 发空消息
// 返回 NULL），比让进程在 CI::GLContext 里 SIGSEGV 好。我们自己代码已经全部不用
// CoreImage（亮度/饱和度改走 CGContext，见 MTColorAdjust）。
// 想恢复：写入偏好 MTEnableCoreImage = YES 后重启 App。

static BOOL MTCoreImageKilled(void) {
    static BOOL killed = NO;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        killed = ![NSUserDefaults.standardUserDefaults boolForKey:@"MTEnableCoreImage"];
    });
    return killed;
}

BOOL MTCoreImageDisabled(void) { return MTCoreImageKilled(); }

static id MTCIContextNilClass(id self, SEL _cmd, id a, id b, id c) { return nil; }

static void MTSwizzleToNil(Class cls, NSString *name) {
    if (!cls) return;
    SEL sel = NSSelectorFromString(name);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    class_replaceMethod(cls, sel, (IMP)MTCIContextNilClass, method_getTypeEncoding(m));
}

static void MTInstallCIContextGuard(void) {
    static BOOL done = NO;
    if (done) return;
    done = YES;
    if (!MTCoreImageKilled()) return;

    Class ci = NSClassFromString(@"CIContext");
    if (!ci) {
        dlopen("/System/Library/Frameworks/CoreImage.framework/CoreImage", RTLD_LAZY);
        ci = NSClassFromString(@"CIContext");
    }
    if (!ci) return;

    // 类方法 +context / +contextWithOptions: 落在元类上
    Class meta = object_getClass(ci);
    MTSwizzleToNil(meta, @"context");
    MTSwizzleToNil(meta, @"contextWithOptions:");
    MTSwizzleToNil(meta, @"contextWithEAGLContext:");
    MTSwizzleToNil(meta, @"contextWithMTLDevice:");
    MTSwizzleToNil(meta, @"contextWithMTLCommandQueue:");

    // 实例构造
    MTSwizzleToNil(ci, @"initWithOptions:");
    MTSwizzleToNil(ci, @"initWithEAGLContext:");
    MTSwizzleToNil(ci, @"initWithMTLDevice:");
    MTSwizzleToNil(ci, @"initWithMTLCommandQueue:");
    MTSwizzleToNil(ci, @"initWithCGLContext:pixelFormat:colorSpace:");
}

__attribute__((constructor)) static void MTStyleGuardInstall(void) {
    static BOOL done = NO;
    if (done) return;
    done = YES;

    // 先装 CoreImage 兜底：它是所有崩溃的共同终点，不依赖 UIKit
    MTInstallCIContextGuard();

    Class cls = [UIImage class];
    SEL sel = NSSelectorFromString(@"_imageWithStylePresets:tintColor:traitCollection:");
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;

    // 只有实现确实存在才换；签名不一致就放弃，宁可少个样式也不要崩
    const char *types = method_getTypeEncoding(m);
    if (!types || strstr(types, "@") == NULL) return;

    gOriginalStyleIMP = method_getImplementation(m);
    class_replaceMethod(cls, sel, (IMP)MTStylePassthrough, types);
}
