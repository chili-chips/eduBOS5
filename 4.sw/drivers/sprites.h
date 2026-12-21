// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The sprites of lab 21 (lab 20's sprite_engine), on the lab's own bus page,
// 0x6000_0000; only that lab's bitstream has them.
//
// 32 sprites of 64 x 64 pixels, over the tiles. Each picks one of 4 images
// (a colour index a pixel, 0: a hole) and one of 4 palettes (15 colours,
// RGB444). The lower number is in front. Write them in the vertical blank.
//==========================================================================

#ifndef SPRITES_H
#define SPRITES_H

#include "edusoc.h"

#define SPR(word) (((volatile uint32_t *)(uintptr_t)0x60000000u)[word])

#define SPR_STATUS 0x0080u  // bit 0: a line had more than 24; write 1 to clear

// sprite n: its top left pixel; off the screen is fine
static inline void spr_move(uint32_t n, int x, int y) {
  SPR(4u * n)      = (uint32_t)x & 0xfffu;
  SPR(4u * n + 1u) = (uint32_t)y & 0xfffu;
}

static inline void spr_on(uint32_t n, uint32_t image, uint32_t palette) {
  SPR(4u * n + 2u) = 1u | (image << 1) | (palette << 3);
}

static inline void spr_off(uint32_t n) {
  SPR(4u * n + 2u) = 0;
}

static inline void spr_colour(uint32_t palette, uint32_t i, uint32_t rgb444) {
  SPR(0x100u + 16u * palette + i) = rgb444;
}

static inline void spr_pixel(uint32_t image, uint32_t x, uint32_t y, uint32_t i) {
  SPR(0x4000u + (image << 12) + (y << 6) + x) = i;
}

#endif  // SPRITES_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
