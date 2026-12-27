/* SPDX-License-Identifier: GPL-3.0-or-later
 * Included once, in metal.m under ARC. Render thread owns source and label.
 * Only the meter is shared with Metal callbacks. */
#include "bm_present.h"
@interface BMRAStats : NSObject {
@public
#ifdef BMRA_VT
   bool requestVT, submittedVT, bypassVT;
   id probe;
#endif
   bm_source source;
   bm_kind kind;
   unsigned width, height;
   double updated;
   bm_meter meter;
   char label[192];
}
@end
@implementation BMRAStats
@end

#ifdef BMRA_VT
static void bmra_cancel(BMRAStats *session)
{
   if (!session || !session->requestVT) return;
   session->requestVT = false;
   session->bypassVT = true;
   if (@available(iOS 26.0, *))
      ((BMVTProbe *)session->probe).cancelled = YES;
   session->probe = nil;
}
#endif

static void bmra_attach(BMRAStats *session, id<MetalPresentedDrawable> drawable)
{
   uint64_t ticket;
   @synchronized(session)
   {
      ticket = bm_submit(&session->meter, session->kind, CACurrentMediaTime());
   }
   /* A copied block holds only its session and ticket, never the context,
    * drawable, core frame, command buffer, or a mutable video_info pointer. */
   [drawable addPresentedHandler:^(id<MTLDrawable> _Nonnull shown) {
      double timestamp = [(id<MetalPresentedDrawable>)shown presentedTime];
      double received = CACurrentMediaTime();
      @synchronized(session)
      {
         bm_present(&session->meter, ticket, timestamp, received);
      }
   }];
}

static void bmra_label(BMRAStats *session, char *text, size_t capacity,
      const char *original, size_t length)
{
   double now = CACurrentMediaTime();
   if (!session->label[0] || now - session->updated >= 0.5)
   {
      bm_stats stats;
      bool valid;
      @synchronized(session)
      {
         valid = bm_read(&session->meter, now, &stats);
      }
      if (!valid || !stats.total)
         snprintf(session->label, sizeof(session->label),
               "BloomMetal FPS --  D %u  ? %u\n", stats.dropped, stats.unknown);
      else
         snprintf(session->label, sizeof(session->label),
               "BloomMetal FPS  N %u  R %u  G %u  Total %u\n"
               "D %u  ? %u  Submit->display %.1f ms\n",
               stats.native, stats.repeated, stats.generated, stats.total,
               stats.dropped, stats.unknown, stats.submit_ms);
#ifdef BMRA_VT
      if (session->bypassVT)
         snprintf(session->label + strlen(session->label), sizeof(session->label) - strlen(session->label), "VT bypass\n");
      else if (session->requestVT)
      {
         NSString *status = @"unavailable";
         if (@available(iOS 26.0, *))
            status = ((BMVTProbe *)session->probe).report ?: @"sampling";
         size_t used = strlen(session->label);
         snprintf(session->label + used, sizeof(session->label) - used, "VT %s\n", status.UTF8String);
      }
#endif
      session->updated = now;
   }
   snprintf(text, capacity, "%s%.*s", session->label,
         (int)(length < VIDEO_STAT_TEXT_SIZE ? length : VIDEO_STAT_TEXT_SIZE - 1),
         original ? original : "");
}
