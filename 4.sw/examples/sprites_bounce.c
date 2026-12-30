// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example (lab 20, part 4): sprites in C, on lab_20_4's bitstream. Eight
// balls bounce off the screen's edges and off the walls of tiles. Two
// balls that touch flash white. The raster interrupt does the timing:
//   line 360  the balls' colours change: their lower half is darker
//   line 720  the frame is out: read its collisions, move the balls, and
//             set the colours back for the top half
// main only sets up and waits: all the work is in the handler.
//
// The first frames are a test too: balls 0 and 1 start on each other,
// ball 2 on a wall. The UART says pass or FAIL.
//
// make app APP=sprites_bounce (in 6.build); lab 20 part 4's run-gowin.sh
// builds it into the bitstream.
//==========================================================================

#include "edusoc.h"
#include "sprites_soc.h"
#include "video.h"

#define N_BALLS  8u
#define SCREEN_W 1280
#define SCREEN_H 720
#define LINE_MID 360u  // the raster split
#define LINE_END 720u  // the first line after the picture
#define FLASH    3u    // the palette of a ball that touches another

// mcause: bit 31 for an interrupt, and its number
#define MCAUSE_EXT  (0x80000000u | 11u)
#define MIE_MEIE    (1u << 11)  // mie: the external interrupt on
#define MSTATUS_MIE (1u << 3)   // mstatus: interrupts on

typedef struct {
  int      x, y;    // top left
  int      dx, dy;  // pixels a frame
  int      size;    // 64, or 128 stretched x2
  uint32_t pal;
} ball_t;

// balls 0 and 1 on each other; 2 on the wall at the left; the rest apart
static ball_t balls[N_BALLS] = {
    {100, 60, 1, 1, 64, 0},     {130, 80, -1, 1, 64, 1},   {180, 280, 0, 1, 64, 2},
    {500, 400, 2, -1, 64, 0},   {700, 500, -2, -2, 64, 1}, {900, 380, 3, 1, 64, 2},
    {1000, 120, -1, 2, 128, 0}, {400, 560, 2, -1, 128, 1},
};

static volatile uint32_t frames;                       // raster interrupts at LINE_END
static volatile uint32_t splits;                       // at LINE_MID
static volatile uint32_t touches;                      // frames with two balls touching
static volatile uint32_t test_ss, test_st, test_pair;  // frame 2's collisions
static uint32_t          on_wall;  // last frame's coll_st: a bounce on a new touch

// the balls' body colour: top half, bottom half
static const uint32_t body_top[3] = {0xf44u, 0x4f4u, 0x48fu};
static const uint32_t body_low[3] = {0x922u, 0x292u, 0x249u};

// the walls: blocks of tiles, cells of 8 x 16 pixels
static void draw_walls(void) {
  video_clear(BLACK);
  video_print(2, 1, "lab 20, part 4: sprites on eduSOC", WHITE, BLACK);
  for (uint32_t r = 17; r < 22; r++) {
    for (uint32_t c = 18; c < 32; c++) {
      video_put(c, r, VIDEO_BLOCK, RED, BLACK);  // ball 2 starts on it
    }
  }
  for (uint32_t c = 60; c < 100; c++) {
    video_put(c, 30, VIDEO_BLOCK, BROWN, BLACK);
  }
  for (uint32_t r = 8; r < 16; r++) {
    video_put(140, r, VIDEO_BLOCK, CYAN, BLACK);
  }
}

static void set_bodies(const uint32_t body[3]) {
  for (uint32_t p = 0; p < 3; p++) {
    spr_colour(p, 2, body[p]);
  }
}

// one frame's step: the collisions of the frame just out, then the moves
static void frame_step(void) {
  uint32_t ss = SPR_CSR(coll_ss), st = SPR_CSR(coll_st);
  if (frames == 2) {
    test_ss   = ss;
    test_st   = st;
    test_pair = SPR_CSR(coll_pair);
  }
  touches += (ss != 0);
  for (uint32_t n = 0; n < N_BALLS; n++) {
    ball_t  *b   = &balls[n];
    uint32_t bit = 1u << n;
    if ((st & bit) && !(on_wall & bit)) {  // a wall, new: back the way it came
      b->dx = -b->dx;
      b->dy = -b->dy;
    }
    b->x += b->dx;
    b->y += b->dy;
    if (b->x < 0 || b->x > SCREEN_W - b->size) {
      b->dx = -b->dx;
      b->x += 2 * b->dx;
    }
    if (b->y < 0 || b->y > SCREEN_H - b->size) {
      b->dy = -b->dy;
      b->y += 2 * b->dy;
    }
    spr_move(n, b->x, b->y);
    spr_show(n, 0, (ss & bit) ? FLASH : b->pal);
  }
  on_wall = st;
}

// the trap handler, at mtvec: the raster interrupt, or a byte from the UART
// aligned(4): mtvec takes a word address; with C a function may start at 2 mod 4
__attribute__((interrupt("machine"), aligned(4))) static void trap_handler(void) {
  uint32_t cause;
  __asm__ volatile("csrr %0, mcause" : "=r"(cause));
  if (cause != MCAUSE_EXT) {
    return;
  }
  if (SPR_CSR(status) & SPR_CSR__STATUS__RASTER_bm) {
    SPR_CSR(status) = SPR_CSR__STATUS__RASTER_bm;  // write 1: cleared
    if (SPR_CSR(raster) == LINE_MID) {
      set_bodies(body_low);
      SPR_CSR(raster) = LINE_END;
      splits++;
    }
    else {
      set_bodies(body_top);
      frames++;
      frame_step();
      SPR_CSR(raster) = LINE_MID;
    }
  }
  while (CSR(csr.uart.rx) & CSR__UART__RX__VALID_bm) {
  }
}

int main(void) {
  uart_puts("\nsprites_bounce: 8 balls, collisions, the raster interrupt\n");
  draw_walls();
  spr_paint_ball(0);
  for (uint32_t p = 0; p < 4; p++) {
    spr_colour(p, 1, 0x111u);
    spr_colour(p, 3, 0xfffu);
  }
  set_bodies(body_top);
  spr_colour(FLASH, 2, 0xfffu);
  SPR_CSR(bgkey) = 0x000u;  // the tiles' background: black
  for (uint32_t n = 0; n < N_BALLS; n++) {
    spr_attr(n, (balls[n].size == 128) ? (SPR_X2_ACROSS | SPR_X2_DOWN) : 0u);
    spr_move(n, balls[n].x, balls[n].y);
    spr_show(n, 0, balls[n].pal);
  }

  // the raster interrupt at the end of the picture first
  SPR_CSR(raster) = LINE_END;
  SPR_CSR(status) = SPR_CSR__STATUS__RASTER_bm | SPR_CSR__STATUS__OVERFLOW_bm |
                    SPR_CSR__STATUS__TIME_OVER_bm;
  SPR_CSR(irq_en) = SPR_CSR__IRQ_EN__RASTER_bm;
  __asm__ volatile("csrw mtvec, %0" : : "r"(trap_handler));
  __asm__ volatile("csrs mie, %0" : : "r"(MIE_MEIE));
  __asm__ volatile("csrs mstatus, %0" : : "r"(MSTATUS_MIE));

  // frame 2 is the first whole one with the balls: its collisions
  while (frames < 4) {
  }
  uint32_t pair_ok = (test_pair >> 31) && ((test_pair & 0x1fu) == 0) &&
                     (((test_pair >> 8) & 0x1fu) == 1);
  int ok = ((test_ss & 3u) == 3u) && pair_ok && (test_st & 4u) && (splits >= 3);
  uart_puts("sprites_bounce: frame 2: coll_ss ");
  uart_puthex(test_ss);
  uart_puts(", coll_st ");
  uart_puthex(test_st);
  uart_puts(", pair ");
  uart_puthex(test_pair);
  uart_puts(ok ? "\nsprites_bounce: pass\n" : "\nsprites_bounce: FAIL\n");
  idle_forever();
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
