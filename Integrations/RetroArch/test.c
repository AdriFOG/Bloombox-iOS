/* SPDX-License-Identifier: GPL-3.0-or-later */
#include "bm_present.h"
#include <assert.h>
#include <stdio.h>

static void cadence(unsigned hz, bm_kind secondary, bool drop)
{
   bm_meter m = {0};
   bm_stats s;
   unsigned i;
   for (i = 0; i < hz; i++)
   {
      double t = (i + 0.5) / hz;
      uint64_t id = bm_submit(&m, i & 1 ? secondary : BM_NATIVE, t - 0.002);
      bm_present(&m, id, (drop && (i & 1)) ? 0 : t, t + 0.001);
      bm_present(&m, id, t, t + 0.002); /* duplicate or late success */
   }
   assert(!bm_read(&m, 0.95, &s));
   assert(bm_read(&m, 1.1, &s));
   assert(s.native == hz/2);
   assert(s.total == (drop ? hz/2 : hz));
   assert(s.generated == (!drop && secondary == BM_GENERATED ? hz/2 : 0));
   assert(s.repeated == (!drop && secondary == BM_REPEAT ? hz/2 : 0));
   assert(s.dropped == (drop ? hz/2 : 0) && s.unknown == 0);
   assert(fabs(s.submit_ms - 2) < 1e-6);
   assert(fabs(s.interval_ms - 1000.0/s.total) < 1e-6);
}

int main(void)
{
   bm_source src = {0};
   bm_meter a = {0}, b = {0};
   bm_stats s;
   uint64_t first, second, lost, fresh;
   unsigned i;
   assert(bm_classify(&src,true,false,0,0) == BM_NATIVE);
   assert(bm_classify(&src,false,false,0,0) == BM_REPEAT);
   assert(bm_classify(&src,true,false,0,0) == BM_REPEAT);
   assert(bm_classify(&src,true,true,1,0) == BM_REPEAT);
   assert(bm_classify(&src,true,false,2,42) == BM_NATIVE);
   assert(bm_classify(&src,true,false,3,42) == BM_REPEAT);
   assert(bm_classify(&src,true,false,4,43) == BM_NATIVE);
   cadence(60,BM_GENERATED,false);
   cadence(120,BM_GENERATED,false);
   cadence(120,BM_GENERATED,true);
   cadence(60,BM_REPEAT,false);

   first = bm_submit(&a,BM_NATIVE,0.1);
   second = bm_submit(&a,BM_GENERATED,0.11);
   lost = bm_submit(&a,BM_REPEAT,0.3);
   bm_present(&a,second,0.2,0.21);
   bm_present(&a,first,0.15,0.28);
   bm_present(&a,bm_submit(&a,BM_NATIVE,0.12),0.2,0.29);
   bm_present(&a,bm_submit(&a,BM_GENERATED,0.31),NAN,0.32);
   bm_present(&a,bm_submit(&a,BM_GENERATED,0.4),0.8,0.45);
   assert(bm_read(&a,1.1,&s) && s.total == 2 && s.unknown == 3);
   assert(bm_read(&a,2,&s) && s.total == 0 && s.unknown == 1);
   fresh = bm_submit(&b,BM_NATIVE,2.1);
   bm_present(&a,lost,2.1,2.2);
   b.start = 2;
   assert(bm_read(&b,3.2,&s) && !s.total);
   bm_present(&b,fresh,2.2,3.21);
   assert(bm_read(&b,3.22,&s) && s.native == 1);
   for (i = 0; i < BM_CAPACITY; ++i) bm_submit(&b,BM_REPEAT,3.23);
   bm_present(&b,fresh,3.24,3.25);
   assert(!bm_read(&b,3.5,&s));
   puts("PASS: native, recursive/threaded repeats, 30+30, 60+60, drops, duplicates, late/reordered callbacks, isolation, overflow");
   return 0;
}
