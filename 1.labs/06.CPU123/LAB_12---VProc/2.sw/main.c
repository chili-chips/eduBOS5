// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// CPU123 lab 12: the program. It draws a line of text on the fake frame
// buffer, reads it all back, then, in a vertical blanking, changes the
// text. The CPU's job in 08.TetriSaraj-Bare, before there is a CPU: with
// VProc, this C runs on the PC and each reg_wr() / reg_rd() is a bus
// cycle in the RTL simulation (hal.h).
//
// The bench's registers (tb_cpu123_lab12.sv), next to the frame buffer's:
//   PHASE   0x8000_0004  write: 1 text drawn, 2 text changed, 3 done
//   ERRORS  0x8000_0008  write: what the read-back found wrong
//   FRAMES  0x8000_000C  read: frames shown so far

#include <stdint.h>

#include "ffb.h"
#include "hal.h"

#define PHASE  0x80000004u
#define ERRORS 0x80000008u
#define FRAMES 0x8000000Cu

#define TEXT_ROW 14
#define BG       0x024u  // RGB444: dark blue
#define FG       0xfb0u  // amber

// a 5 x 7 font, just the letters the two lines need; a row a byte, bit 4
// on the left
static const struct {
  char    c;
  uint8_t row[7];
} font[] = {
    {'H', {0x11, 0x11, 0x11, 0x1f, 0x11, 0x11, 0x11}},
    {'E', {0x1f, 0x10, 0x10, 0x1e, 0x10, 0x10, 0x1f}},
    {'L', {0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1f}},
    {'O', {0x0e, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0e}},
    {'F', {0x1f, 0x10, 0x10, 0x1e, 0x10, 0x10, 0x10}},
    {'R', {0x1e, 0x11, 0x11, 0x1e, 0x14, 0x12, 0x11}},
    {'M', {0x11, 0x1b, 0x15, 0x15, 0x11, 0x11, 0x11}},
    {'C', {0x0e, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0e}},
    {'N', {0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11}},
    {'P', {0x1e, 0x11, 0x11, 0x1e, 0x10, 0x10, 0x10}},
    {'U', {0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0e}},
    {'D', {0x1c, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1c}},
};
#define N_GLYPHS ((int)(sizeof font / sizeof font[0]))  // character IDs 1..12; 0 is blank

static const char *const text1 = "HELLO FROM C";
static const char *const text2 = "NO CPU NEEDED";

// a character's pixel: the font's pixel 4 wide, 3 high, in the middle of
// the 32 x 24 tile
static uint32_t glyph_pixel(int g, int px, int py) {
  int fx = (px - 6) / 4, fy = (py - 1) / 3;
  if ((g < 0) || (px < 6) || (py < 1) || (fx > 4) || (fy > 6)) {
    return BG;
  }
  return ((font[g].row[fy] >> (4 - fx)) & 1u) ? FG : BG;
}

static int char_id(char c) {  // a letter's character ID; 0 for a space
  for (int g = 0; g < N_GLYPHS; g++) {
    if (font[g].c == c) {
      return g + 1;
    }
  }
  return 0;
}

static int text_len(const char *s) {
  int n = 0;
  while (s[n] != '\0') {
    n++;
  }
  return n;
}

static void put_text(const char *s) {  // centred on TEXT_ROW, blank around it
  int n = text_len(s), c0 = (FFB_COLS - n) / 2;
  for (int col = 0; col < FFB_COLS; col++) {
    int i = col - c0;
    ffb_set_tile(TEXT_ROW, col, ((i >= 0) && (i < n)) ? char_id(s[i]) : 0);
  }
}

static void wait_frames(int n) {
  uint32_t f0 = reg_rd(FRAMES);
  while (reg_rd(FRAMES) - f0 < (uint32_t)n) {
  }
}

void app_main(void) {
  int errors = 0;

  // the characters: 0 blank, 1..12 the letters
  for (int id = 0; id <= N_GLYPHS; id++) {
    for (int py = 0; py < FFB_TILE_H; py++) {
      for (int px = 0; px < FFB_TILE_W; px++) {
        ffb_set_pixel(id, px, py, glyph_pixel(id - 1, px, py));
      }
    }
  }
  // the map: all blank, then the first line
  for (int row = 0; row < FFB_ROWS; row++) {
    for (int col = 0; col < FFB_COLS; col++) {
      ffb_set_tile(row, col, 0);
    }
  }
  put_text(text1);

  // all of it back: does the frame buffer hold what we wrote?
  for (int row = 0; row < FFB_ROWS; row++) {
    for (int col = 0; col < FFB_COLS; col++) {
      int c0 = (FFB_COLS - text_len(text1)) / 2, i = col - c0;
      int want = ((row == TEXT_ROW) && (i >= 0) && (i < text_len(text1))) ? char_id(text1[i]) : 0;
      errors += (ffb_get_tile(row, col) != want);
    }
  }
  for (int id = 0; id <= N_GLYPHS; id++) {
    for (int py = 0; py < FFB_TILE_H; py++) {
      for (int px = 0; px < FFB_TILE_W; px++) {
        errors += (ffb_get_pixel(id, px, py) != glyph_pixel(id - 1, px, py));
      }
    }
  }
  reg_wr(PHASE, 1);

  // let a whole frame show it; then the new line, in a blanking: the
  // frame on the screen never shows half of each
  wait_frames(2);
  ffb_wait_vblank();
  put_text(text2);
  reg_wr(PHASE, 2);

  wait_frames(2);
  reg_wr(ERRORS, (uint32_t)errors);
  reg_wr(PHASE, 3);
}
