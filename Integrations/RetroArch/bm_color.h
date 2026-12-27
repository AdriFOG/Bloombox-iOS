/* SPDX-License-Identifier: GPL-3.0-or-later
 * Bounded, CPU-only conversion for two software formats on little-endian iOS.
 * Preserve source geometry. 4:2:0 uses an average over each 2x2 block. */
#ifndef BM_COLOR_H
#define BM_COLOR_H
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include <string.h>

static inline bool bm_valid_image(unsigned w, unsigned h, size_t pitch, unsigned bytes)
{
   return w && h && w <= 1280 && h <= 1280 && w*h <= 1280*720 &&
      (bytes == 2 || bytes == 4) && pitch >= w*bytes && pitch <= 16384;
}

static inline bool bm_pair_ok(double first, double second)
{
   return second - first >= 0.004 && second - first <= 0.100;
}

static inline void bm_bgra(uint8_t *dst, const uint8_t *src, unsigned w,
      unsigned h, unsigned bytes, size_t stride)
{
   unsigned x, y;
   for (y = 0; y < h; ++y)
   {
      uint8_t *row = dst + y*stride;
      for (x = 0; x < w; ++x, src += bytes, row += 4)
      {
         if (bytes == 4)
            memcpy(row, src, 3);
         else
         {
            unsigned v = src[0] | (src[1] << 8);
            row[0] = ((v & 31)*255 + 15)/31;
            row[1] = (((v>>5) & 63)*255 + 31)/63;
            row[2] = ((v>>11)*255 + 15)/31;
         }
         row[3] = 255;
      }
   }
}

static inline uint8_t bm_byte(double v)
{
   return (uint8_t)(v <= 0 ? 0 : v >= 255 ? 255 : v+0.5);
}

/* SDR BT.709 Y'CbCr, bi-planar 8-bit, video or full range. */
static inline void bm_nv12(const uint8_t *bgra, unsigned w, unsigned h,
      uint8_t *luma, size_t ys, uint8_t *uv, size_t cs, bool full)
{
   unsigned x, y, n;
   for (y = 0; y < h; y += 2)
      for (x = 0; x < w; x += 2)
      {
         double cb = 0, cr = 0;
         for (n = 0; n < 4; ++n)
         {
            unsigned i = x + (n & 1), j = y + (n >> 1);
            const uint8_t *p = bgra + 4*(j*w+i);
            double l = 0.2126*p[2] + 0.7152*p[1] + 0.0722*p[0];
            luma[j*ys+i] = bm_byte(full ? l : 16 + l*219/255);
            cb += (p[0]-l)/1.8556;
            cr += (p[2]-l)/1.5748;
         }
         uv[(y/2)*cs+x] = bm_byte(128 + cb*(full ? 1 : 224.0/255)/4);
         uv[(y/2)*cs+x+1] = bm_byte(128 + cr*(full ? 1 : 224.0/255)/4);
      }
}
#endif
