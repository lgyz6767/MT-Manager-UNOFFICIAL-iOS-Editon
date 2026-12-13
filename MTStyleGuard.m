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

static IMP gOriginalStyleIMP = NULL;

static UIImage *MTStylePassthrough(id self, SEL _cmd, id presets, UIColor *tint, id trait) {
    // 直接返回原图：跳过 CUICatalog 的样式渲染（也就是跳过 CoreImage）
    return (UIImage *)self;
}

__attribute__((constructor)) static void MTStyleGuardInstall(void) {
    static BOOL done = NO;
    if (done) return;
    done = YES;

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