// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Video helpers (video.h): a cell is a word of the frame buffer at
// 0x3000_0000, row by row; a glyph row a word at 0x3001_0000.
//==========================================================================

#include "video.h"

void video_print(uint32_t col, uint32_t row, const char *s, uint8_t fg, uint8_t bg) {
  uint32_t cols = video_cols();
  while (*s && col < cols) {
    video_put(col++, row, (uint8_t)*s++, fg, bg);
  }
}

void video_clear(uint8_t bg) {
  uint32_t n    = video_cols() * video_rows();
  uint32_t cell = (uint32_t)(bg & 15) << 12;
  for (uint32_t i = 0; i < n; i++) {
    VCELL[i] = cell;
  }
}

void video_glyph(uint8_t g, const uint8_t rows[16]) {
  for (int y = 0; y < 16; y++) {
    VGLYPH[g * 16u + y] = rows[y];
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
