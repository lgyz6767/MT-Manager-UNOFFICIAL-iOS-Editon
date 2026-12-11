#ifndef AB_SUBSTRATE_STUB_H
#define AB_SUBSTRATE_STUB_H
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#ifdef __cplusplus
extern "C" {
#endif
void MSHookMessageEx(Class cls, SEL sel, IMP imp, IMP *result);
void MSHookFunction(void *symbol, void *replace, void **result);
#ifdef __cplusplus
}
#endif
#endif
