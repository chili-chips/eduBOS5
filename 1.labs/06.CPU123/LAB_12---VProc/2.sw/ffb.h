// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// CPU123 lab 12: a driver for the fake frame buffer of
// 1.labs/03.fake-frame-buffer: 40 x 30 tiles of 32 x 24 pixels, each tile
// one of 16 characters, each character's pixels in RGB444.
//
// Where it sits (byte addresses; the frame buffer's bus takes word
// addresses, so each is its word address times 4):
//   FFB_BASE + 4 * ({row, col})                  the map: a tile's character
//   FFB_BASE + 4 * (0x4000 | {id, py, px})       the charset: a pixel
//   STATUS                                       bit 0: vblank

#ifndef FFB_H
#define FFB_H

#include <stdint.h>

#define FFB_BASE   0x00000000u
#define FFB_STATUS 0x80000000u

#define FFB_COLS   40
#define FFB_ROWS   30
#define FFB_TILE_W 32
#define FFB_TILE_H 24
#define FFB_CHARS  16

void     ffb_set_tile(int row, int col, int id);
int      ffb_get_tile(int row, int col);
void     ffb_set_pixel(int id, int px, int py, uint32_t rgb444);
uint32_t ffb_get_pixel(int id, int px, int py);
int      ffb_in_vblank(void);
void     ffb_wait_vblank(void);  // to the start of the next blanking

#endif
