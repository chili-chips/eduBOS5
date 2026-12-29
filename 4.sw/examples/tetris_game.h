// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// TetriSaraj's game, for the programs that run it: tetris.c, on bare
// metal (1.labs/08.TetriSaraj-Bare); tetris_rtos.c, on FreeRTOS
// (1.labs/09.TetriSaraj-RTOS); tetris_sb.c, with lab 19's Sound Blaster
// (1.labs/19.soundblaster/LAB_9---TetriSaraj); tetris_full.c, with sprites
// too (1.labs/21.TetriSaraj-Full). The pieces enter from the
// left or the right side, at random, and "fall" sideways to the wall in
// the middle. Its game logic (rotation, the fit test) follows javidx9's
// Code-It-Yourself Tetris (OneLoneCoder, github.com/OneLoneCoder/Javidx9);
// this is new code. A full column (a "line") clears.
//
// The field: 40 x 24 blocks; row 0 and row 23 are walls, so are columns
// 19 and 20. A block is a few cells of the text screen (video.h), its own
// glyphs drawn at the start: 4 x 2 cells (32 x 32 pixels) on HDMI, 2 x 1
// cells (16 x 16) on the LCD. The top row of the screen is the status line.
//
// Here: the field, the pieces, the sound, the screen, the game, the
// inputs, and a frame (frame_poll). The program calls them: in a superloop
// (tetris.c) or from tasks (tetris_rtos.c). It defines input(), where the
// pollers' actions go.
//
// Controls:
//   rocker    the 5-way rocker module: up/down: move; left/right: toward
//             the wall; MID (pressed in): rotate; SET: drop; RST: start,
//             pause. Its pins from the reset on
//   gamepad   the DS2, once g gives it the pins: as the rocker, with
//             CROSS or CIRCLE: rotate; SQUARE or TRIANGLE: drop; START
//   console   w s (or the arrows): move; a d: toward the wall; r or x:
//             rotate; space: drop; Enter or p: start, pause; 0: the next
//             game with the fixed seed (the same pieces every time);
//             m: the music off or on; g: the gamepad on or off
//   buttons   S1: the volume down, S2: up
//
// The rocker and the DS2 share pins 17-20 (csr.gamepad.ctrl.ds2): one at a
// time. They start with the rocker, all inputs: a plugged-in rocker is
// never driven. g hands them to the gamepad, if one answers.
//==========================================================================

#ifndef TETRIS_GAME_H
#define TETRIS_GAME_H

#include "edusoc.h"
#include "audio.h"
#include "gamepad.h"
#include "video.h"

//--------------------------------------------------------
// the field
//--------------------------------------------------------
#define FW     40  // blocks across
#define FH     24  // blocks down, with the top and bottom walls
#define WALL_L 19  // the wall in the middle: columns 19 and 20
#define WALL_R 20
#define TOP    1  // the rows a piece may use: 1..22
#define BOTTOM 22

// block IDs: 0 empty, 1..7 the pieces (I T O Z S L J), 8 spare, 9 wall,
// 15 a full column, flashing before it clears
#define B_EMPTY 0
#define B_WALL  9
#define B_FLASH 15

// two blocks a byte, 4 bits each (an ID is 0..15): x even in the low half,
// x odd in the high half. Half the bytes of a byte a block (480 each, not
// 960), for a shift and a mask at each access
#define B_UNKNOWN 14  // shown: not drawn yet (an ID the field never holds)

typedef uint8_t well_t[FH][FW / 2];

static well_t field;
static well_t shown;  // what the screen shows

// one call each, not inlined: smaller code, a few clocks more an access
__attribute__((noinline)) static uint8_t get(const well_t w, int x, int y) {
  return (uint8_t)((w[y][x >> 1] >> ((x & 1) * 4)) & 15);
}

__attribute__((noinline)) static void put(well_t w, int x, int y, uint8_t id) {
  uint8_t *b = &w[y][x >> 1];
  int      s = (x & 1) * 4;
  *b         = (uint8_t)((*b & ~(15 << s)) | ((id & 15) << s));
}

// every block the same: both halves of every byte at once
static void well_fill(well_t w, uint8_t id) {
  for (int y = 0; y < FH; y++) {
    for (int i = 0; i < FW / 2; i++) {
      w[y][i] = (uint8_t)(id * 0x11);
    }
  }
}

// empty, inside the walls: the top and bottom rows, the middle columns
static void field_reset(void) {
  well_fill(field, B_EMPTY);
  for (int x = 0; x < FW; x++) {
    put(field, x, 0, B_WALL);
    put(field, x, FH - 1, B_WALL);
  }
  for (int y = TOP; y <= BOTTOM; y++) {
    put(field, WALL_L, y, B_WALL);
    put(field, WALL_R, y, B_WALL);
  }
}

//--------------------------------------------------------
// the pieces
//--------------------------------------------------------
// the 7 pieces, a 4 x 4 box each, bit i the cell (x, y) with i = 4y + x
static const uint16_t piece_bits[7] = {
    0x000f,  // I: 1111 / 0000 / 0000 / 0000 (each row: x = 0 on the left)
    0x0464,  // T: 0010 / 0110 / 0010 / 0000
    0x0660,  // O: 0000 / 0110 / 0110 / 0000
    0x0264,  // Z: 0010 / 0110 / 0100 / 0000
    0x0462,  // S: 0100 / 0110 / 0010 / 0000
    0x0622,  // L: 0100 / 0100 / 0110 / 0000
    0x0644,  // J: 0010 / 0010 / 0110 / 0000
};
static const char piece_name[7] = {'I', 'T', 'O', 'Z', 'S', 'L', 'J'};

// the cell (x, y) of piece t turned r times by 90 degrees (TetriSaraj's
// Rotate): bit start + x * dx + y * dy of the piece as drawn above
static const int8_t turns[4][3] = {
    {0, 1, 4},     // 0 turns: start, dx, dy
    {12, -4, 1},   // 1
    {15, -1, -4},  // 2
    {3, 4, -1},    // 3
};

static int piece_cell(int t, int r, int x, int y) {
  const int8_t *k = turns[r & 3];
  return (piece_bits[t] >> (k[0] + x * k[1] + y * k[2])) & 1;
}

// the piece in play, and the next one
static struct {
  int type, rot;  // 0..6 (piece_bits), turns
  int x, y;       // its box's top left block
  int side;       // 1: from the right
  int next;       // the next piece's type
} piece;

// each block of the piece, turned r times, at (x0, y0): with id >= 0,
// put there; returns the blocks that are taken or off the field
static int piece_blocks(int r, int x0, int y0, int id) {
  int taken = 0;
  for (int i = 0; i < 16; i++) {
    int x = x0 + (i & 3), y = y0 + (i >> 2);
    if (!piece_cell(piece.type, r, i & 3, i >> 2)) {
      continue;
    }
    if (id >= 0) {
      put(field, x, y, (uint8_t)id);
    }
    else if (x < 0 || x >= FW || y < 0 || y >= FH || get(field, x, y) != B_EMPTY) {
      taken++;
    }
  }
  return taken;
}

// does the piece fit, turned r times, at (x, y)?
static int fits(int r, int x, int y) {
  return piece_blocks(r, x, y, -1) == 0;
}

// the piece in the field: id, or 0 to take it out again
static void stamp(int id) {
  piece_blocks(piece.rot, piece.x, piece.y, id);
}

//--------------------------------------------------------
// the game's state
//--------------------------------------------------------
enum { S_TITLE, S_PLAY, S_PAUSE, S_FLASH, S_OVER, S_END };

static struct {
  int      state;
  uint32_t score, lines, pieces, games;
  int      lives;
  int      fall_count;  // frames since the last step
  int      wait_count;  // frames left of a pause screen
  int      seed_fixed;  // the next game with FIXED_SEED
  int      status_dirty;
} game;

static uint8_t  full[FW];  // the columns that clear
static uint32_t rng = 1;

// the rocker's keys and the gamepad's buttons, as GAMEPAD_* bits
typedef struct {
  uint32_t last;   // down at the last look
  uint32_t rep_t;  // the next repeat of a held direction
} keys_t;

static keys_t rocker_keys, pad_keys;

// the volume, 0 (off) to VOL_MAX: S1 down, S2 up. The sound header sets
// the start (sound_init) and applies it (sound_feed)
#define VOL_MAX 8
static volatile int volume;

#define FIXED_SEED   0x2026edb5u
#define LIVES        3
#define LEVEL_PIECES 50  // a new level, a faster fall, every 50 pieces

// xorshift32, as TetriSaraj: never 0 once it is not 0
static uint32_t rand32(void) {
  rng ^= rng << 13;
  rng ^= rng >> 17;
  rng ^= rng << 5;
  return rng;
}

// frames a step takes: 45 (0.75 s) at first, 3 fewer each level, down to 27
static int fall_frames(void) {
  uint32_t level = game.pieces / LEVEL_PIECES;
  return 45 - 3 * (int)(level < 6 ? level : 6);
}

//--------------------------------------------------------
// the sound: the header the program names in TETRIS_SOUND, before it
// includes this one. Default: the synth on eduSOC's I2S (tetris_sound.h).
// The Sound Blaster of lab 19: tetris_sb.h
//--------------------------------------------------------
#ifndef TETRIS_SOUND
#define TETRIS_SOUND "tetris_sound.h"
#endif
#include TETRIS_SOUND

//--------------------------------------------------------
// the look: a program with sprites names its header in TETRIS_LOOK
// (tetris_full.c). Default: the piece in the cells, no effects
//--------------------------------------------------------
#ifdef TETRIS_LOOK
#define PIECE_IN_CELLS 0
static void look_init(void);    // at the start
static void look_frame(void);   // each frame, before the cells
static void look_burst(int n);  // n columns clear: full[]
static void look_end(void);     // the last life is lost
#else
#define PIECE_IN_CELLS 1
static inline void look_init(void) {}
static inline void look_frame(void) {}
static inline void look_burst(int n) {
  (void)n;
}
static inline void look_end(void) {}
#endif

//--------------------------------------------------------
// the screen: a block is bw x bh cells
//--------------------------------------------------------
static struct {
  uint32_t hdmi;        // 1: HDMI, 0: the LCD
  uint32_t cols;        // cells a row
  uint32_t bw, bh;      // a block, in cells
  uint32_t col0, row0;  // the field's top left cell
  uint32_t ytop, ybot;  // the field rows shown
  uint32_t help_row;    // LCD: the controls under the field; 0: none
} screen;

// our glyphs, among the free ones (0x80-0xff)
#define G_T    0x80  // the top 2 pixel rows: a block's top edge
#define G_TR   0x81  // the top edge and the right 2 pixels
#define G_R    0x82  // the right 2 pixels
#define G_DOT  0x83  // one pixel, top right: an empty block
#define G_MINI 0x90  // 0x90-0x9f: 4 small blocks one above the other, bit 0 the top

// a block's colours by its ID: the fill, and the edge (top and right).
// TetriSaraj's colours, from the 16 of video.h: green, blue, red, yellow,
// purple, pink, orange; the wall grey; a full column white
static const uint8_t block_fill[16] = {
    BLACK,      LIGHT_GREEN, LIGHT_BLUE, LIGHT_RED,  YELLOW,     MAGENTA,    LIGHT_MAGENTA, BROWN,
    LIGHT_CYAN, LIGHT_GREY,  LIGHT_CYAN, LIGHT_CYAN, LIGHT_CYAN, LIGHT_CYAN, LIGHT_CYAN,    WHITE};
static const uint8_t block_edge[16] = {DARK_GREY, GREEN, BLUE, RED,       BROWN, BLUE,
                                       MAGENTA,   RED,   CYAN, DARK_GREY, CYAN,  CYAN,
                                       CYAN,      CYAN,  CYAN, LIGHT_GREY};

// the block size and the field's place: HDMI or the LCD
static void screen_layout(void) {
  screen.hdmi = (CSR(csr.video.info) & CSR__VIDEO__INFO__HDMI_bm) != 0;
  screen.cols = video_cols();
  if (screen.hdmi) {  // 160 x 45 cells: blocks of 4 x 2, rows 1..22 of the field
    screen.bw = 4, screen.bh = 2, screen.col0 = 0, screen.row0 = 1;
    screen.ytop = TOP, screen.ybot = BOTTOM, screen.help_row = 0;
  }
  else {  // 100 x 30 cells: blocks of 2 x 1, all 24 rows, the controls below
    screen.bw = 2, screen.bh = 1, screen.col0 = 10, screen.row0 = 2;
    screen.ytop = 0, screen.ybot = FH - 1, screen.help_row = 27;
  }
}

static void glyphs_init(void) {
  uint8_t g[4][16], m[16];
  for (int y = 0; y < 16; y++) {
    g[0][y] = (y < 2) ? 0xff : 0x00;   // G_T
    g[1][y] = (y < 2) ? 0xff : 0x03;   // G_TR
    g[2][y] = 0x03;                    // G_R
    g[3][y] = (y == 0) ? 0x01 : 0x00;  // G_DOT
  }
  for (int i = 0; i < 4; i++) {
    video_glyph((uint8_t)(G_T + i), g[i]);
  }
  for (int k = 0; k < 16; k++) {
    for (int y = 0; y < 16; y++) {
      m[y] = ((k >> (y / 4)) & 1) && (y % 4 != 3) ? 0x7e : 0x00;
    }
    video_glyph((uint8_t)(G_MINI + k), m);
  }
}

static inline uint32_t cell(uint8_t g, uint8_t fg, uint8_t bg) {
  return ((uint32_t)bg << 12) | ((uint32_t)fg << 8) | g;
}

// a cell's glyph: [a piece or wall][the top row][the right column]
static const uint8_t glyph[2][2][2] = {
    {{0, 0}, {0, G_DOT}},     // empty: a dot, top right
    {{0, G_R}, {G_T, G_TR}},  // taken: the top and right edges
};

// one block of the field on the screen
static void draw_block(uint32_t x, uint32_t y, uint8_t id) {
  uint32_t i = (screen.row0 + (y - screen.ytop) * screen.bh) * screen.cols + screen.col0 +
               x * screen.bw;
  uint8_t bg = block_fill[id & 15], fg = block_edge[id & 15];
  for (uint32_t cy = 0; cy < screen.bh; cy++, i += screen.cols) {
    for (uint32_t cx = 0; cx < screen.bw; cx++) {
      uint8_t g     = glyph[id != B_EMPTY][cy == 0][cx == screen.bw - 1];
      VCELL[i + cx] = cell(g, fg, bg);
    }
  }
}

// every block that changed, in the blanking. A byte holds two blocks:
// the bits that differ from shown tell which to draw
static void render(void) {
  int on = PIECE_IN_CELLS && (game.state == S_PLAY || game.state == S_PAUSE);
  if (on) {
    stamp(piece.type + 1);
  }
  for (uint32_t y = screen.ytop; y <= screen.ybot; y++) {
    for (uint32_t i = 0; i < FW / 2; i++) {
      uint8_t f = field[y][i], d = f ^ shown[y][i];
      if (d & 0x0f) {
        draw_block(2 * i, y, f & 15);
      }
      if (d & 0xf0) {
        draw_block(2 * i + 1, y, f >> 4);
      }
      shown[y][i] = f;
    }
  }
  if (on) {
    stamp(B_EMPTY);
  }
}

// text into the status line from column c; returns the column after it
static uint32_t put_text(uint32_t c, const char *s, uint8_t fg) {
  while (*s) {
    VCELL[c++] = cell((uint8_t)*s++, fg, BLACK);
  }
  return c;
}

static uint32_t put_num(uint32_t c, uint32_t v, int digits, uint8_t fg) {
  char b[11];
  b[digits] = 0;
  for (int i = digits - 1; i >= 0; i--) {
    b[i] = (char)('0' + v % 10);
    v /= 10;
  }
  return put_text(c, b, fg);
}

// the status line in play: the score, the lines, the lives, the next piece
static uint32_t put_status(uint32_t c) {
  c = put_text(c, " SCORE ", LIGHT_GREY);
  c = put_num(c, game.score, 6, WHITE);
  c = put_text(c, "  LINES ", LIGHT_GREY);
  c = put_num(c, game.lines, 3, WHITE);
  c = put_text(c, "  LIVES ", LIGHT_GREY);
  for (int i = 0; i < LIVES; i++) {
    VCELL[c++] = cell(VIDEO_HEART, i < game.lives ? LIGHT_RED : DARK_GREY, BLACK);
  }
  c = put_text(c, "  NEXT ", LIGHT_GREY);
  // the next piece as it will enter (turned 3 times), small: a column a cell
  for (int x = 0; x < 4; x++) {
    int m = 0;
    for (int y = 0; y < 4; y++) {
      m |= piece_cell(piece.next, 3, x, y) << y;
    }
    VCELL[c++] = cell((uint8_t)(G_MINI + m), block_fill[piece.next + 1], BLACK);
  }
  if (game.state == S_PAUSE) {
    c = put_text(c, "  PAUSED", YELLOW);
  }
  else if (game.state == S_END) {
    c = put_text(c, "  START: again", YELLOW);
  }
  return c;
}

// the status line: the title's line, or the game's, to the field's width
static void draw_status(void) {
  uint32_t c = screen.col0, end = screen.col0 + FW * screen.bw;
  if (game.state == S_TITLE) {
    c = put_text(c, " TetriSaraj on eduSOC: press RST or Enter (g: the gamepad)", YELLOW);
  }
  else {
    c = put_status(c);
  }
  while (c < end) {
    VCELL[c++] = cell(' ', WHITE, BLACK);
  }
}

static void draw_help(void) {
  static const char *const help[3] = {
      "Rocker: up/down move, left/right to the wall, MID rotate, SET drop, RST start. S1 S2: volume",
      "Console: w s a d or arrows, r rotate, space drop, Enter start, g gamepad, 0 fixed seed, m music",
      "Pieces come from both sides and fall to the middle wall. Fill a column to clear it."};
  if (screen.help_row == 0) {
    return;
  }
  for (uint32_t r = 0; r < 3; r++) {
    put_text((screen.help_row + r) * screen.cols + 2, help[r], r == 2 ? LIGHT_CYAN : DARK_GREY);
  }
}

//--------------------------------------------------------
// pictures in blocks: TetriSaraj's title, game over and end screens
//--------------------------------------------------------
// the letters, 3 x 5 blocks each: 15 bits, the top row in bits 14-12
static const struct {
  char     ch;
  uint16_t bits;
} font[] = {
    {'A', 0x2bed},  // 010 101 111 101 101
    {'D', 0x6b6e},  // 110 101 101 101 110
    {'E', 0x79a7},  // 111 100 110 100 111
    {'G', 0x396b},  // 011 100 101 101 011
    {'H', 0x5bed},  // 101 101 111 101 101
    {'I', 0x7497},  // 111 010 010 010 111
    {'J', 0x126a},  // 001 001 001 101 010
    {'M', 0x5fed},  // 101 111 111 101 101
    {'N', 0x6b6d},  // 110 101 101 101 101
    {'O', 0x2b6a},  // 010 101 101 101 010
    {'R', 0x6bad},  // 110 101 110 101 101
    {'S', 0x388e},  // 011 100 010 001 110
    {'T', 0x7492},  // 111 010 010 010 010
    {'V', 0x5b6a},  // 101 101 101 101 010
    {'!', 0x2482},  // 010 010 010 000 010
};

static uint16_t letter(char ch) {
  for (unsigned i = 0; i < sizeof(font) / sizeof(font[0]); i++) {
    if (font[i].ch == ch) {
      return font[i].bits;
    }
  }
  return 0;
}

// a word from block (x, y), a colour a letter from colours (cycled)
static void draw_word(int x, int y, const char *s, const uint8_t *colours, int n) {
  for (int k = 0; s[k]; k++, x += 4) {
    uint16_t b = letter(s[k]);
    for (int r = 0; r < 5; r++) {
      for (int c = 0; c < 3; c++) {
        if ((b >> (14 - 3 * r - c)) & 1) {
          put(field, x + c, y + r, colours[k % n]);
        }
      }
    }
  }
}

// TetriSaraj's heart: 11 x 9 blocks, a black outline on the background
static void draw_heart(int x0, int y0, uint8_t colour) {
  static const uint16_t rows[9] = {0x18c, 0x252, 0x421, 0x401, 0x202, 0x104, 0x088, 0x050, 0x020};
  static const uint16_t fill[9] = {0x000, 0x18c, 0x3de, 0x3fe, 0x1fc, 0x0f8, 0x070, 0x020, 0x000};
  for (int y = 0; y < 9; y++) {
    for (int x = 0; x < 11; x++) {
      uint16_t bit = (uint16_t)(1u << (10 - x));
      if (rows[y] & bit) {
        put(field, x0 + x, y0 + y, B_EMPTY);
      }
      else if (fill[y] & bit) {
        put(field, x0 + x, y0 + y, colour);
      }
    }
  }
}

static void draw_title(void) {
  static const uint8_t blue[1] = {2}, orange[1] = {7}, green[1] = {1};
  well_fill(field, B_EMPTY);
  draw_word(0, 4, "TETRI", blue, 1);
  draw_word(20, 4, "SARAJ", orange, 1);
  draw_word(10, 13, "START", green, 1);
}

static void draw_over(void) {
  static const uint8_t c[4] = {3, 1, 2, 4};
  well_fill(field, B_WALL);
  draw_word(2, 2, "GAME", c, 4);
  draw_word(22, 2, "OVER", c, 4);
  for (int i = 0; i < LIVES; i++) {
    draw_heart(2 + 12 * i, 11, i < game.lives ? 3 : B_WALL);
  }
}

static void draw_end(void) {
  static const uint8_t red[1] = {3};
  well_fill(field, B_EMPTY);
  draw_word(4, 8, "THE", red, 1);
  draw_word(20, 8, "END!", red, 1);
}

//--------------------------------------------------------
// the game
//--------------------------------------------------------
static void game_over(void);

// the next piece in: its side and row at random; a new next piece
static void piece_enter(void) {
  piece.type        = piece.next;
  piece.next        = (int)(rand32() % 7);
  piece.side        = (int)(rand32() & 1);
  piece.y           = 2 + (int)(rand32() % 18);
  piece.rot         = 3;
  piece.x           = piece.side ? FW - 4 : 0;
  rocker_keys.rep_t = cycles() + 200u * 1000u * CLK_MHZ;  // a held direction waits again
  pad_keys.rep_t    = rocker_keys.rep_t;
  game.fall_count   = 0;
  game.status_dirty = 1;
}

// the console's line for it: "piece 3: S L y18"
static void piece_log(void) {
  uart_puts("piece ");
  uart_putdec(game.pieces + 1);
  uart_puts(": ");
  uart_putc(piece_name[piece.type]);
  uart_puts(piece.side ? " R y" : " L y");
  uart_putdec((uint32_t)piece.y);
  uart_puts("\n");
}

// the next piece enters; if it has no room, the game is over
static void spawn(void) {
  piece_enter();
  piece_log();
  if (!fits(piece.rot, piece.x, piece.y)) {
    game_over();
  }
}

// the game's seed: the fixed one (the 0 key), or the cycle counter's mix
static void seed_pick(void) {
  if (game.seed_fixed) {
    rng = FIXED_SEED;
  }
  else {
    rng ^= cycles();
    if (rng == 0) {
      rng = FIXED_SEED;
    }
  }
  game.seed_fixed = 0;
}

// the song, picked by the seed before any piece is drawn from it: the
// pieces stay the same (and the fixed seed's song too)
static void song_pick(void) {
  song_start(rng % SONGS);
  uart_puts("tetris: music: ");
  uart_puts(song_name());
  uart_puts(mus_off ? " (off, m: on)\n" : "\n");
}

static void game_start(void) {
  seed_pick();
  game.games++;
  uart_puts("tetris: game ");
  uart_putdec(game.games);
  uart_puts(", seed ");
  uart_puthex(rng);
  uart_puts("\n");
  song_pick();
  game.score  = 0;
  game.lines  = 0;
  game.pieces = 0;
  game.lives  = LIVES;
  field_reset();
  piece.next = (int)(rand32() % 7);
  game.state = S_PLAY;
  sound_play(FX_START);
  spawn();
}

// a life lost: GAME OVER for 2 s, or THE END with none left
static void game_over(void) {
  game.lives--;
  game.status_dirty = 1;
  sound_play(FX_OVER);
  uart_puts("game over: lives ");
  uart_putdec((uint32_t)game.lives);
  uart_puts(", score ");
  uart_putdec(game.score);
  uart_puts("\n");
  if (game.lives > 0) {
    game.state      = S_OVER;
    game.wait_count = 120;  // 2 s
    draw_over();
  }
  else {
    game.state = S_END;
    draw_end();
    look_end();
  }
}

// the piece's side of the field: columns side_x0()..side_x1()
static int side_x0(void) {
  return piece.side ? WALL_R + 1 : 0;
}

static int side_x1(void) {
  return piece.side ? FW - 1 : WALL_L - 1;
}

// a full column of the field: rows TOP..BOTTOM all taken
static int column_full(int x) {
  for (int y = TOP; y <= BOTTOM; y++) {
    if (get(field, x, y) == B_EMPTY) {
      return 0;
    }
  }
  return 1;
}

// the full columns of the piece's side marked in full[]; returns how many
static int columns_mark(void) {
  int n = 0;
  for (int x = side_x0(); x <= side_x1(); x++) {
    full[x] = (uint8_t)column_full(x);
    n += full[x];
  }
  return n;
}

// n full columns: they flash, the score goes up
static void columns_flash(int n) {
  for (int x = side_x0(); x <= side_x1(); x++) {
    for (int y = TOP; full[x] && y <= BOTTOM; y++) {
      put(field, x, y, B_FLASH);
    }
  }
  game.lines += (uint32_t)n;
  game.score += (1u << n) * 20u;
  uart_puts("lines ");
  uart_putdec((uint32_t)n);
  uart_puts(": score ");
  uart_putdec(game.score);
  uart_puts("\n");
  sound_play(FX_LINE);
  look_burst(n);
  game.state      = S_FLASH;
  game.wait_count = 6;  // 0.1 s
}

// the piece stays where it is; full columns flash, then clear
static void lock(void) {
  stamp(piece.type + 1);
  game.pieces++;
  game.score++;
  int n             = columns_mark();
  game.status_dirty = 1;
  if (n == 0) {
    sound_play(game.pieces % LEVEL_PIECES ? FX_LOCK : FX_LEVEL);  // a new level: its sound
    spawn();
  }
  else {
    columns_flash(n);
  }
}

// the full columns go; the rest of that side moves one column to the wall
// for each, the outer columns become empty
static void collapse(void) {
  int x0 = side_x0(), x1 = side_x1();
  int dir = piece.side ? 1 : -1, dst = piece.side ? x0 : x1;
  for (int src = dst; src >= x0 && src <= x1; src += dir) {
    if (!full[src]) {
      for (int y = TOP; y <= BOTTOM; y++) {
        put(field, dst, y, get(field, src, y));
      }
      dst += dir;
    }
    full[src] = 0;
  }
  for (; dst >= x0 && dst <= x1; dst += dir) {
    for (int y = TOP; y <= BOTTOM; y++) {
      put(field, dst, y, B_EMPTY);
    }
  }
}

// toward the wall: +1 from the left, -1 from the right
static int fall_dir(void) {
  return piece.side ? -1 : 1;
}

// one step toward the wall; at the wall, the piece locks
static void fall(void) {
  if (fits(piece.rot, piece.x + fall_dir(), piece.y)) {
    piece.x += fall_dir();
  }
  else {
    lock();
  }
}

// straight to the wall, and lock
static void drop(void) {
  while (fits(piece.rot, piece.x + fall_dir(), piece.y)) {
    piece.x += fall_dir();
  }
  lock();
}

// up (-1) or down (+1), if there is room
static void shift(int d) {
  if (fits(piece.rot, piece.x, piece.y + d)) {
    piece.y += d;
  }
}

static void rotate(void) {
  if (fits(piece.rot + 1, piece.x, piece.y)) {
    piece.rot = (piece.rot + 1) & 3;
  }
}

//--------------------------------------------------------
// the inputs: each becomes an action. The pollers below hand it to
// input(), which the program defines: tetris.c acts on it at once,
// tetris_rtos.c passes it to its game task
//--------------------------------------------------------
enum { A_NONE, A_UP, A_DOWN, A_LEFT, A_RIGHT, A_ROT, A_DROP, A_START, A_SEED, A_MUSIC };

static void input(int a);

// START: a new game from the title or the end; a pause on or off in play
static void start_or_pause(void) {
  if (game.state == S_TITLE || game.state == S_END) {
    game_start();
  }
  else if (game.state == S_PLAY || game.state == S_PAUSE) {
    game.state        = (game.state == S_PLAY) ? S_PAUSE : S_PLAY;
    game.status_dirty = 1;
  }
}

// a move of the piece; toward the wall only, as in TetriSaraj
static void move(int a) {
  switch (a) {
    case A_UP:   shift(-1); break;
    case A_DOWN: shift(1); break;
    case A_LEFT:
      if (piece.side) {
        fall();
      }
      break;
    case A_RIGHT:
      if (!piece.side) {
        fall();
      }
      break;
    case A_ROT:  rotate(); break;
    case A_DROP: drop(); break;
    default:     break;
  }
}

// an action: the seed, the music and START in any state; a move in play
static void act(int a) {
  switch (a) {
    case A_SEED:
      game.seed_fixed = 1;
      uart_puts("tetris: the next game with the fixed seed\n");
      break;
    case A_MUSIC:
      mus_off = !mus_off;
      uart_puts(mus_off ? "tetris: music off\n" : "tetris: music on\n");
      break;
    case A_START: start_or_pause(); break;
    default:
      if (game.state == S_PLAY) {
        move(a);
      }
      break;
  }
}

// the console: a key, or an arrow (ESC [ A..D, or ESC O A..D)
static const struct {
  char    key;
  uint8_t a;
} keys[]                       = {{'w', A_UP},     {'s', A_DOWN},  {'a', A_LEFT}, {'d', A_RIGHT},
                                  {'r', A_ROT},    {'x', A_ROT},   {' ', A_DROP}, {'\r', A_START},
                                  {'\n', A_START}, {'p', A_START}, {'0', A_SEED}, {'m', A_MUSIC}};
static const uint8_t arrows[4] = {A_UP, A_DOWN, A_RIGHT, A_LEFT};  // A, B, C, D

static int esc;   // 0, 1 after ESC, 2 after ESC [ or ESC O
static int last;  // the key before: a CR LF is one Enter

static int key_action(int c) {
  for (unsigned i = 0; i < sizeof(keys) / sizeof(keys[0]); i++) {
    if (keys[i].key == c) {
      return keys[i].a;
    }
  }
  return A_NONE;
}

static void pad_switch(void);

// one byte from the console; g switches the gamepad port here, where the
// gamepad is polled
static void console_key(int c) {
  int a = A_NONE, cr_lf = (last == '\r' && c == '\n');
  last = c;
  if (cr_lf) {
    return;
  }
  if (esc == 1) {
    esc = (c == '[' || c == 'O') ? 2 : 0;
    if (esc == 2) {
      return;
    }
  }
  if (esc == 2) {
    esc = 0;
    if (c >= 'A' && c <= 'D') {
      a = arrows[c - 'A'];
    }
  }
  else if (c == 27) {
    esc = 1;
  }
  else if (c == 'g') {
    pad_switch();
  }
  else {
    a = key_action(c);
  }
  input(a);
}

// the buttons: the volume, S1 down, S2 up, as they go down
static uint32_t btn_last;

static void buttons_poll(void) {
  uint32_t b    = CSR(csr.gpio.btn) & (CSR__GPIO__BTN__S1_bm | CSR__GPIO__BTN__S2_bm);
  uint32_t down = b & ~btn_last;
  btn_last      = b;
  if (down == 0) {
    return;
  }
  if ((down & CSR__GPIO__BTN__S1_bm) && volume > 0) {
    volume--;
  }
  if ((down & CSR__GPIO__BTN__S2_bm) && volume < VOL_MAX) {
    volume++;
  }
  uart_puts("tetris: volume ");
  uart_putdec((uint32_t)volume);
  uart_puts(" of ");
  uart_putdec(VOL_MAX);
  uart_puts("\n");
}

// The gamepad port: the rocker's keys and the DS2's buttons give the same
// actions, as they go down; a held direction repeats after 200 ms, every
// 60 ms. The rocker is read every pass, the DS2 (once it has the pins)
// every 4 ms
#define PAD_POLL_MS     4   // a DS2 poll every 4 ms ...
#define PAD_QUIET_MS    13  // ... in the first 13 ms of a frame: none near the blanking
#define REPEAT_MS       200
#define REPEAT_EVERY_MS 60
#define DIRS            (GAMEPAD_UP | GAMEPAD_DOWN | GAMEPAD_LEFT | GAMEPAD_RIGHT)

static int               pad_on;    // 1: the DS2 has pins 17-20
static uint32_t          pad_t;     // the DS2's last poll
static volatile uint32_t frame;     // the frame drawn last (csr.video.frame)
static volatile uint32_t frame_t0;  // when it began: the gamepad's quiet time

static int pad_action(uint32_t b) {
  static const struct {
    uint16_t bits;
    uint8_t  a;
  } map[] = {{GAMEPAD_UP, A_UP},
             {GAMEPAD_DOWN, A_DOWN},
             {GAMEPAD_LEFT, A_LEFT},
             {GAMEPAD_RIGHT, A_RIGHT},
             {GAMEPAD_CROSS | GAMEPAD_CIRCLE, A_ROT},
             {GAMEPAD_SQUARE | GAMEPAD_TRIANGLE, A_DROP},
             {GAMEPAD_START, A_START}};
  for (unsigned i = 0; i < sizeof(map) / sizeof(map[0]); i++) {
    if (b & map[i].bits) {
      return map[i].a;
    }
  }
  return A_NONE;
}

// the buttons now (GAMEPAD_* bits): an action for each new one, and the
// repeat of a held direction
static void keys_act(keys_t *k, uint32_t b, uint32_t now) {
  uint32_t down = b & ~k->last;
  for (uint32_t bit = 1; bit < 0x10000u; bit <<= 1) {
    if (down & bit) {
      input(pad_action(bit));
    }
  }
  if (down & DIRS) {
    k->rep_t = now + REPEAT_MS * 1000u * CLK_MHZ;
  }
  else if ((b & DIRS) && (int32_t)(now - k->rep_t) >= 0) {
    input(pad_action(b & DIRS));
    k->rep_t = now + REPEAT_EVERY_MS * 1000u * CLK_MHZ;
  }
  k->last = b;
}

// the rocker's keys as the DS2's buttons: up, down, left, right, MID, SET, RST
static void rocker_poll(void) {
  static const uint16_t as_pad[7] = {GAMEPAD_UP,    GAMEPAD_DOWN,   GAMEPAD_LEFT, GAMEPAD_RIGHT,
                                     GAMEPAD_CROSS, GAMEPAD_SQUARE, GAMEPAD_START};
  uint32_t              r = CSR(csr.gamepad.rocker), b = 0;
  for (int i = 0; i < 7; i++) {
    if (r & (1u << i)) {
      b |= as_pad[i];
    }
  }
  keys_act(&rocker_keys, b, cycles());
}

// the DS2's buttons, and its left stick as the D-pad; 0 if it did not answer
static int pad_read(uint32_t *b) {
  gamepad_t p;
  if (gamepad_poll(&p)) {
    return 0;
  }
  *b = p.buttons;
  *b |= (p.lx < 0x40) ? GAMEPAD_LEFT : (p.lx > 0xc0) ? GAMEPAD_RIGHT : 0;
  *b |= (p.ly < 0x40) ? GAMEPAD_UP : (p.ly > 0xc0) ? GAMEPAD_DOWN : 0;
  return 1;
}

// g: pins 17-20 to the DS2, or back to the rocker. Only on the user's word:
// driven, they would short a rocker's pressed key. A DS2 that does not
// answer at once gives them back
static void pad_switch(void) {
  pad_on = !pad_on;
  gamepad_drive(pad_on);
  if (pad_on) {
    gamepad_analog();
    if (!pad_read(&pad_keys.last)) {  // held buttons act only when pressed again
      pad_on = 0;
      gamepad_drive(0);
      uart_puts("tetris: no gamepad answers: the pins stay with the rocker\n");
      return;
    }
  }
  uart_puts(pad_on ? "tetris: gamepad on, pins 17-20\n" : "tetris: gamepad off: the rocker\n");
}

static void pad_poll(void) {
  uint32_t now = cycles(), b;
  rocker_poll();
  if (!pad_on || now - pad_t < PAD_POLL_MS * 1000u * CLK_MHZ ||
      now - frame_t0 > PAD_QUIET_MS * 1000u * CLK_MHZ) {
    return;
  }
  pad_t = now;
  if (pad_read(&b)) {  // no answer: the buttons as they were, none acts again
    keys_act(&pad_keys, b, now);
  }
}

//--------------------------------------------------------
// a frame: the game's clock
//--------------------------------------------------------
// a pause screen's frames counted down; 1 when they are over
static int wait_over(void) {
  return --game.wait_count == 0;
}

// play goes on with the next piece
static void play_on(void) {
  game.state = S_PLAY;
  spawn();
}

static void frame_step(void) {
  switch (game.state) {
    case S_PLAY:  // a step toward the wall when its frames are up
      if (++game.fall_count >= fall_frames()) {
        game.fall_count = 0;
        fall();
      }
      break;
    case S_FLASH:  // the full columns have flashed: they go
      if (wait_over()) {
        collapse();
        play_on();
      }
      break;
    case S_OVER:  // GAME OVER has been shown: the next life
      if (wait_over()) {
        field_reset();
        play_on();
      }
      break;
    default: break;
  }
}

// a new frame (csr.video.frame): the vertical blank has begun. Draw first,
// then play
static void frame_poll(void) {
  uint32_t f = CSR(csr.video.frame);
  if (f == frame) {
    return;
  }
  frame    = f;
  frame_t0 = cycles();
  look_frame();
  render();
  if (game.status_dirty) {
    game.status_dirty = 0;
    draw_status();
  }
  frame_step();
}

#ifdef TETRIS_LOOK
#include TETRIS_LOOK
#endif

//--------------------------------------------------------
// the start: the screen's layout, the devices, the title
//--------------------------------------------------------
static void hello_log(void) {
  uart_puts("\ntetris: TetriSaraj, ");
  uart_putdec(screen.cols);
  uart_putc('x');
  uart_putdec(video_rows());
  uart_puts(screen.hdmi ? " cells, HDMI, blocks of 4x2 cells\n"
                        : " cells, LCD, blocks of 2x1 cells\n");
  uart_puts("tetris: press RST (the rocker) or Enter; g: the DS2 gamepad\n");
}

static void tetris_init(void) {
  screen_layout();
  sound_init();
  glyphs_init();
  video_clear(BLACK);
  well_fill(shown, B_UNKNOWN);
  draw_help();
  game.state        = S_TITLE;
  game.status_dirty = 1;
  draw_title();
  look_init();
  hello_log();
  frame = CSR(csr.video.frame);
}

#endif  // TETRIS_GAME_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
