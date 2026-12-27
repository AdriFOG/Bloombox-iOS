/* SPDX-License-Identifier: GPL-3.0-or-later
 * Optional iOS 26+ diagnostic. No Metal texture, emulation callback or
 * drawable crosses this boundary. Never use completion as an FPS signal. */
#import <VideoToolbox/VideoToolbox.h>
#import <CoreMedia/CoreMedia.h>
#import <dispatch/dispatch.h>
#include "bm_color.h"

static bool bmvt_power_ok(void)
{
   NSProcessInfo *p = [NSProcessInfo processInfo];
   return !p.lowPowerModeEnabled && p.thermalState == NSProcessInfoThermalStateNominal;
}

static dispatch_semaphore_t bmvt_slot(void)
{
   static dispatch_once_t once;
   static dispatch_semaphore_t slot;
   dispatch_once(&once, ^{ slot = dispatch_semaphore_create(1); });
   return slot;
}

static CVPixelBufferPoolRef bmvt_pool(NSDictionary *requirements,
      unsigned w, unsigned h, OSType format)
{
   CFDictionaryRef resolved = NULL;
   CVPixelBufferPoolRef result = NULL;
   if (!requirements) return NULL;
   NSDictionary *spec = @{
      (__bridge NSString *)kCVPixelBufferWidthKey: @(w),
      (__bridge NSString *)kCVPixelBufferHeightKey: @(h),
      (__bridge NSString *)kCVPixelBufferPixelFormatTypeKey: @(format),
      (__bridge NSString *)kCVPixelBufferIOSurfacePropertiesKey: @{}
   };
   if (CVPixelBufferCreateResolvedAttributesDictionary(NULL,
         (__bridge CFArrayRef)@[requirements, spec], &resolved) != kCVReturnSuccess || !resolved)
      return NULL;
   CVPixelBufferPoolCreate(NULL, NULL, resolved, &result);
   CFRelease(resolved);
   return result;
}

static CVPixelBufferRef bmvt_get(CVPixelBufferPoolRef pool,
      unsigned width, unsigned height, OSType format)
{
   CVPixelBufferRef pb = NULL;
   NSDictionary *limit = @{(__bridge NSString *)kCVPixelBufferPoolAllocationThresholdKey: @3};
   if (!pool || CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(NULL, pool,
         (__bridge CFDictionaryRef)limit, &pb) != kCVReturnSuccess || !pb)
      return NULL;
   if (CVPixelBufferGetWidth(pb) != width || CVPixelBufferGetHeight(pb) != height ||
       CVPixelBufferGetPixelFormatType(pb) != format ||
       CVPixelBufferGetPlaneCount(pb) != (format == kCVPixelFormatType_32BGRA ? 0 : 2))
   {
      CFRelease(pb);
      return NULL;
   }
   CVBufferSetAttachment(pb, kCVImageBufferColorPrimariesKey,
         kCVImageBufferColorPrimaries_ITU_R_709_2, kCVAttachmentMode_ShouldPropagate);
   CVBufferSetAttachment(pb, kCVImageBufferTransferFunctionKey,
         kCVImageBufferTransferFunction_ITU_R_709_2, kCVAttachmentMode_ShouldPropagate);
   if (format != kCVPixelFormatType_32BGRA)
      CVBufferSetAttachment(pb, kCVImageBufferYCbCrMatrixKey,
            kCVImageBufferYCbCrMatrix_ITU_R_709_2, kCVAttachmentMode_ShouldPropagate);
   return pb;
}

static bool bmvt_fill(CVPixelBufferRef pb, NSData *pixels, unsigned bytes)
{
   unsigned w = (unsigned)CVPixelBufferGetWidth(pb);
   unsigned h = (unsigned)CVPixelBufferGetHeight(pb);
   OSType format = CVPixelBufferGetPixelFormatType(pb);
   bool ok = false;
   if (pixels.length != w*h*bytes || CVPixelBufferLockBaseAddress(pb, 0) != kCVReturnSuccess)
      return false;
   if (format == kCVPixelFormatType_32BGRA)
   {
      void *dst = CVPixelBufferGetBaseAddress(pb);
      size_t stride = CVPixelBufferGetBytesPerRow(pb);
      if (dst && stride >= w*4)
      {
         bm_bgra(dst, pixels.bytes, w, h, bytes, stride);
         ok = true;
      }
   }
   else
   {
      void *y = CVPixelBufferGetBaseAddressOfPlane(pb, 0);
      void *uv = CVPixelBufferGetBaseAddressOfPlane(pb, 1);
      size_t ys = CVPixelBufferGetBytesPerRowOfPlane(pb, 0);
      size_t cs = CVPixelBufferGetBytesPerRowOfPlane(pb, 1);
      if (y && uv && ys >= w && cs >= w && !(w%2) && !(h%2) &&
            CVPixelBufferGetHeightOfPlane(pb, 0) >= h &&
            CVPixelBufferGetHeightOfPlane(pb, 1) >= h/2)
      {
         uint8_t *tmp = malloc(w*h*4);
         if (tmp)
         {
            bm_bgra(tmp, pixels.bytes, w, h, bytes, w*4);
            bm_nv12(tmp, w, h, y, ys, uv, cs,
                  format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange);
            free(tmp);
            ok = true;
         }
      }
   }
   return CVPixelBufferUnlockBaseAddress(pb, 0) == kCVReturnSuccess && ok;
}

API_AVAILABLE(ios(26.0))
@interface BMVTProbe : NSObject {
   unsigned width, height, bpp, count;
   NSData *raw[3];
   double times[3], cold, setup;
   OSType chosen;
   VTFrameProcessor *processor;
   VTFrameProcessorFrame *input[3], *output[2];
}
@property(atomic, copy) NSString *report;
@property(atomic) BOOL cancelled;
- (void)take:(const void *)frame width:(unsigned)w height:(unsigned)h
       pitch:(unsigned)pitch bytes:(unsigned)bytes;
@end

@implementation BMVTProbe
- (void)finish:(NSString *)status
{
   [processor endSession];
   processor = nil;
   for (unsigned i = 0; i < 3; ++i) { raw[i] = nil; input[i] = nil; }
   output[0] = output[1] = nil;
   self.report = status;
   dispatch_semaphore_signal(bmvt_slot());
}

- (BOOL)prepare
{
   if (![VTLowLatencyFrameInterpolationConfiguration isSupported]) return NO;
#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 270000
   if (@available(iOS 27.0, *))
   {
      NSInteger d = [VTLowLatencyFrameInterpolationConfiguration maximumDimensionForSpatialScaleFactor:1];
      NSInteger pixels = [VTLowLatencyFrameInterpolationConfiguration maximumPixelCountForSpatialScaleFactor:1];
      if (d <= 0 || pixels <= 0 || width > d || height > d || width*height > pixels) return NO;
   }
#endif
   VTLowLatencyFrameInterpolationConfiguration *config =
      [[VTLowLatencyFrameInterpolationConfiguration alloc] initWithFrameWidth:width
         frameHeight:height numberOfInterpolatedFrames:1];
   if (!config) return NO;
   const OSType choices[] = { kCVPixelFormatType_32BGRA,
      kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
      kCVPixelFormatType_420YpCbCr8BiPlanarFullRange };
   BOOL ready = NO;
   for (unsigned j = 0; j < 3 && !ready; ++j)
   {
      OSType format = choices[j];
      if (![config.frameSupportedPixelFormats containsObject:@(format)] ||
            (j && ((width | height) & 1))) continue;
      CVPixelBufferPoolRef src = bmvt_pool(config.sourcePixelBufferAttributes, width, height, format);
      CVPixelBufferPoolRef dst = bmvt_pool(config.destinationPixelBufferAttributes, width, height, format);
      ready = src && dst;
      for (unsigned i = 0; i < 5 && ready; ++i)
      {
         bool source = i < 3;
         double pts = source ? times[i] : (times[i-3] + times[i-2])*0.5;
         CVPixelBufferRef pb = bmvt_get(source ? src : dst, width, height, format);
         if (!pb) { ready = NO; break; }
         VTFrameProcessorFrame *wrapper = nil;
         if (!source || bmvt_fill(pb, raw[i], bpp))
            wrapper = [[VTFrameProcessorFrame alloc] initWithBuffer:pb
                  presentationTimeStamp:CMTimeMakeWithSeconds(pts, 1000000)];
         CFRelease(pb); /* VTFrameProcessorFrame retains its buffer. */
         if (source) input[i] = wrapper;
         else output[i-3] = wrapper;
         ready = wrapper != nil;
      }
      if (ready) chosen = format;
      if (src) CFRelease(src);
      if (dst) CFRelease(dst);
   }
   if (!ready || self.cancelled || !bmvt_power_ok()) return NO;
   VTFrameProcessor *p = [VTFrameProcessor new];
   NSError *error = nil;
   if (![p startSessionWithConfiguration:config error:&error]) return NO;
   processor = p;
   return YES;
}

- (void)processPair:(unsigned)i
{
   if (self.cancelled || !bmvt_power_ok()) { [self finish:@"cancelled"]; return; }
   VTLowLatencyFrameInterpolationParameters *params =
      [[VTLowLatencyFrameInterpolationParameters alloc] initWithSourceFrame:input[i+1]
         previousFrame:input[i] interpolationPhase:@[@0.5f] destinationFrames:@[output[i]]];
   if (!params) { [self finish:@"parameters unavailable"]; return; }
   double start = CACurrentMediaTime();
   [processor processWithParameters:params completionHandler:
      ^(id<VTFrameProcessorParameters> completed, NSError *error) {
         double ms = 1000 * (CACurrentMediaTime() - start);
         /* Never end a session from within its completion handler. */
         dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            if (error || !completed || self.cancelled)
               [self finish:@"failed/cancelled"];
            else if (!i)
            {
               self->cold = ms;
               [self processPair:1];
            }
            else
            {
               const char *name = self->chosen == kCVPixelFormatType_32BGRA ? "BGRA" :
                     (self->chosen == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange ? "420v" : "420f");
               [self finish:[NSString stringWithFormat:@"offscreen %s init %.1f / %.1f / %.1f ms",
                     name, self->setup, self->cold, ms]];
            }
         });
      }];
}

- (void)take:(const void *)frame width:(unsigned)w height:(unsigned)h
       pitch:(unsigned)pitch bytes:(unsigned)bytes
{
   if (count == 3 || self.cancelled) return;
   double now = CACurrentMediaTime();
   if (!frame || !bm_valid_image(w, h, pitch, bytes) || !bmvt_power_ok() ||
       (count && (w != width || h != height || bpp != bytes || !bm_pair_ok(times[count-1], now))))
   {
      self.cancelled = YES;
      for (unsigned i = 0; i < 3; ++i) raw[i] = nil;
      self.report = @"invalid input or budget";
      return;
   }
   width = w;
   height = h;
   bpp = bytes;
   size_t row = w*bytes;
   uint8_t *copy = malloc(row*h);
   if (!copy)
   {
      for (unsigned i = 0; i < 3; ++i) raw[i] = nil;
      self.cancelled = YES;
      self.report = @"allocation failed";
      return;
   }
   for (unsigned y = 0; y < h; ++y)
      memcpy(copy + y*row, (const uint8_t *)frame + y*(size_t)pitch, row);
   raw[count] = [NSData dataWithBytesNoCopy:copy length:row*h freeWhenDone:YES];
   times[count++] = now;
   if (count != 3) return;
   if (dispatch_semaphore_wait(bmvt_slot(), DISPATCH_TIME_NOW))
   {
      for (unsigned i = 0; i < 3; ++i) raw[i] = nil;
      self.report = @"busy";
      return;
   }
   self.report = @"preparing";
   dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
      @autoreleasepool {
         double start = CACurrentMediaTime();
         if (!self.cancelled && bmvt_power_ok() && [self prepare])
         {
            self->setup = 1000 * (CACurrentMediaTime() - start);
            [self processPair:0];
         }
         else
            [self finish:@"unavailable"];
      }
   });
}
@end
