// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example (lab 20, part 6): the Copper and the blitter, on lab_20_6's
// bitstream. Two scenes:
//
//   1. the Copper: 32 balls in 4 bands from 8 sprites, each band its own
//      colour. The Copper moves the sprites down and changes the colour
//      at each band, every frame; the CPU writes the list once, then
//      waits on the frame counter and never touches the sprites.
//   2. bobs: a smiley drawn into the text screen's glyphs (a "bob"),
//      twice: in C (blit_soft), and by the blitter (blit_hw); next to
//      them the same smiley as a hardware sprite. All three move a little
//      each frame, in the blanking. The program counts what each costs,
//      in CPU clocks a frame.
//
// A bob covers 3 x 2 cells: its 16 x 16 pixels at any position. Each
// frame: the cells under it are put back, the new ones kept, and 12
// blits make its 6 glyphs: cut the mask out of each cell's glyph, then
// draw the shape in. blit_soft is the blitter in C, one for one.
//
// The test: once with the blitter in the picture (picture_test), then for
// 12 frames, the soft bob's glyphs and the blitter's are the same, byte
// for byte. The UART says pass or FAIL, and the clocks.
//
// make app APP=sprites_copper (in 6.build); lab 20 part 6's run-gowin.sh
// builds it into the bitstream.
//==========================================================================

#include "copper_blit.h"
#include "edusoc.h"
#include "video.h"

#define N_BALLS     8u
#define BAND_H      180u  // 4 bands of 180 lines
#define COP_FRAMES  4u    // frames of scene 1
#define TEST_FRAMES 12u   // frames of scene 2 that are tested and counted

// the glyphs of scene 2
#define G_SHAPE 0xf0u  // the smiley's lines: left, right half
#define G_MASK  0xf2u  // its disc: left, right half
#define G_SOLID 0xf4u  // all 8 pixels on: the text rows' last column
#define G_SOFT  0xe0u  // the soft bob's 6 glyphs
#define G_HARD  0xe8u  // the blitter bob's 6
#define BOB_FG  YELLOW
#define BG_FG   LIGHT_GREY
#define BG_BG   BLUE
// cells from one smiley to the next: 8 x 5, so the same background is under each
#define BOB_DX 40

//--------------------------------------
// Scene 1: the Copper
//--------------------------------------
static const uint32_t band_body[4] = {0xf44u, 0x4f4u, 0x48fu, 0xfc2u};

// the list: at the blanking before each band, 8 X, 8 Y, 1 colour
static uint32_t copper_bands(void) {
  uint32_t n = 0;
  for (uint32_t b = 0; b < 4; b++) {
    uint32_t line = b * BAND_H;
    for (uint32_t i = 0; i < N_BALLS; i++) {
      cop_put(n++, line, SPR_WORD_X(i), 40u + 150u * i + 30u * b);
      cop_put(n++, line, SPR_WORD_Y(i), line + 20u + 12u * ((i + b) % 8u));
    }
    cop_put(n++, line, SPR_WORD_PAL(0, 2), band_body[b]);
  }
  cop_end(n);
  return n;
}

static void wait_frame(void) {
  uint32_t f = CSR(csr.video.frame);
  while (CSR(csr.video.frame) == f) {
  }
}

static void scene_copper(void) {
  video_clear(BLACK);
  video_print(2, 1, "lab 20, part 6: the Copper", WHITE, BLACK);
  spr_paint_ball(0);
  spr_colour(0, 1, 0x111u);
  spr_colour(0, 3, 0xfffu);
  for (uint32_t i = 0; i < N_BALLS; i++) {  // band 0, till the Copper runs
    spr_attr(i, 0);
    spr_move(i, (int)(40u + 150u * i), (int)(20u + 12u * i));
    spr_show(i, 0, 0);
  }
  uint32_t t0 = cycles();
  uint32_t n  = copper_bands();
  cop_on(1);
  uint32_t setup = cycles() - t0;
  // from here the Copper does it all: no sprite write for COP_FRAMES
  for (uint32_t f = 0; f < COP_FRAMES + 1u; f++) {
    wait_frame();
  }
  cop_on(0);
  uart_puts("sprites_copper: the Copper: ");
  uart_putdec(n);
  uart_puts(" entries, written once in ");
  uart_putdec(setup);
  uart_puts(" clocks; then 0 clocks a frame\n");
}

//--------------------------------------
// Scene 2: the blitter in C, one for one
//--------------------------------------

// the minterm, as the blitter has it: for each bit, lf[{a, b}]
static uint32_t minterm(uint32_t lf, uint32_t a, uint32_t b) {
  uint32_t d = 0;
  d |= (lf & 1u) ? (~a & ~b) : 0u;
  d |= (lf & 2u) ? (~a & b) : 0u;
  d |= (lf & 4u) ? (a & ~b) : 0u;
  d |= (lf & 8u) ? (a & b) : 0u;
  return d & 0xffu;
}

// blitter.sv in C: glyph D from A', A (moved) and B, row by row
static void blit_soft(const blt_job_t *j) {
  for (int r = 0; r < 16; r++) {
    int      sr   = r - j->vofs;
    uint32_t pair = 0;
    if (sr >= 0 && sr < 16) {
      pair |= j->a_on ? VGLYPH[j->a * 16u + (uint32_t)sr] : 0u;
      pair |= j->ap_on ? VGLYPH[j->ap * 16u + (uint32_t)sr] << 8 : 0u;
    }
    uint32_t b                       = VGLYPH[j->b * 16u + (uint32_t)r];
    VGLYPH[j->d * 16u + (uint32_t)r] = minterm(j->lf, pair >> j->shift, b);
  }
}

//--------------------------------------
// Scene 2: the smiley, the bobs, the sprite
//--------------------------------------
static uint16_t smiley[16];  // bit 15 the leftmost pixel
static uint16_t disc[16];

static void make_smiley(void) {
  for (int y = 0; y < 16; y++) {
    uint16_t s = 0, m = 0;
    for (int x = 0; x < 16; x++) {
      int dx = 2 * x - 15, dy = 2 * y - 15;
      int r2    = dx * dx + dy * dy;
      int eye   = (y == 5 || y == 6) && (x == 5 || x == 6 || x == 9 || x == 10);
      int mouth = (y == 10 && (x == 4 || x == 11)) || (y == 11 && x >= 5 && x <= 10);
      if (r2 < 225) {  // the disc
        m |= (uint16_t)(0x8000u >> x);
      }
      if ((r2 >= 144 && r2 < 225) || eye || mouth) {  // its lines
        s |= (uint16_t)(0x8000u >> x);
      }
    }
    smiley[y] = s;
    disc[y]   = m;
  }
  for (uint32_t r = 0; r < 16; r++) {
    VGLYPH[G_SHAPE * 16u + r]        = smiley[r] >> 8;
    VGLYPH[(G_SHAPE + 1u) * 16u + r] = smiley[r] & 0xffu;
    VGLYPH[G_MASK * 16u + r]         = disc[r] >> 8;
    VGLYPH[(G_MASK + 1u) * 16u + r]  = disc[r] & 0xffu;
  }
  // the sprite: the face yellow, the lines dark; the rest transparent
  for (uint32_t y = 0; y < 64; y++) {
    for (uint32_t x = 0; x < 64; x++) {
      uint32_t i = 0;
      if (x < 16 && y < 16) {
        uint16_t bit = (uint16_t)(0x8000u >> x);
        i            = (smiley[y] & bit) ? 1u : ((disc[y] & bit) ? 2u : 0u);
      }
      spr_pixel(1, x, y, i);
    }
  }
  spr_colour(1, 1, 0x111u);
  spr_colour(1, 2, 0xfe2u);
}

typedef struct {
  int      x, y;         // top left, in pixels
  uint32_t glyphs;       // its first glyph of 6
  int      hw;           // 1: the blitter draws it
  int      kept;         // 1: saved holds the cells under it
  uint32_t cell0;        // the cell index of saved[0]
  uint32_t saved[2][3];  // the cells under it
} bob_t;

static uint32_t cell_at(uint32_t row, uint32_t col) {
  return row * video_cols() + col;
}

// a blit, by the blitter or in C
static void bob_blit(const bob_t *b, const blt_job_t *j) {
  if (b->hw) {
    blit_hw(j);
  }
  else {
    blit_soft(j);
  }
}

static void bob_restore(bob_t *b) {
  if (!b->kept) {
    return;
  }
  uint32_t cols = video_cols();
  for (uint32_t k = 0; k < 2; k++) {
    for (uint32_t c = 0; c < 3; c++) {
      VCELL[b->cell0 + k * cols + c] = b->saved[k][c];
    }
  }
}

// the bob's 6 glyphs at b->x, b->y: keep the cells under it, 12 blits.
// The screen does not change yet: no cell points at these glyphs
static void bob_glyphs(bob_t *b) {
  uint32_t cols = video_cols();
  uint32_t col = (uint32_t)b->x / 8u, row = (uint32_t)b->y / 16u;
  uint32_t shift = (uint32_t)b->x % 8u;
  int      v     = b->y % 16;
  b->cell0       = cell_at(row, col);
  for (uint32_t k = 0; k < 2; k++) {
    for (uint32_t c = 0; c < 3; c++) {
      b->saved[k][c] = VCELL[b->cell0 + k * cols + c];
    }
  }
  b->kept = 1;
  for (uint32_t k = 0; k < 2; k++) {
    for (uint32_t c = 0; c < 3; c++) {
      blt_job_t j;
      j.shift = (uint8_t)shift;
      j.vofs  = (int8_t)(v - 16 * (int)k);
      j.a_on  = (c < 2);
      j.ap_on = (c > 0);
      j.b     = (uint8_t)(b->saved[k][c] & 0xffu);
      j.d     = (uint8_t)(b->glyphs + 3u * k + c);
      // 1. cut the disc out of the background
      j.a  = (uint8_t)(G_MASK + c);
      j.ap = (uint8_t)(G_MASK + c - 1u);
      j.lf = LF_CUT;
      bob_blit(b, &j);
      // 2. draw the smiley's lines in
      j.a  = (uint8_t)(G_SHAPE + c);
      j.ap = (uint8_t)(G_SHAPE + c - 1u);
      j.b  = j.d;
      j.lf = LF_OR;
      bob_blit(b, &j);
    }
  }
  if (b->hw) blit_wait();
}

// the bob at b->x, b->y: its glyphs, then the cells point at them
static void bob_draw(bob_t *b) {
  uint32_t cols = video_cols();
  bob_glyphs(b);
  for (uint32_t k = 0; k < 2; k++) {
    for (uint32_t c = 0; c < 3; c++) {
      uint32_t bg                    = b->saved[k][c] & 0xf000u;  // its background colour stays
      VCELL[b->cell0 + k * cols + c] = bg | ((uint32_t)BOB_FG << 8) | (b->glyphs + 3u * k + c);
    }
  }
}

static void bob_move(bob_t *b, int x, int y) {
  bob_restore(b);
  b->x = x;
  b->y = y;
  bob_draw(b);
}

// the background: rows of "eduBOS5 ", 8 cells a period
static void draw_text(void) {
  static const char word[] = "eduBOS5 ";
  video_clear(BLACK);
  for (uint32_t r = 0; r < 16u; r++) {
    VGLYPH[G_SOLID * 16u + r] = 0xffu;
  }
  video_print(2, 1, "lab 20, part 6: bobs and a sprite", WHITE, BLACK);
  video_print(8, 6, "soft bob", WHITE, BLACK);
  video_print(8 + BOB_DX, 6, "blitter bob", WHITE, BLACK);
  video_print(8 + 2 * BOB_DX, 6, "sprite", WHITE, BLACK);
  for (uint32_t r = 8; r < 40; r++) {
    for (uint32_t c = 0; c < video_cols(); c++) {
      video_put(c, r, (uint8_t)word[c % 8u], BG_FG, BG_BG);
    }
    // the last column solid: the screen reads its glyph in the last clock
    // before the blanking, so a blitter early on port B shows there
    video_put(video_cols() - 1u, r, (uint8_t)G_SOLID, BG_FG, BG_BG);
  }
}

static int glyphs_same(void) {
  int same = 1;
  for (uint32_t i = 0; i < 6u * 16u; i++) {
    same &= (VGLYPH[G_SOFT * 16u + i] == VGLYPH[G_HARD * 16u + i]);
  }
  return same;
}

// The blitter in the picture, once before the demo. Port B is the screen's
// there, so each blit waits for a line's blanking; the screen must not
// change (the bench checks every pixel of that frame). The first blits, in
// the blanking, start the bench's check; two frames on, the same blits at
// line 200, in the text. Then the soft bob makes the same glyphs, in the
// blanking.
static int picture_test(bob_t *soft, bob_t *hard) {
  soft->x = 64;  // where the demo starts
  hard->x = 64 + 8 * BOB_DX;
  hard->y = soft->y = 160;
  wait_frame();
  bob_glyphs(hard);
  wait_frame();
  wait_frame();
  while ((SPR6_CSR(beam) & SPR6_CSR__BEAM__LINE_bm) != 200u) {
  }
  bob_glyphs(hard);
  wait_frame();
  bob_glyphs(soft);
  return glyphs_same();
}

static void scene_bobs(void) {
  bob_t    soft = {0, 0, G_SOFT, 0, 0, 0, {{0}}};
  bob_t    hard = {0, 0, G_HARD, 1, 0, 0, {{0}}};
  int      x = 64, y = 160, dx = 3, dy = 1;
  int      ok     = 1;
  uint32_t c_soft = 0, c_hard = 0, c_spr = 0, last_line = 0;
  for (uint32_t i = 0; i < N_BALLS; i++) {
    spr_off(i);
  }
  draw_text();
  make_smiley();
  spr_attr(0, 0);
  spr_show(0, 1, 1);
  ok &= picture_test(&soft, &hard);
  for (uint32_t f = 0;; f++) {  // the demo goes on: the test is the first frames
    wait_frame();               // line 720: the blanking
    uint32_t t0 = cycles();
    bob_move(&soft, x, y);
    uint32_t t1 = cycles();
    bob_move(&hard, x + 8 * BOB_DX, y);
    uint32_t t2 = cycles();
    spr_move(0, x + 16 * BOB_DX, y);
    uint32_t t3 = cycles();
    if (f < TEST_FRAMES) {
      uint32_t line = SPR6_CSR(beam) & SPR6_CSR__BEAM__LINE_bm;
      last_line     = (line > last_line) ? line : last_line;
      ok &= glyphs_same();
      c_soft += t1 - t0;
      c_hard += t2 - t1;
      c_spr += t3 - t2;
    }
    if (f + 1u == TEST_FRAMES) {
      uart_puts("sprites_copper: CPU clocks a frame: soft bob ");
      uart_putdec(c_soft / TEST_FRAMES);
      uart_puts(", blitter bob ");
      uart_putdec(c_hard / TEST_FRAMES);
      uart_puts(", sprite ");
      uart_putdec(c_spr / TEST_FRAMES);
      uart_puts("; all done by line ");
      uart_putdec(last_line);
      uart_puts(ok ? "\nsprites_copper: pass\n" : "\nsprites_copper: FAIL\n");
    }
    x += dx;
    y += dy;
    if (x < 64 || x > 300) {
      dx = -dx;
      x += 2 * dx;
    }
    if (y < 160 || y > 600) {
      dy = -dy;
      y += 2 * dy;
    }
  }
}

int main(void) {
  uart_puts("\nsprites_copper: the Copper, the blitter, a bob and a sprite\n");
  scene_copper();
  scene_bobs();
  idle_forever();
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
