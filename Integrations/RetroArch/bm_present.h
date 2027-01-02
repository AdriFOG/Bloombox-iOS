/* SPDX-License-Identifier: GPL-3.0-or-later
 * BloomMetal for RetroArch. One ledger per uninterrupted statistics session.
 * The caller serializes submit, resolve and read. Times are host seconds. */
#ifndef BM_PRESENT_H
#define BM_PRESENT_H
#include <stdint.h>
#include <stdbool.h>
#include <math.h>
#include <string.h>

typedef enum { BM_NATIVE, BM_REPEAT, BM_GENERATED } bm_kind;
typedef enum { BM_PENDING, BM_SHOWN, BM_DROPPED, BM_UNKNOWN } bm_result;
typedef struct {
   uint64_t serial;
   double submitted, at;
   bm_kind kind;
   bm_result status;
} bm_entry;

#define BM_CAPACITY 512
typedef struct {
   bm_entry slots[BM_CAPACITY];
   uint64_t serial;
   double start, invalid_until;
} bm_meter;

typedef struct {
   unsigned native, repeated, generated, total, dropped, unknown;
   double interval_ms, submit_ms;
} bm_stats;

typedef struct {
   bool valid;
   uint64_t frame;
   uint32_t pixels;
} bm_source;

static inline bm_kind bm_classify(bm_source *s, bool supplied, bool replay,
                                   uint64_t frame, uint32_t pixels)
{
   if (!supplied || replay || (s->valid &&
         (s->frame == frame || (pixels && pixels == s->pixels))))
      return BM_REPEAT;
   s->valid = true;
   s->frame = frame;
   s->pixels = pixels;
   return BM_NATIVE;
}

static inline uint64_t bm_submit(bm_meter *m, bm_kind kind, double t)
{
   uint64_t id = ++m->serial;
   bm_entry *e = &m->slots[id % BM_CAPACITY];
   if (e->serial && (e->status == BM_PENDING || e->at >= t - 1.1))
      m->invalid_until = t + 1.1;
   *e = (bm_entry){id, t, 0, kind, BM_PENDING};
   return id;
}

static inline void bm_present(bm_meter *m, uint64_t id, double at, double received)
{
   unsigned i;
   bm_entry *e = &m->slots[id % BM_CAPACITY];
   if (!id || id != e->serial || e->status != BM_PENDING ||
       !isfinite(received) || received < e->submitted)
      return;
   e->at = received;
   e->status = BM_UNKNOWN;
   if (received - e->submitted > 1.5)
      return;
   if (at == 0) { e->status = BM_DROPPED; return; }
   if (!isfinite(at) || at < e->submitted || at > received)
      return;
   for (i = 0; i < BM_CAPACITY; ++i)
      if (m->slots[i].status == BM_SHOWN && m->slots[i].at == at)
         return;
   e->at = at;
   e->status = BM_SHOWN;
}

/* Missing drawable is not a callback. Distinguish it from a confirmed drop. */
static inline bool bm_read(bm_meter *m, double now, bm_stats *out)
{
   unsigned i;
   double last = 0, first = now, delay = 0;
   const double end = now - 0.1, begin = end - 1.0;
   memset(out, 0, sizeof(*out));
   if (!isfinite(now) || now < m->invalid_until || begin < m->start)
      return false;
   for (i = 0; i < BM_CAPACITY; ++i)
   {
      bm_entry *e = &m->slots[i];
      if (!e->serial) continue;
      if (e->status == BM_PENDING && now - e->submitted > 1.5)
      {
         e->status = BM_UNKNOWN;
         e->at = e->submitted + 1.5;
      }
      if (e->at < begin || e->at >= end) continue;
      if (e->status == BM_UNKNOWN) { out->unknown++; continue; }
      if (e->status == BM_DROPPED) { out->dropped++; continue; }
      if (e->status != BM_SHOWN) continue;
      if (e->kind == BM_NATIVE) out->native++;
      else if (e->kind == BM_REPEAT) out->repeated++;
      else out->generated++;
      out->total++;
      if (e->at < first) first = e->at;
      if (e->at > last) last = e->at;
      delay += e->at - e->submitted;
   }
   if (out->total > 1)
      out->interval_ms = 1000 * (last - first) / (out->total - 1);
   if (out->total) out->submit_ms = 1000 * delay / out->total;
   return true;
}
#endif
