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

#ifdef TEST_VT
#include "bm_color.h"
static void test_color(void)
{
   const uint8_t rgb565[8] = {0,248, 224,7, 31,0, 255,255};
   uint8_t bgra[20] = {0}, y[6] = {0}, uv[3] = {0};
   assert(bm_valid_image(320,240,672,2) && bm_valid_image(640,480,2560,4));
   assert(!bm_valid_image(320,240,1279,4) && !bm_valid_image(320,240,1280,3));
   assert(!bm_valid_image(1280,1280,5120,4) && !bm_valid_image(0,240,672,2));
   assert(bm_pair_ok(0,0.016) && !bm_pair_ok(1,1) && !bm_pair_ok(0,0.11));
   bm_bgra(bgra,rgb565,2,2,2,8);
   assert(bgra[2]==255 && bgra[5]==255 && bgra[8]==255 && bgra[15]==255);
   bm_nv12(bgra,2,2,y,3,uv,3,false);
   assert(y[0]==63 && y[1]==173 && !y[2] && y[3]==32 && y[4]==235);
   assert(uv[0]==128 && uv[1]==128 && !uv[2]);
   const uint8_t rgb[16] = {0,0,255,0, 0,0,255,0, 0,0,255,0, 0,0,255,0};
   bm_bgra(bgra,rgb,2,2,4,8);
   assert(bgra[2]==255 && bgra[3]==255);
   bm_nv12(bgra,2,2,y,3,uv,3,true);
   assert(y[0]==54 && uv[0]==99 && uv[1]==255);
   puts("PASS: RGB565, XRGB8888, BGRA, video/full NV12, stride, budgets and pair timing");
}
#endif

int main(void)
{
#ifdef TEST_VT
   test_color();
#endif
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
