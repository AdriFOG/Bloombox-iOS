// SPDX-License-Identifier: AGPL-3.0-only
// BloomBox: Nikaido's guest-side controller effect bridge.
// This code runs inside LiveProcess, not inside an imported game's bundle.
// Never swizzle or intercept a guest's input, and never change its filesystem.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <GameController/GameController.h>
#import "../LiveContainer/LCSharedUtils.h"
#include <math.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/stat.h>

static NSDictionary<NSString *, id> *NikaidoGuestProfile = nil;
static dispatch_source_t NikaidoGuestTimer = nil;
static dispatch_source_t NikaidoGuestLightTimer = nil;
static NSUInteger NikaidoGuestTicks = 0;
static GCController *NikaidoGuestController = nil;

// No game-specific identifiers, file paths, colors, or player input in logs.
// These bounded breadcrumbs distinguish a missing host from a guest that
// survives but cannot access the DualSense.
static void NikaidoGuestLog(NSString *event) {
    NSURL *root = [LCSharedUtils appGroupPath];
    if (!root || !event) return;
    NSURL *folder = [root URLByAppendingPathComponent:@"Library/BloomBoxDiagnostics" isDirectory:YES];
    if (![NSFileManager.defaultManager createDirectoryAtURL:folder
                                withIntermediateDirectories:YES attributes:nil error:nil]) return;
    NSURL *file = [folder URLByAppendingPathComponent:@"nikaido-guest.log"];
    int fd = open(file.fileSystemRepresentation, O_CREAT | O_APPEND | O_WRONLY, 0600);
    if (fd < 0) return;
    struct stat st;
    if (fstat(fd, &st) == 0 && st.st_size > 128 * 1024) (void)ftruncate(fd, 0);
    NSString *line = [NSString stringWithFormat:@"%.3f guest=%d %@\n",
                      [NSDate date].timeIntervalSince1970, getpid(), event];
    NSData *bytes = [line dataUsingEncoding:NSUTF8StringEncoding];
    if (bytes.length) (void)write(fd, bytes.bytes, bytes.length);
    close(fd);
}

static double NikaidoGuestNumber(NSString *field, double fallback, double lower, double upper) {
    id value = NikaidoGuestProfile[field];
    if (![value isKindOfClass:NSNumber.class]) return fallback;
    double candidate = [value doubleValue];
    if (!isfinite(candidate)) return fallback;
    return fmin(upper, fmax(lower, candidate));
}

static NSString *NikaidoGuestString(NSString *field, NSString *fallback) {
    id value = NikaidoGuestProfile[field];
    return [value isKindOfClass:NSString.class] && [value length] <= 32 ? value : fallback;
}

static void NikaidoGuestRGBHue(double hue, double *red, double *green, double *blue) {
    UIColor *color = [UIColor colorWithHue:(CGFloat)(hue - floor(hue))
                               saturation:0.95 brightness:1 alpha:1];
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [color getRed:&r green:&g blue:&b alpha:&a];
    *red = r; *green = g; *blue = b;
}

static void NikaidoGuestWriteLight(GCController *controller) {
    GCDeviceLight *light = controller.light;
    if (!light) return;
    double r = NikaidoGuestNumber(@"red", 0.25, 0, 1);
    double g = NikaidoGuestNumber(@"green", 0.57, 0, 1);
    double b = NikaidoGuestNumber(@"blue", 1, 0, 1);
    double sr = NikaidoGuestNumber(@"secondaryRed", 0.98, 0, 1);
    double sg = NikaidoGuestNumber(@"secondaryGreen", 0.29, 0, 1);
    double sb = NikaidoGuestNumber(@"secondaryBlue", 0.65, 0, 1);
    double brightness = NikaidoGuestNumber(@"lightBrightness", 0.8, 0, 1);
    double speed = NikaidoGuestNumber(@"lightSpeed", 1, 0.25, 3);
    double t = [NSDate date].timeIntervalSinceReferenceDate * speed;
    double wave = 0.5 + 0.5 * sin(t * 2.2);
    NSString *style = NikaidoGuestString(@"lightStyle", @"fixed");
    if ([style isEqualToString:@"breathe"]) {
        brightness *= 0.15 + 0.85 * wave;
    } else if ([style isEqualToString:@"rainbow"]) {
        NikaidoGuestRGBHue(t / 9, &r, &g, &b);
    } else if ([style isEqualToString:@"pulse"]) {
        brightness *= 0.18 + 0.82 * pow(wave, 4);
    } else if ([style isEqualToString:@"heartbeat"]) {
        double beat = fmod(t, 2);
        brightness *= 0.12 + 0.88 * fmax(exp(-pow((beat - 0.18) * 7, 2)),
                                           0.58 * exp(-pow((beat - 0.54) * 7, 2)));
    } else if ([style isEqualToString:@"wave"] || [style isEqualToString:@"comet"]) {
        double factor = wave;
        if ([style isEqualToString:@"comet"]) {
            factor = fmod(t, 2.8) / 2.8;
            brightness *= 0.1 + 0.9 * exp(-factor * 5);
        }
        r = r * (1 - factor) + sr * factor;
        g = g * (1 - factor) + sg * factor;
        b = b * (1 - factor) + sb * factor;
    } else if ([style isEqualToString:@"aurora"]) {
        double r1,g1,b1,r2,g2,b2;
        NikaidoGuestRGBHue(0.45 + sin(t / 4) * 0.09, &r1, &g1, &b1);
        NikaidoGuestRGBHue(0.79 + sin(t / 7) * 0.09, &r2, &g2, &b2);
        r = r1 * (1 - wave) + r2 * wave;
        g = g1 * (1 - wave) + g2 * wave;
        b = b1 * (1 - wave) + b2 * wave;
    } else if ([style isEqualToString:@"fire"]) {
        r = 1; g = 0.08 + 0.49 * wave; b = 0.02 * wave;
        brightness *= 0.62 + 0.3 * (0.5 + 0.5 * sin(t * 8));
    } else if ([style isEqualToString:@"police"]) {
        BOOL red = sin(t * 3.2) >= 0;
        r = red ? 1 : 0.01; g = red ? 0.02 : 0.1; b = red ? 0.04 : 1;
    } else if ([style isEqualToString:@"sparkle"]) {
        double v = pow(fmax(0, sin(t * 5)), 12);
        r = r * (1 - v) + v;
        g = g * (1 - v) + v;
        b = b * (1 - v) + v;
    } else if ([style isEqualToString:@"sunset"]) {
        r = 1 * (1 - wave) + 0.54 * wave;
        g = 0.26 * (1 - wave) + 0.08 * wave;
        b = 0.04 * (1 - wave) + 0.65 * wave;
    }
    light.color = [[GCColor alloc] initWithRed:(float)fmin(1, fmax(0, r * brightness))
                                        green:(float)fmin(1, fmax(0, g * brightness))
                                         blue:(float)fmin(1, fmax(0, b * brightness))];
}

static void NikaidoGuestWriteTrigger(GCDualSenseAdaptiveTrigger *trigger, BOOL left) {
    NSString *side = left ? @"left" : @"right";
    NSString *style = NikaidoGuestString([side stringByAppendingString:@"TriggerStyle"], @"off");
    float strength = (float)NikaidoGuestNumber([side stringByAppendingString:@"Strength"], 0.45, 0, 1);
    float start = (float)NikaidoGuestNumber([side stringByAppendingString:@"Start"], 0.25, 0.05, 0.65);
    // A profile with an off trigger must not override the guest's own effect.
    if ([style isEqualToString:@"off"] || strength <= 0) return;
    if ([style isEqualToString:@"weapon"]) {
        [trigger setModeWeaponWithStartPosition:start endPosition:0.84 resistiveStrength:strength];
    } else if ([style isEqualToString:@"sniper"]) {
        [trigger setModeWeaponWithStartPosition:0.58 endPosition:0.92 resistiveStrength:strength];
    } else if ([style isEqualToString:@"vibration"] ||
               [style isEqualToString:@"recoil"] || [style isEqualToString:@"rapid"]) {
        float freq = [style isEqualToString:@"vibration"] ? 0.22 :
                     [style isEqualToString:@"recoil"] ? 0.62 : 0.88;
        [trigger setModeVibrationWithStartPosition:start amplitude:strength frequency:freq];
    } else if ([style isEqualToString:@"bow"] || [style isEqualToString:@"ramp"]) {
        if (@available(iOS 15.4, *)) {
            [trigger setModeSlopeFeedbackWithStartPosition:start
                                               endPosition:([style isEqualToString:@"bow"] ? 0.96 : 0.9)
                                             startStrength:([style isEqualToString:@"bow"] ? strength * 0.2 : 0)
                                               endStrength:strength];
        } else {
            [trigger setModeFeedbackWithStartPosition:start resistiveStrength:strength];
        }
    } else {
        float effective = [style isEqualToString:@"soft"] ? strength * 0.35 :
                          [style isEqualToString:@"heavy"] ? fminf(1, strength * 1.25f) : strength;
        [trigger setModeFeedbackWithStartPosition:start resistiveStrength:effective];
    }
}

static void NikaidoGuestTick(void) {
    if (!NikaidoGuestProfile) return;
    ++NikaidoGuestTicks;
    NSArray<GCController *> *connected = GCController.controllers;
    GCController *preferred = nil;
    for (GCController *candidate in connected) {
        if ([candidate.extendedGamepad isKindOfClass:GCDualSenseGamepad.class]) {
            preferred = candidate; break;
        }
    }
    if (preferred != NikaidoGuestController) {
        NikaidoGuestController = preferred;
        NikaidoGuestLog(preferred ? @"controller.available" : @"controller.unavailable");
    }
    if (preferred) {
        // The foreground game may monopolize its main queue while rendering.
        // Fixed colors only need periodic reassertion; animated effects are
        // deliberately handled by an independent serial queue below.
        NSString *style = NikaidoGuestString(@"lightStyle", @"fixed");
        if ([style isEqualToString:@"fixed"] && NikaidoGuestTicks % 3 == 0)
            NikaidoGuestWriteLight(preferred);
        if (NikaidoGuestTicks % 3 == 0) {
            GCDualSenseGamepad *pad = (GCDualSenseGamepad *)preferred.extendedGamepad;
            NikaidoGuestWriteTrigger(pad.leftTrigger, YES);
            NikaidoGuestWriteTrigger(pad.rightTrigger, NO);
        }
    }
    if (NikaidoGuestTicks % 30 == 0) {
        NikaidoGuestLog(preferred ? @"heartbeat.dualsense" : @"heartbeat.no_controller");
    }
}

// A guest gets only the user's selected effect profile, no credentials or
// profile store. The bridge never claims to remap input for the guest.
void BloomBoxNikaidoGuestStart(NSDictionary *profile) {
    if (![profile isKindOfClass:NSDictionary.class] || profile.count < 2 ||
        NikaidoGuestTimer) return;
    NikaidoGuestProfile = [profile copy];
    NikaidoGuestLog(@"agent.started");
    NSString *style = NikaidoGuestString(@"lightStyle", @"fixed");
    NSSet<NSString *> *allowed = [NSSet setWithArray:@[
        @"fixed", @"breathe", @"rainbow", @"pulse", @"heartbeat", @"wave",
        @"comet", @"aurora", @"fire", @"police", @"sparkle", @"sunset"
    ]];
    if (![allowed containsObject:style]) style = @"fixed";
    NikaidoGuestLog([@"profile.lightStyle." stringByAppendingString:style]);
    dispatch_queue_t queue = dispatch_get_main_queue();
    NikaidoGuestTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
    dispatch_source_set_timer(NikaidoGuestTimer,
                              dispatch_time(DISPATCH_TIME_NOW, 0),
                              200 * NSEC_PER_MSEC, 40 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(NikaidoGuestTimer, ^{
        NikaidoGuestTick();
    });
    dispatch_resume(NikaidoGuestTimer);

    // The main-queue heartbeat maintains the already-working adaptive triggers.
    // Give animated LEDs their own serial queue: game UI, touches, scene focus,
    // and a busy main thread must not freeze the selected lighting pattern.
    if (![style isEqualToString:@"fixed"]) {
        dispatch_queue_t lightQueue =
            dispatch_queue_create("com.bloombox.nikaido.guest-leds", DISPATCH_QUEUE_SERIAL);
        NikaidoGuestLightTimer =
            dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, lightQueue);
        dispatch_source_set_timer(NikaidoGuestLightTimer,
                                  dispatch_time(DISPATCH_TIME_NOW, 0),
                                  120 * NSEC_PER_MSEC, 30 * NSEC_PER_MSEC);
        __block NSUInteger animationTicks = 0;
        __block BOOL didFindLight = NO;
        dispatch_source_set_event_handler(NikaidoGuestLightTimer, ^{
            ++animationTicks;
            GCController *preferred = nil;
            for (GCController *candidate in GCController.controllers) {
                if ([candidate.extendedGamepad isKindOfClass:GCDualSenseGamepad.class]) {
                    preferred = candidate;
                    break;
                }
            }
            if (preferred.light) {
                NikaidoGuestWriteLight(preferred);
                if (!didFindLight) {
                    didFindLight = YES;
                    NikaidoGuestLog(@"light.animation.started");
                }
                if (animationTicks % 50 == 0) NikaidoGuestLog(@"light.animation.heartbeat");
            } else if (didFindLight) {
                didFindLight = NO;
                NikaidoGuestLog(@"light.animation.lost-controller");
            } else if (animationTicks == 50) {
                NikaidoGuestLog(@"light.animation.no-controller");
            }
        });
        dispatch_resume(NikaidoGuestLightTimer);
    }
}
