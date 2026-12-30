// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example (lab 20, part 5): more sprites than the hardware has, on
// lab_20_4's bitstream. Two old tricks, one after the other:
//
//   multiplexing, the C64 way: 64 balls from 32 sprites. Each frame the
//     balls are sorted top to bottom; ball i gets sprite i % 32. Ball i+32
//     takes over that sprite when ball i has gone by: a raster interrupt
//     at the line after ball i's last moves the sprite down
//   flicker, the NES way: 24 balls on one line, 16 fit. The engine keeps
//     the lowest numbers, so the same 8 vanish. Turn the numbers by 8 each
//     frame and each ball is gone only one frame in three: it flickers
//
// The interrupt handler does it all; main waits. It checks itself: every
// move must land before its ball's first line (BEAM, read in the handler),
// and the flicker frames must show 16 balls (STATUS.overflow). The UART
// says pass or FAIL.
//==========================================================================

#include "edusoc.h"
#include "sprites_soc.h"
#include "video.h"

#define SCREEN_W 1280
#define LINE_END 720u  // the first line after the picture
#define BALL     64    // pixels

#define N_HW   32u  // the engine's sprites
#define N_BAND 4u   // multiplexing: 4 bands of 180 lines, 16 balls each
#define N_MUX  64u
#define BAND_H 180
#define N_FLK  24u  // flicker: 24 balls on one line
#define FLK_Y  330

// the show, in frames
#define MUX_FRAMES   8u
#define STILL_FRAMES 3u  // flicker scene, numbers not turned: 8 never shown
#define TURN_FRAMES  6u

// mcause: bit 31 for an interrupt, and its number
#define MCAUSE_EXT  (0x80000000u | 11u)
#define MIE_MEIE    (1u << 11)
#define MSTATUS_MIE (1u << 3)

typedef struct {
  int x, y;  // top left
  int dy;    // pixels a frame
  int top;   // its band
} ball_t;

static ball_t balls[N_MUX];

static uint8_t  order[N_MUX];    // the balls sorted by y
static uint16_t move_at[N_MUX];  // the line a sprite is free for its next ball
static uint8_t  moves[N_MUX];    // the moves of this frame, by line: index into order
static uint32_t n_moves, next_move;

static volatile uint32_t frame;      // frames since the show started
static volatile uint32_t late;       // moves that came after their ball's first line
static volatile uint32_t overflows;  // flicker frames with STATUS.overflow

//--------------------------------------
// Multiplexing
//--------------------------------------
static void mux_setup(void) {
  for (uint32_t i = 0; i < N_MUX; i++) {
    uint32_t b = i / 16u, c = i % 16u;
    balls[i].x   = 8 + 79 * (int)c;
    balls[i].top = (int)b * BAND_H;
    balls[i].y   = balls[i].top + (int)((c * 37u + b * 11u) % (BAND_H - BALL));
    balls[i].dy  = 1 + (int)((c + b) % 3u);
    if ((c & 1u) != 0) {
      balls[i].dy = -balls[i].dy;
    }
  }
}

static void put_ball(uint32_t sprite, uint32_t i) {
  spr_move(sprite, balls[i].x, balls[i].y);
  spr_show(sprite, 0, i / 16u);  // a palette a band
}

// in the blanking: move the balls, sort them, give out the 32 sprites, and
// the line of each move after them
static void mux_frame(void) {
  for (uint32_t i = 0; i < N_MUX; i++) {
    ball_t *b = &balls[i];
    b->y += b->dy;
    if ((b->y < b->top) || (b->y > b->top + BAND_H - BALL)) {
      b->dy = -b->dy;
      b->y += 2 * b->dy;
    }
  }
  // insertion sort, by y: almost sorted from the frame before
  for (uint32_t i = 1; i < N_MUX; i++) {
    uint8_t  k = order[i];
    uint32_t j = i;
    while ((j > 0) && (balls[order[j - 1]].y > balls[k].y)) {
      order[j] = order[j - 1];
      j--;
    }
    order[j] = k;
  }
  // the first 32 now; ball i (sorted) waits for the sprite of ball i - 32
  for (uint32_t i = 0; i < N_HW; i++) {
    put_ball(i, order[i]);
  }
  n_moves = 0;
  for (uint32_t i = N_HW; i < N_MUX; i++) {
    uint32_t free = (uint32_t)balls[order[i - N_HW]].y + BALL;  // the line after
    uint32_t j    = n_moves++;
    move_at[i]    = (uint16_t)free;
    while ((j > 0) && (move_at[moves[j - 1]] > free)) {  // by line
      moves[j] = moves[j - 1];
      j--;
    }
    moves[j] = (uint8_t)i;
  }
  next_move       = 0;
  SPR_CSR(raster) = move_at[moves[0]];
}

// at a move's line: every move that is due, then the next line
static void mux_moves(void) {
  uint32_t line = SPR_CSR(beam);
  while ((next_move < n_moves) && (move_at[moves[next_move]] <= line + 1u)) {
    uint32_t i = moves[next_move++];
    uint32_t b = order[i];
    put_ball(i % N_HW, b);
    if (SPR_CSR(beam) + 1u >= (uint32_t)balls[b].y) {  // its first line is fetched
      late++;
    }
  }
  SPR_CSR(raster) = (next_move < n_moves) ? move_at[moves[next_move]] : LINE_END;
}

//--------------------------------------
// Flicker
//--------------------------------------
static void flicker_frame(uint32_t turn) {
  if (SPR_CSR(status) & SPR_CSR__STATUS__OVERFLOW_bm) {
    overflows++;
  }
  SPR_CSR(status) = SPR_CSR__STATUS__OVERFLOW_bm;
  for (uint32_t v = 0; v < N_FLK; v++) {
    uint32_t s = (v + 8u * turn) % N_FLK;  // ball v on sprite s
    spr_move(s, 20 + 52 * (int)v, FLK_Y);
    spr_show(s, 0, v % 3u);
  }
  for (uint32_t s = N_FLK; s < N_HW; s++) {
    spr_off(s);
  }
}

//--------------------------------------
// The interrupt: the line of a move, or the end of the picture
//--------------------------------------
static void frame_end(void) {
  uint32_t f = frame++;
  if (f < MUX_FRAMES) {
    mux_frame();
    return;
  }
  f -= MUX_FRAMES;
  if (f < STILL_FRAMES + TURN_FRAMES) {
    flicker_frame((f < STILL_FRAMES) ? 0u : f % 3u);
  }
  SPR_CSR(raster) = LINE_END;
}

// aligned(4): mtvec takes a word address; with C a function may start at 2 mod 4
__attribute__((interrupt("machine"), aligned(4))) static void trap_handler(void) {
  uint32_t cause;
  __asm__ volatile("csrr %0, mcause" : "=r"(cause));
  if (cause != MCAUSE_EXT) {
    return;
  }
  if (SPR_CSR(status) & SPR_CSR__STATUS__RASTER_bm) {
    SPR_CSR(status) = SPR_CSR__STATUS__RASTER_bm;
    if (SPR_CSR(raster) == LINE_END) {
      frame_end();
    }
    else {
      mux_moves();
    }
  }
  while (CSR(csr.uart.rx) & CSR__UART__RX__VALID_bm) {
  }
}

int main(void) {
  uart_puts("\nsprites_multiplex: 64 balls from 32 sprites, then flicker\n");
  video_clear(BLACK);
  video_print(2, 1, "lab 20, part 5: multiplexing and flicker", WHITE, BLACK);
  spr_paint_ball(0);
  static const uint32_t body[4] = {0xf44u, 0x4f4u, 0x48fu, 0xfd2u};
  for (uint32_t p = 0; p < 4; p++) {
    spr_colour(p, 1, 0x111u);
    spr_colour(p, 2, body[p]);
    spr_colour(p, 3, 0xfffu);
  }
  mux_setup();
  for (uint32_t s = 0; s < N_HW; s++) {
    spr_attr(s, 0);  // plain: ATTR is a RAM, it starts with anything in it
  }
  for (uint32_t i = 0; i < N_MUX; i++) {
    order[i] = (uint8_t)i;
  }

  SPR_CSR(raster) = LINE_END;
  SPR_CSR(status) = SPR_CSR__STATUS__RASTER_bm | SPR_CSR__STATUS__OVERFLOW_bm |
                    SPR_CSR__STATUS__TIME_OVER_bm;
  SPR_CSR(irq_en) = SPR_CSR__IRQ_EN__RASTER_bm;
  __asm__ volatile("csrw mtvec, %0" : : "r"(trap_handler));
  __asm__ volatile("csrs mie, %0" : : "r"(MIE_MEIE));
  __asm__ volatile("csrs mstatus, %0" : : "r"(MSTATUS_MIE));

  while (frame < MUX_FRAMES) {
  }
  uart_puts("sprites_multiplex: multiplexing done, ");
  uart_putdec(late);
  uart_puts(" late moves; flicker\n");
  while (frame < MUX_FRAMES + STILL_FRAMES + TURN_FRAMES + 1u) {
  }
  // the first flicker frame's overflow is read a frame later: 8 of 9
  int ok = (late == 0) && (overflows >= STILL_FRAMES + TURN_FRAMES - 1u);
  uart_puts("sprites_multiplex: ");
  uart_putdec(overflows);
  uart_puts(" flicker frames with overflow");
  uart_puts(ok ? "\nsprites_multiplex: pass\n" : "\nsprites_multiplex: FAIL\n");
  idle_forever();
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
