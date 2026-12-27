/* SPDX-License-Identifier: GPL-3.0-or-later
 * Syntax and API check only. The integration still requires a RetroArch build. */
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <Metal/Metal.h>
#import <CoreVideo/CoreVideo.h>
#include <stdio.h>
#include <stdlib.h>
#define VIDEO_STAT_TEXT_SIZE 1664
@protocol MetalPresentedDrawable
- (void)addPresentedHandler:(void (^)(id<MTLDrawable> drawable))block;
- (CFTimeInterval)presentedTime;
@end
#ifdef BMRA_VT
#if __IPHONE_OS_VERSION_MAX_ALLOWED < 260000
#error "Use iOS SDK 26+ for the VT probe"
#endif
#include "bm_vt.h"
#endif
#include "bm_stats.h"
