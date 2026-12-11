#import "LGLiquidAssAdapter.h"
#import "MTJBPath.h"
#import "MTExtV2.h"
#import <dlfcn.h>
#import <objc/runtime.h>

static const void *kMTGlassKey = &kMTGlassKey;

typedef void (*LGInjectFn)(UIView *, const void *, UIEdgeInsets, CGFloat, NSString *, NSString *);
typedef void (*LGResyncFn)(UIView *, const void *);
typedef void (*LGRemoveFn)(UIView *, const void *);

// 编译期存根：运行时实际是 liquidass 的 LGLiveBackdropView
@interface LGLiveBackdropViewStub : UIView
- (instancetype)initWithFrame:(CGRect)frame groupName:(NSString *)groupName filterType:(NSString *)filterType;
- (void)applyFilters;
@end
@implementation LGLiveBackdropViewStub
- (instancetype)initWithFrame:(CGRect)frame groupName:(NSString *)groupName filterType:(NSString *)filterType {
    return [super initWithFrame:frame];
}
- (void)applyFilters {}
@end

static void *sHandle = NULL;
static LGInjectFn sInject = NULL;
static LGResyncFn sResync = NULL;
static LGRemoveFn sRemove = NULL;
static BOOL sResolved = NO;

@implementation LGLiquidAssAdapter

+ (void)resolveSymbols {
    if (sResolved) return;
    sResolved = YES;
    if (!sHandle) {
        NSMutableArray *cands = [NSMutableArray array];
        [cands addObject:MTJBPath(@"Library/MobileSubstrate/DynamicLibraries/liquidass.dylib")];
        [cands addObject:@"/usr/lib/liquidass.dylib"];
        // 出厂扩展「液态玻璃引擎」把 liquidass.dylib 装在扩展目录里
        NSString *extDir = [[MTExtV2Store rootPath] stringByAppendingPathComponent:@"com.lgyz.mt.ext.liquidass"];
        [cands addObject:[extDir stringByAppendingPathComponent:@"liquidass.dylib"]];
        [cands addObject:[[[NSBundle mainBundle] bundlePath] stringByAppendingPathComponent:@"MTExtensions/liquidass.dylib"]];
        for (NSString *c in cands) {
            if (![[NSFileManager defaultManager] fileExistsAtPath:c]) continue;
            sHandle = dlopen(c.UTF8String, RTLD_LAZY | RTLD_GLOBAL);
            if (sHandle) break;
        }
    }
    if (sHandle) {
        sInject  = (LGInjectFn)dlsym(sHandle, "LGInjectGlassIntoMaterialGroupType");
        sResync = (LGResyncFn)dlsym(sHandle, "LGResyncGlassGeometry");
        sRemove = (LGRemoveFn)dlsym(sHandle, "LGRemoveGlassFromMaterial");
    }
}

+ (BOOL)available {
    // iOS16+ 上 liquidass 会创建 CoreImage GL 上下文（CI::GLContext），实测导致爆栈闪退 → 强制降级为系统毛玻璃
    if ([NSProcessInfo processInfo].operatingSystemVersion.majorVersion >= 16) return NO;
    [self resolveSymbols];
    if (sInject) return YES;
    return NSClassFromString(@"LGLiveBackdropView") != nil;
}

+ (void)injectGlassIntoMaterial:(UIView *)material
                        outset:(UIEdgeInsets)outset
                  cornerRadius:(CGFloat)radius
                         group:(NSString *)group
                        filter:(NSString *)filter {
    if (!material) return;
    [self resolveSymbols];
    if (sInject) {
        sInject(material, kMTGlassKey, outset, radius, group, filter);
        return;
    }
    // 回退：手动创建 LGLiveBackdropView（liquidass 已注入进程时类已注册）
    Class cls = NSClassFromString(@"LGLiveBackdropView");
    if (!cls) return;
    LGLiveBackdropViewStub *glass =
        [[(id)cls alloc] initWithFrame:CGRectZero groupName:group filterType:filter];
    objc_setAssociatedObject(material, kMTGlassKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    glass.frame = UIEdgeInsetsInsetRect(material.bounds, outset);
    if ([glass respondsToSelector:@selector(applyFilters)]) [glass applyFilters];
    glass.userInteractionEnabled = NO;
    [material addSubview:glass];
}

+ (void)resyncGlassForMaterial:(UIView *)material {
    if (!material) return;
    [self resolveSymbols];
    if (sResync) { sResync(material, kMTGlassKey); return; }
    LGLiveBackdropViewStub *glass = objc_getAssociatedObject(material, kMTGlassKey);
    if (glass) glass.frame = material.bounds;
}

+ (void)removeGlassFromMaterial:(UIView *)material {
    if (!material) return;
    [self resolveSymbols];
    if (sRemove) { sRemove(material, kMTGlassKey); return; }
    id glass = objc_getAssociatedObject(material, kMTGlassKey);
    if (glass) [glass removeFromSuperview];
    objc_setAssociatedObject(material, kMTGlassKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@end
