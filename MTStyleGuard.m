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


#pragma mark - 兜底：让所有 CIContext 走软件渲染

// 只要 CoreImage 在某个设备上建不出 GL 上下文，任何一方的 CIContext（IconServices、
// CoreUI、UIGraphicsImageRenderer、我们自己的滤镜）都会在 CI::GLContext 里空指针。
// 这里把 -[CIContext initWithOptions:] 统一塞上 kCIContextUseSoftwareRenderer，
// 让它们全部落到 CPU 实现上，绕开 GL 那条路。

static IMP gOriginalCIContextInit = NULL;

static id MTCIContextInitWithOptions(id self, SEL _cmd, NSDictionary *options) {
    NSMutableDictionary *opts = [options isKindOfClass:[NSDictionary class]]
        ? [options mutableCopy] : [NSMutableDictionary dictionary];
    opts[@"kCIContextUseSoftwareRenderer"] = @YES;
    typedef id (*InitFn)(id, SEL, NSDictionary *);
    return ((InitFn)gOriginalCIContextInit)(self, _cmd, opts);
}

static void MTInstallCIContextGuard(void) {
    static BOOL done = NO;
    if (done) return;
    done = YES;
    Class ci = NSClassFromString(@"CIContext");
    if (!ci) { dlopen("/System/Library/Frameworks/CoreImage.framework/CoreImage", RTLD_LAZY); ci = NSClassFromString(@"CIContext"); }
    if (!ci) return;
    SEL sel = NSSelectorFromString(@"initWithOptions:");
    Method m = class_getInstanceMethod(ci, sel);
    if (!m) return;
    gOriginalCIContextInit = method_getImplementation(m);
    class_replaceMethod(ci, sel, (IMP)MTCIContextInitWithOptions, method_getTypeEncoding(m));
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
