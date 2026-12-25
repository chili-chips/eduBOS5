// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Video (video.sv): text and tiles on HDMI 1280x720 or the 800x480 LCD.
// The screen is a grid of cells, 8x16 pixels each: video_cols() x
// video_rows() (160x45 or 100x30). A cell shows a glyph (0-255: 0x20-0x7e
// are ASCII, 0x01-0x0f tiles, VIDEO_* below) in a colour on a background
// colour, two of the 16 below. The glyphs can be redrawn: video_glyph().
//==========================================================================

#ifndef VIDEO_H
#define VIDEO_H

#include "edusoc.h"

enum {
  BLACK,
  BLUE,
  GREEN,
  CYAN,
  RED,
  MAGENTA,
  BROWN,
  LIGHT_GREY,
  DARK_GREY,
  LIGHT_BLUE,
  LIGHT_GREEN,
  LIGHT_CYAN,
  LIGHT_RED,
  LIGHT_MAGENTA,
  YELLOW,
  WHITE
};

// the tiles among the glyphs (6.build/font.INIT.py)
#define VIDEO_BLOCK   0x01
#define VIDEO_SHADE1  0x02
#define VIDEO_SHADE2  0x03
#define VIDEO_SHADE3  0x04
#define VIDEO_BEVEL   0x0b
#define VIDEO_BALL    0x0c
#define VIDEO_HEART   0x0d
#define VIDEO_DIAMOND 0x0e

static inline uint32_t video_cols(void) {
  return CSR(csr.video.info) & CSR__VIDEO__INFO__COLS_bm;
}

static inline uint32_t video_rows(void) {
  return (CSR(csr.video.info) & CSR__VIDEO__INFO__ROWS_bm) >> CSR__VIDEO__INFO__ROWS_bp;
}

// one cell: glyph g in colour fg on colour bg
static inline void video_put(uint32_t col, uint32_t row, uint8_t g, uint8_t fg, uint8_t bg) {
  VCELL[row * video_cols() + col] = ((uint32_t)(bg & 15) << 12) | ((uint32_t)(fg & 15) << 8) | g;
}

// a string from (col, row) on
void video_print(uint32_t col, uint32_t row, const char *s, uint8_t fg, uint8_t bg);

// every cell blank, on colour bg
void video_clear(uint8_t bg);

// redraw glyph g: 16 rows of 8 pixels, bit 7 the leftmost
void video_glyph(uint8_t g, const uint8_t rows[16]);

#endif  // VIDEO_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
