// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The sprites of lab 20, part 4 (sprite_engine, spr_soc), on the lab's own
// bus page, 0x6000_0000; only that lab's bitstream has them.
//
// 32 sprites of 64 x 64 pixels, over the tiles or behind them. Each picks
// one of 8 images (a colour index a pixel, 0: a hole) and one of 4
// palettes (15 colours, RGB444); it can be mirrored and stretched x2 or
// x4. The lower number is in front. Write them in the vertical blank.
//
// The control registers (spr.rdl, SPR_CSR below): STATUS, the raster
// interrupt, BGKEY, and the last frame's collisions.
//==========================================================================

#ifndef SPRITES_SOC_H
#define SPRITES_SOC_H

#include "../../1.labs/20.videosprites/LAB_4---eduSOC/1.gowin/src/generated/spr_csr.h"
#include "edusoc.h"

#define SPR(word) (((volatile uint32_t *)(uintptr_t)0x60000000u)[word])
#define SPR_CSR(member) \
  (*(volatile uint32_t *)(uintptr_t)(0x60000200u + offsetof(spr_csr_t, member)))

// ATTR: how a sprite shows
#define SPR_HFLIP     0x01u  // mirrored left-right
#define SPR_VFLIP     0x02u  // up-down
#define SPR_X2_ACROSS 0x04u  // stretched
#define SPR_X4_ACROSS 0x08u
#define SPR_X2_DOWN   0x10u
#define SPR_X4_DOWN   0x20u
#define SPR_BEHIND    0x40u  // behind the tiles: shows only on BGKEY

// sprite n: its top left pixel; off the screen is fine
static inline void spr_move(uint32_t n, int x, int y) {
  SPR(4u * n)      = (uint32_t)x & 0xfffu;
  SPR(4u * n + 1u) = (uint32_t)y & 0xfffu;
}

// sprite n on, with an image (0-7) and a palette (0-3): animation is a
// new image
static inline void spr_show(uint32_t n, uint32_t image, uint32_t palette) {
  SPR(4u * n + 2u) = 1u | (image << 1) | (palette << 4);
}

static inline void spr_off(uint32_t n) {
  SPR(4u * n + 2u) = 0;
}

// SPR_HFLIP | SPR_X2_ACROSS | ...
static inline void spr_attr(uint32_t n, uint32_t attr) {
  SPR(4u * n + 3u) = attr;
}

static inline void spr_colour(uint32_t palette, uint32_t i, uint32_t rgb444) {
  SPR(0x100u + 16u * palette + i) = rgb444;
}

static inline void spr_pixel(uint32_t image, uint32_t x, uint32_t y, uint32_t i) {
  SPR(0x8000u + (image << 12) + (y << 6) + x) = i;
}

// a ball into an image: 1 the outline, 2 the body, 3 a light at the top left
static inline void spr_paint_ball(uint32_t image) {
  for (uint32_t y = 0; y < 64; y++) {
    for (uint32_t x = 0; x < 64; x++) {
      int      dx = 2 * (int)x - 63, dy = 2 * (int)y - 63;
      int      r2 = dx * dx + dy * dy;
      int      lx = dx + 24, ly = dy + 24;
      uint32_t i  = 0;
      if (r2 < 60 * 60) {
        i = (r2 >= 52 * 52) ? 1u : ((lx * lx + ly * ly < 14 * 14) ? 3u : 2u);
      }
      spr_pixel(image, x, y, i);
    }
  }
}

#endif  // SPRITES_SOC_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
