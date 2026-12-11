#import "MTHaptic.h"
#import <UIKit/UIKit.h>
#if __has_include(<CoreHaptics/CoreHaptics.h>)
#import <CoreHaptics/CoreHaptics.h>
#define MT_HAS_CORE_HAPTICS 1
#else
#define MT_HAS_CORE_HAPTICS 0
#endif

// 自定义强度只能走 CoreHaptics：UIImpactFeedbackGenerator 的 Light/Medium/Heavy 是三档固定值，
// 没法调“大小”。iPhone 8 有 Taptic Engine，CHHapticEngine 可用。
#if MT_HAS_CORE_HAPTICS
static CHHapticEngine *gEngine = nil;
static BOOL gEngineBroken = NO;
#endif

static float MTHapticValue(NSString *key, float def) {
    NSNumber *n = [[NSUserDefaults standardUserDefaults] objectForKey:key];
    return n ? [n floatValue] : def;
}

static void MTHapticPlay(float intensity, float sharpness, float duration) {
    if (intensity <= 0.01) return;
    intensity = MAX(0.0f, MIN(1.0f, intensity));
#if MT_HAS_CORE_HAPTICS
    if (@available(iOS 13.0, *)) {
        if (!gEngineBroken && CHHapticEngine.capabilitiesForHardware.supportsHaptics) {
            if (!gEngine) {
                NSError *e = nil;
                gEngine = [[CHHapticEngine alloc] initAndReturnError:&e];
                if (e || !gEngine) { gEngineBroken = YES; }
                else {
                    gEngine.playsHapticsOnly = YES;
                    __weak CHHapticEngine *we = gEngine;
                    gEngine.stoppedHandler = ^(CHHapticEngineStoppedReason reason) { (void)we; };
                    gEngine.resetHandler = ^{ [gEngine startAndReturnError:NULL]; };
                }
            }
            if (gEngine && !gEngineBroken) {
                NSError *e = nil;
                if (![gEngine startAndReturnError:&e] || !e) {
                    CHHapticEventParameter *pi = [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticIntensity value:intensity];
                    CHHapticEventParameter *ps = [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticSharpness value:sharpness];
                    CHHapticEvent *ev = [[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticContinuous
                                                                       parameters:@[pi, ps]
                                                                      relativeTime:0
                                                                        duration:MAX(0.03f, duration)];
                    CHHapticPattern *pat = [[CHHapticPattern alloc] initWithEvents:@[ev] parameters:@[] error:NULL];
                    if (pat) {
                        id<CHHapticPatternPlayer> pl = [gEngine createPlayerWithPattern:pat error:NULL];
                        if (pl) { [pl startAtTime:0 error:NULL]; return; }
                    }
                }
            }
        }
    }
#endif
    // 兜底：三档固定强度，按自定义值就近映射，至少不会没反应
    UIImpactFeedbackStyle st = intensity >= 0.75 ? UIImpactFeedbackStyleHeavy
                              : (intensity >= 0.4 ? UIImpactFeedbackStyleMedium : UIImpactFeedbackStyleLight);
    UIImpactFeedbackGenerator *g = [[UIImpactFeedbackGenerator alloc] initWithStyle:st];
    [g prepare];
    [g impactOccurred];
}

void MTHapticLongPress(void) {
    float v = MTHapticValue(@"mt_haptic_long", 0.6f);
    MTHapticPlay(v, 0.55f, 0.10f);
}

void MTHapticTick(void) {
    float v = MTHapticValue(@"mt_haptic_long", 0.6f);
    if (v <= 0.01) return;
    MTHapticPlay(MIN(0.45f, v * 0.55f), 0.7f, 0.04f);
}
