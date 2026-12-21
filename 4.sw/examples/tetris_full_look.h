// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The full game's look (lab 21): sprites over tetris_game.h's cells, on HDMI.
// tetris_full.c names it as TETRIS_LOOK.
//
//   the piece  4 sprites, a block each. It glides to the wall between two
//              steps, and slides up and down
//   the ghost  4 more: where the piece will land. It lights up with the
//              music's notes
//   sparks     24, out of the columns that clear
//   scores     the best 5 as text, on the title and the end
//
// The field of the game stays as it was: a sprite only shows. When a piece
// locks, its blocks go into the cells, in the same place and colours.
//==========================================================================

#ifndef TETRIS_FULL_LOOK_H
#define TETRIS_FULL_LOOK_H

#include "hiscore.h"
#include "sprites.h"

#define BLOCK 32  // pixels: 4 x 2 cells

enum { IMG_BLOCK, IMG_GHOST, IMG_SPARK };
enum { PAL_PIECE, PAL_GHOST, PAL_SPARK };

// the sprites, front to back
#define SPARKS   24
#define S_PIECE  24
#define S_GHOST  28

// the 16 colours of the cells, as RGB444
static const uint16_t rgb444[16] = {0x000, 0x00a, 0x0a0, 0x0aa, 0xa00, 0xa0a, 0xa50, 0xaaa,
                                    0x555, 0x55f, 0x5f5, 0x5ff, 0xf55, 0xf5f, 0xff5, 0xfff};

static struct {
  uint32_t piece;       // which piece the sprites show
  int      x, y;        // where, in pixels
  int      sparks;      // frames left of them
  int      state;       // the game's, a frame ago
  int      table;       // the scores are due
  int      place;       // the new score's, -1: none
} look = {.state = -1, .place = -1};

static struct {
  int16_t x, y;    // 1/8 pixel
  int8_t  vx, vy;  // a frame
} spark[SPARKS];

//--------------------------------------------------------
// the images: a block as the cells draw it, its outline, a spark
//--------------------------------------------------------
static uint32_t image_pixel(uint32_t image, int x, int y) {
  if (image == IMG_SPARK) {
    int d = (x < 8 ? 7 - x : x - 8) + (y < 8 ? 7 - y : y - 8);
    return d < 3 ? 2 : (d < 8 ? 1 : 0);
  }
  if (x >= BLOCK || y >= BLOCK) {
    return 0;
  }
  int edge = (y < 2 || x >= BLOCK - 2);
  if (image == IMG_BLOCK) {
    return edge ? 2 : 1;
  }
  return edge || y >= BLOCK - 2 || x < 2;
}

static void look_init(void) {
  for (uint32_t i = 0; i < 32; i++) {
    spr_off(i);
  }
  for (uint32_t m = IMG_BLOCK; m <= IMG_SPARK; m++) {
    for (int p = 0; p < 4096; p++) {
      spr_pixel(m, (uint32_t)p & 63u, (uint32_t)p >> 6, image_pixel(m, p & 63, p >> 6));
    }
  }
  spr_colour(PAL_SPARK, 1, rgb444[YELLOW]);
  spr_colour(PAL_SPARK, 2, rgb444[WHITE]);
  hiscore_load();
}

//--------------------------------------------------------
// the piece and its ghost
//--------------------------------------------------------
// 4 sprites from n on, the piece's blocks, its box at pixel (x, y)
static void blocks_show(uint32_t n, int x, int y, uint32_t image, uint32_t palette) {
  for (int i = 0; i < 16; i++) {
    if (piece_cell(piece.type, piece.rot, i & 3, i >> 2)) {
      spr_move(n, x + BLOCK * (i & 3), y + BLOCK * (i >> 2));
      spr_on(n, image, palette);
      n++;
    }
  }
}

// half of the way there each frame
static int slide(int now, int to) {
  int d = to - now;
  return (d > -4 && d < 4) ? to : now + d / 2;
}

static int field_y(int y) {
  return 16 * (int)screen.row0 + BLOCK * (y - (int)screen.ytop);
}

static void piece_show(void) {
  int      dir = piece.side ? -1 : 1, land = piece.x;
  uint32_t id  = game.pieces + ((uint32_t)game.lives << 24) + (game.games << 28);
  int      x = BLOCK * piece.x, y = field_y(piece.y);
  if (fits(piece.rot, piece.x + dir, piece.y)) {  // on its way: the part of a step
    x += dir * (BLOCK * game.fall_count / fall_frames());
  }
  if (id != look.piece) {  // a new piece: at once, in its colours
    look.piece = id;
    look.x     = x;
    look.y     = y;
    spr_colour(PAL_PIECE, 1, rgb444[block_fill[piece.type + 1]]);
    spr_colour(PAL_PIECE, 2, rgb444[block_edge[piece.type + 1]]);
  }
  look.x = slide(look.x, x);
  look.y = slide(look.y, y);
  blocks_show(S_PIECE, look.x, look.y, IMG_BLOCK, PAL_PIECE);
  while (fits(piece.rot, land + dir, piece.y)) {
    land += dir;
  }
  spr_colour(PAL_GHOST, 1, rgb444[song_keys() ? LIGHT_GREY : DARK_GREY]);
  blocks_show(S_GHOST, BLOCK * land, field_y(piece.y), IMG_GHOST, PAL_GHOST);
}

//--------------------------------------------------------
// the sparks: out of n full columns, down in an arc
//--------------------------------------------------------
static void look_burst(int n) {
  int col = 0;
  for (int i = 0; i < SPARKS; i++) {
    do {  // the next full column
      col = (col + 1) % FW;
    } while (!full[col]);
    spark[i].x  = (int16_t)(8 * (BLOCK * col + 8));
    spark[i].y  = (int16_t)(8 * field_y(TOP + i * 22 / SPARKS));
    spark[i].vx = (int8_t)((i * 37 % 64) - 32);  // spread, the same each time
    spark[i].vy = (int8_t)(-(i * 23 % 40));
  }
  look.sparks = 40 + 5 * n;
}

static void sparks_show(void) {
  if (look.sparks == 0) {
    return;
  }
  look.sparks--;
  for (uint32_t i = 0; i < SPARKS; i++) {
    spark[i].x = (int16_t)(spark[i].x + spark[i].vx);
    spark[i].y = (int16_t)(spark[i].y + spark[i].vy);
    spark[i].vy += 2;
    spr_move(i, spark[i].x / 8, spark[i].y / 8);
    if (look.sparks) {
      spr_on(i, IMG_SPARK, PAL_SPARK);
    }
    else {
      spr_off(i);
    }
  }
}

//--------------------------------------------------------
// the scores: text over empty blocks, cell rows 36 to 42
//--------------------------------------------------------
#define TABLE_ROW 36u

static void look_end(void) {
  look.place = hiscore_add(game.score);
}

static void table_draw(void) {
  put_text(TABLE_ROW * screen.cols + 74u, "HIGH SCORES", LIGHT_CYAN);
  for (int i = 0; i < HI_N; i++) {
    uint32_t c  = (TABLE_ROW + 2u + (uint32_t)i) * screen.cols + 75u;
    uint8_t  fg = (i == look.place) ? YELLOW : LIGHT_GREY;
    c           = put_num(c, (uint32_t)i + 1u, 1, fg);
    put_num(c + 2u, hi.score[i], 6, fg);
  }
}

// each frame, first: the vertical blank has just begun
static void look_frame(void) {
  if (game.state == S_PLAY || game.state == S_PAUSE) {
    piece_show();
  }
  else {
    for (uint32_t n = S_PIECE; n < 32u; n++) {
      spr_off(n);
    }
  }
  sparks_show();
  if (look.table) {  // the frame after the title's or the end's blocks
    look.table = 0;
    table_draw();
  }
  if (game.state != look.state) {
    look.state = game.state;
    look.table = (game.state == S_TITLE || game.state == S_END);
    for (int y = 17; y <= BOTTOM; y++) {  // the text's blocks: draw them again
      for (int i = 0; i < FW / 2; i++) {
        shown[y][i] = B_UNKNOWN * 0x11;
      }
    }
  }
}

#endif  // TETRIS_FULL_LOOK_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
