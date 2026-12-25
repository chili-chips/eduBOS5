// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The Copper and the blitter of lab 20, part 6 (copper.sv, blitter.sv),
// next to part 4's sprites (sprites_soc.h); only lab_20_6's bitstream has
// them.
//
// The Copper: a list of up to 256 writes to the sprites' words, each at a
// line. Each frame it runs the list from entry 0, in the blanking before
// each entry's line: a palette entry shows from that line, a sprite's X,
// Y, CTRL or ATTR from the line after. The list is write only.
//
// The blitter: one glyph of the screen (D, 16 rows) from a shape (A, and
// A' to its left, moved right by shift and down by vofs) and a
// background (B), bit by bit through a minterm. It works in the screen's
// blanking, while the CPU goes on.
//
// The control registers (spr6.rdl, SPR6_CSR below): part 4's, then the
// Copper's and the blitter's.
//==========================================================================

#ifndef COPPER_BLIT_H
#define COPPER_BLIT_H

#include "../../1.labs/20.videosprites/LAB_6---CopperBlitter/1.gowin/src/generated/spr6_csr.h"
#include "sprites_soc.h"

#define SPR6_CSR(member) \
  (*(volatile uint32_t *)(uintptr_t)(0x60000200u + offsetof(spr6_csr_t, member)))

// the sprites' words a Copper entry writes
#define SPR_WORD_X(n)      (4u * (n))
#define SPR_WORD_Y(n)      (4u * (n) + 1u)
#define SPR_WORD_CTRL(n)   (4u * (n) + 2u)
#define SPR_WORD_ATTR(n)   (4u * (n) + 3u)
#define SPR_WORD_PAL(p, i) (0x100u + 16u * (p) + (i))

#define COP_END_LINE 1023u  // a line that never comes

// entry i: at line, value into the sprites' word
static inline void cop_put(uint32_t i, uint32_t line, uint32_t word, uint32_t value) {
  SPR(0x400u + i) = (line << 21) | (word << 12) | (value & 0xfffu);
}

// entry i: the list's end
static inline void cop_end(uint32_t i) {
  cop_put(i, COP_END_LINE, 0, 0);
}

// on or off, from the next frame
static inline void cop_on(int on) {
  SPR6_CSR(cop_ctrl) = on ? SPR6_CSR__COP_CTRL__ON_bm : 0u;
}

// the minterms: D from the shape (A) and the background (B)
#define LF_OR   0xEu  // A or B: draw the shape
#define LF_COPY 0xCu  // A
#define LF_XOR  0x6u  // A xor B
#define LF_CUT  0x2u  // B and not A: cut the shape out

// one blit
typedef struct {
  uint8_t a, ap, b, d;  // the glyphs: shape, its left part, background, result
  uint8_t shift;        // pixels to the right, 0 to 7
  int8_t  vofs;         // rows down, -16 to 15
  uint8_t a_on, ap_on;  // 0: that glyph reads as 0
  uint8_t lf;           // the minterm
} blt_job_t;

// start a blit, once the one before is done
static inline void blit_hw(const blt_job_t *j) {
  while (SPR6_CSR(blt_stat) & SPR6_CSR__BLT_STAT__BUSY_bm) {
  }
  SPR6_CSR(blt_glyphs) = (uint32_t)j->a | ((uint32_t)j->ap << 8) | ((uint32_t)j->b << 16) |
                         ((uint32_t)j->d << 24);
  SPR6_CSR(blt_ctrl) = (j->shift & 7u) | (((uint32_t)j->vofs & 31u) << 4) |
                       ((uint32_t)(j->a_on != 0) << 12) | ((uint32_t)(j->ap_on != 0) << 13) |
                       ((uint32_t)(j->lf & 15u) << 16) | SPR6_CSR__BLT_CTRL__START_bm;
}

// wait for the last blit
static inline void blit_wait(void) {
  while (SPR6_CSR(blt_stat) & SPR6_CSR__BLT_STAT__BUSY_bm) {
  }
}

#endif  // COPPER_BLIT_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
