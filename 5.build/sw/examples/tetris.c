// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// TetriSaraj on bare metal (1.labs/08.TetriSaraj-Bare): the game of
// openXC7-TetriSaraj, ported to eduSOC. The pieces enter from the left or
// the right side, at random, and "fall" sideways to the wall in the middle.
// Its game logic (rotation, the fit test) follows javidx9's Code-It-Yourself
// Tetris (OneLoneCoder, github.com/OneLoneCoder/Javidx9); this is new code.
// A full column (a "line") clears.
//
// The field: 40 x 24 blocks; row 0 and row 23 are walls, so are columns
// 19 and 20. A block is a few cells of the text screen (video.h), its own
// glyphs drawn at the start: 4 x 2 cells (32 x 32 pixels) on HDMI, 2 x 1
// cells (16 x 16) on the LCD. The top row of the screen is the status line.
//
// A superloop, no interrupts:
//   - a new frame (csr.video.frame): draw the blocks that changed, while
//     the screen is in its vertical blank; then the frame's game step
//   - the inputs: the console, the buttons, the DS2 gamepad
//   - the sound: samples into the I2S FIFO while it has room: the effects,
//     and a traditional melody under them, picked by each game's seed
//
// Controls:
//   gamepad   D-pad up/down: move; toward the wall: one step; CROSS or
//             CIRCLE: rotate; SQUARE or TRIANGLE: drop; START: start, pause
//   console   w s (or the arrows): move; a d: toward the wall; r or x:
//             rotate; space: drop; Enter or p: start, pause; 0: the next
//             game with the fixed seed (the same pieces every time);
//             m: the music off or on
//   buttons   S1: up, S2: down, both together: rotate; the action comes when
//             they are released. Any of them starts a game
//
// make load APP=tetris (in 5.build).
//==========================================================================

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
#define TOP    1   // the rows a piece may use: 1..22
#define BOTTOM 22

// block IDs: 0 empty, 1..7 the pieces (I T O Z S L J), 8 spare, 9 wall,
// 15 a full column, flashing before it clears
#define B_EMPTY 0
#define B_WALL  9
#define B_FLASH 15

static uint8_t field[FH][FW];
static uint8_t shown[FH][FW];  // what the screen shows; 0xff: unknown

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

// the cell (x, y) of piece t turned r times by 90 degrees: the index into
// the piece as drawn above (TetriSaraj's Rotate)
static int piece_cell(int t, int r, int x, int y) {
  int i;
  switch (r & 3) {
    case 0: i = y * 4 + x; break;
    case 1: i = 12 + y - x * 4; break;
    case 2: i = 15 - y * 4 - x; break;
    default: i = 3 - y + x * 4; break;
  }
  return (piece_bits[t] >> i) & 1;
}

//--------------------------------------------------------
// the game's state
//--------------------------------------------------------
enum { S_TITLE, S_PLAY, S_PAUSE, S_FLASH, S_OVER, S_END };

static int      state;
static int      cur, rot, px, py, side;  // the piece: type, turns, place; side 1: from the right
static int      next;                    // the next piece's type
static uint32_t score, lines, pieces, games;
static int      lives;
static int      fall_count, wait_count;  // frames since the last step; of a pause screen
static uint8_t  full[FW];                // the columns that clear
static uint32_t rng = 1;
static uint32_t pad_last, pad_t, rep_t;  // the gamepad: its buttons, last poll, next repeat
static int      seed_fixed;
static int      status_dirty = 1;

#define FIXED_SEED 0x2026edb5u
#define LIVES      3

// xorshift32, as TetriSaraj: never 0 once it is not 0
static uint32_t rand32(void) {
  rng ^= rng << 13;
  rng ^= rng >> 17;
  rng ^= rng << 5;
  return rng;
}

// frames a step takes: 45 (0.75 s) at first, 3 fewer each 50 pieces, down to 27
static int fall_frames(void) {
  uint32_t level = pieces / 50;
  return 45 - 3 * (int)(level < 6 ? level : 6);
}

//--------------------------------------------------------
// the sound: a few notes for each effect, and the music under them
//--------------------------------------------------------
#define VOLUME 3000

typedef struct {
  uint16_t hz;  // 0: a rest
  uint16_t ms;
} note_t;

static const note_t snd_start[] = {{660, 70}, {880, 90}, {0, 5}, {0, 0}};
static const note_t snd_lock[]  = {{196, 25}, {0, 5}, {0, 0}};
static const note_t snd_line[]  = {{880, 60}, {1175, 60}, {1760, 120}, {0, 5}, {0, 0}};
static const note_t snd_over[]  = {{440, 150}, {330, 150}, {220, 300}, {0, 5}, {0, 0}};

static const note_t *snd_note;  // the note playing; 0: none
static uint32_t      snd_left, snd_step, snd_phase, snd_rate;

static void sound_play(const note_t *n) {
  snd_note = snd_rate ? n : 0;
  snd_left = 0;
}

// The music: a traditional love song (sevdalinka) of Bosnia and Herzegovina,
// looped while the game plays, in a voice of its own, quieter than the
// effects. A tone is a pitch (a semitone, from the table) and a length in
// sixteenths (in 32nds for a song that has 32nds): two bytes. The tunes
// alone, as Franjo Kuhač printed them in "Južno-slovjenske narodne
// popievke", vol. I, Zagreb, 1878
// (archive.org/details/juzno_slovjenske_narodne_popievke_1_knjiga_1878-fr_s_kuhac),
// at his metronome marks; ornaments (grace notes, mordents) left out.
#define MUSIC_VOLUME 1200  // a note's start; with an effect at most 4200: no clipping
#define DECAY_EVERY  128   // samples (2.7 ms): a note loses 1/64 of its level

enum { REST, C4, CS4, D4, DS4, E4, F4, FS4, G4, GS4, A4, AS4, B4, C5, CS5, D5, DS5, E5, F5 };
static const uint16_t tone_hz[] = {0,   262, 277, 294, 311, 330, 349, 370, 392, 415,
                                   440, 466, 494, 523, 554, 587, 622, 659, 698};

typedef struct {
  uint8_t pitch;  // REST, C4 .. F5
  uint8_t len;    // sixteenths (or 32nds: song_t.ms)
} tone_t;

// No. 141, "Što ću, majko?", from Sarajevo, page 111. Allegretto, a
// quarter at 92; bars of 5/4 and 4/4 (bar 2 as printed: 7 eighths); a bar a
// line (bars 1 and 3: two lines)
static const tone_t sto_cu_majko[] = {
    {E4, 4}, {E4, 2}, {A4, 2}, {A4, 1}, {G4, 1}, {F4, 2},
    {E4, 2}, {G4, 1}, {F4, 1}, {E4, 2}, {E4, 2},
    {E4, 2}, {A4, 2}, {G4, 1}, {F4, 1}, {D4, 2}, {E4, 2}, {E4, 2}, {REST, 2},
    {E4, 4}, {E4, 2}, {A4, 2}, {A4, 1}, {G4, 1}, {F4, 2},
    {E4, 2}, {G4, 1}, {F4, 1}, {E4, 2}, {E4, 2},
    {E4, 2}, {A4, 2}, {G4, 1}, {F4, 1}, {D4, 2}, {E4, 4}, {E4, 2}, {REST, 2},
};

// No. 159, "Toga još nije bilo" ("Od kako je Banjaluka postala"), from
// Banja Luka, page 125. Moderato, a quarter at 100, "con molto espressione";
// 4/4, one flat (D minor: C sharp below, D flat (CS5) in the run of bar 3);
// in 32nds, for its runs of 32nds; the mordent of bar 2 left out; a bar a
// line
static const tone_t banjaluka[] = {
    {G4, 12}, {A4, 4}, {AS4, 8}, {C5, 8},
    {D5, 8},  {C5, 8}, {AS4, 4}, {A4, 4}, {G4, 8},
    {F4, 16}, {F5, 13}, {E5, 1}, {D5, 1}, {CS5, 1},
    {C5, 20}, {REST, 12},
    {C5, 12}, {F4, 4}, {F4, 16},
    {G4, 12}, {A4, 4}, {AS4, 8}, {C5, 8},
    {D5, 8},  {C5, 8}, {AS4, 4}, {A4, 4}, {G4, 8},
    {F4, 13}, {G4, 1}, {F4, 1}, {E4, 1}, {D4, 8}, {CS4, 8},
    {D4, 20}, {REST, 12},
};

// No. 241, "Moja je šeftelija bolja" ("Ja pošetah šefteli sokakom"), from
// Bosnia (sung to Kuhač by Marija Čurić of Travnik), page 196. Larghissimo,
// an eighth at 92, "recitativo"; bars of 2/4 and 3/4, one flat; in 32nds;
// the last note's fermata held a quarter longer; a bar a line
static const tone_t seftelija[] = {
    {F4, 6},  {F4, 2},  {F4, 4},  {D5, 4},
    {C5, 6},  {AS4, 1}, {A4, 1},  {AS4, 4}, {A4, 4},
    {A4, 2},  {G4, 2},  {G4, 2},  {F4, 2},  {C5, 8}, {G4, 8},
    {F4, 6},  {F4, 2},  {F4, 4},  {AS4, 4},
    {C5, 6},  {A4, 2},  {A4, 2},  {G4, 2},  {G4, 2}, {F4, 2}, {F4, 6}, {F4, 2},
    {F4, 2},  {AS4, 2}, {AS4, 2}, {A4, 2},  {AS4, 2}, {A4, 2}, {A4, 2}, {G4, 2},
    {F4, 4},  {G4, 4},  {G4, 8},
    {G4, 24},
};

typedef struct {
  const char   *name;
  const tone_t *tone;
  uint32_t      n;
  uint32_t      ms;  // a length unit in ms: a sixteenth, 15000 / the quarter's mark (92: 163);
                    // a 32nd, 7500 / the quarter's mark (100: 75), 15000 / the eighth's (92: 163)
} song_t;

static const song_t songs[] = {
    {"Sto cu, majko?", sto_cu_majko, sizeof(sto_cu_majko) / sizeof(tone_t), 163},
    {"Od kako je Banjaluka postala", banjaluka, sizeof(banjaluka) / sizeof(tone_t), 75},
    {"Ja posetah (Moja je seftelija bolja)", seftelija, sizeof(seftelija) / sizeof(tone_t), 163},
};
#define SONGS (sizeof(songs) / sizeof(songs[0]))

static const song_t *mus;  // this game's song; 0: none
static uint32_t      mus_i, mus_left, mus_step, mus_phase, mus_level, mus_tick;
static int           mus_off;  // the m key: the music muted

static void music_start(const song_t *s) {
  mus      = s;
  mus_i    = 0;
  mus_left = 0;
}

// the music's next sample: a square wave whose level decays from the start
// of each note, a pluck: a note ends softer (a sixteenth at about 500, a
// longer one down to 63) and a repeated one is heard again
static int32_t music_sample(void) {
  if (mus_left == 0) {
    const tone_t *t = &mus->tone[mus_i];
    mus_i           = (mus_i + 1 < mus->n) ? mus_i + 1 : 0;
    mus_left        = snd_rate * (mus->ms * t->len) / 1000u;
    mus_step        = (((uint32_t)tone_hz[t->pitch] << 16) + snd_rate / 2) / snd_rate;
    mus_phase       = 0;
    mus_level       = t->pitch ? MUSIC_VOLUME : 0;
    mus_tick        = 0;
  }
  int32_t s = (mus_phase & 0x8000u) ? -(int32_t)mus_level : (int32_t)mus_level;
  mus_phase += mus_step;
  if (++mus_tick == DECAY_EVERY) {
    mus_tick = 0;
    mus_level -= mus_level >> 6;
  }
  mus_left--;
  return s;
}

// samples into the FIFO while it has room: the effect's voice plus the
// music's while the game plays (paused, the music waits where it is)
static void sound_feed(void) {
  int music = mus && !mus_off && snd_rate && (state == S_PLAY || state == S_FLASH);
  for (;;) {
    if (snd_note && snd_left == 0) {
      if (snd_note->ms == 0) {
        snd_note = 0;
      }
      else {
        snd_left  = snd_rate * snd_note->ms / 1000u;
        snd_step  = ((uint32_t)snd_note->hz << 16) / snd_rate;
        snd_phase = 0;
      }
    }
    if (!snd_note && !music) {
      return;
    }
    if (CSR(csr.i2s.status) & CSR__I2S__STATUS__FULL_bm) {
      return;
    }
    int32_t s = 0;
    if (snd_note) {
      if (snd_note->hz) {
        s = (snd_phase & 0x8000u) ? -VOLUME : VOLUME;
      }
      snd_phase += snd_step;
      if (--snd_left == 0) {
        snd_note++;
      }
    }
    if (music) {
      s += music_sample();
    }
    CSR(csr.i2s.data) = ((uint32_t)(uint16_t)s << 16) | (uint16_t)s;
  }
}

//--------------------------------------------------------
// the screen: a block is BW x BH cells
//--------------------------------------------------------
static uint32_t cols;           // cells a row
static uint32_t bw, bh;         // a block, in cells
static uint32_t col0, row0;     // the field's top left cell
static uint32_t ytop, ybot;     // the field rows shown
static uint32_t help_row;       // LCD: the controls under the field; 0: none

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
static const uint8_t block_edge[16] = {
    DARK_GREY, GREEN,     BLUE, RED,  BROWN, BLUE, MAGENTA, RED,
    CYAN,      DARK_GREY, CYAN, CYAN, CYAN,  CYAN, CYAN,    LIGHT_GREY};

static void glyphs_init(void) {
  uint8_t g[4][16], m[16];
  for (int y = 0; y < 16; y++) {
    g[0][y] = (y < 2) ? 0xff : 0x00;  // G_T
    g[1][y] = (y < 2) ? 0xff : 0x03;  // G_TR
    g[2][y] = 0x03;                   // G_R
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

// one block of the field on the screen
static void draw_block(uint32_t x, uint32_t y, uint8_t id) {
  uint32_t i  = (row0 + (y - ytop) * bh) * cols + col0 + x * bw;
  uint8_t  bg = block_fill[id & 15], fg = block_edge[id & 15];
  for (uint32_t cy = 0; cy < bh; cy++, i += cols) {
    for (uint32_t cx = 0; cx < bw; cx++) {
      uint8_t g    = 0;
      int     last = (cx == bw - 1);
      if (id == B_EMPTY) {
        g = (last && cy == 0) ? G_DOT : 0;
      }
      else if (cy == 0) {
        g = last ? G_TR : G_T;
      }
      else if (last) {
        g = G_R;
      }
      VCELL[i + cx] = cell(g, fg, bg);
    }
  }
}

// the piece in the field: id, or 0 to take it out again
static void stamp(uint8_t id) {
  for (int y = 0; y < 4; y++) {
    for (int x = 0; x < 4; x++) {
      if (piece_cell(cur, rot, x, y)) {
        field[py + y][px + x] = id;
      }
    }
  }
}

// every block that changed, in the blanking
static void render(void) {
  int on = (state == S_PLAY || state == S_PAUSE);
  if (on) {
    stamp((uint8_t)(cur + 1));
  }
  for (uint32_t y = ytop; y <= ybot; y++) {
    for (uint32_t x = 0; x < FW; x++) {
      if (field[y][x] != shown[y][x]) {
        shown[y][x] = field[y][x];
        draw_block(x, y, field[y][x]);
      }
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

// the status line: the score, the lines, the lives, the next piece
static void draw_status(void) {
  uint32_t c = col0, end = col0 + FW * bw;
  if (state == S_TITLE) {
    c = put_text(c, " TetriSaraj on eduSOC: press START, Enter or S1", YELLOW);
  }
  else {
    c = put_text(c, " SCORE ", LIGHT_GREY);
    c = put_num(c, score, 6, WHITE);
    c = put_text(c, "  LINES ", LIGHT_GREY);
    c = put_num(c, lines, 3, WHITE);
    c = put_text(c, "  LIVES ", LIGHT_GREY);
    for (int i = 0; i < LIVES; i++) {
      VCELL[c++] = cell(VIDEO_HEART, i < lives ? LIGHT_RED : DARK_GREY, BLACK);
    }
    c = put_text(c, "  NEXT ", LIGHT_GREY);
    // the next piece as it will enter (turned 3 times), small: a column a cell
    for (int x = 0; x < 4; x++) {
      int m = 0;
      for (int y = 0; y < 4; y++) {
        m |= piece_cell(next, 3, x, y) << y;
      }
      VCELL[c++] = cell((uint8_t)(G_MINI + m), block_fill[next + 1], BLACK);
    }
    if (state == S_PAUSE) {
      c = put_text(c, "  PAUSED", YELLOW);
    }
    else if (state == S_END) {
      c = put_text(c, "  START: again", YELLOW);
    }
  }
  while (c < end) {
    VCELL[c++] = cell(' ', WHITE, BLACK);
  }
}

static void draw_help(void) {
  static const char *const help[3] = {
      "Pad: D-pad move, X/O rotate, []/^ drop, START.  Buttons: S1 up, S2 down, both rotate",
      "Console: w s a d or arrows, r rotate, space drop, Enter start/pause, 0 fixed seed, m music",
      "Pieces come from both sides and fall to the middle wall. Fill a column to clear it."};
  if (help_row == 0) {
    return;
  }
  for (uint32_t r = 0; r < 3; r++) {
    put_text((help_row + r) * cols + 2, help[r], r == 2 ? LIGHT_CYAN : DARK_GREY);
  }
}

//--------------------------------------------------------
// pictures in blocks: TetriSaraj's title, game over and end screens
//--------------------------------------------------------
// a 3 x 5 letter: 15 bits, the top row in bits 14-12
static uint16_t letter(char ch) {
  switch (ch) {
    case 'A': return 0x2bed;  // 010 101 111 101 101
    case 'D': return 0x6b6e;  // 110 101 101 101 110
    case 'E': return 0x79a7;  // 111 100 110 100 111
    case 'G': return 0x396b;  // 011 100 101 101 011
    case 'H': return 0x5bed;  // 101 101 111 101 101
    case 'I': return 0x7497;  // 111 010 010 010 111
    case 'J': return 0x126a;  // 001 001 001 101 010
    case 'M': return 0x5fed;  // 101 111 111 101 101
    case 'N': return 0x6b6d;  // 110 101 101 101 101
    case 'O': return 0x2b6a;  // 010 101 101 101 010
    case 'R': return 0x6bad;  // 110 101 110 101 101
    case 'S': return 0x388e;  // 011 100 010 001 110
    case 'T': return 0x7492;  // 111 010 010 010 010
    case 'V': return 0x5b6a;  // 101 101 101 101 010
    case '!': return 0x2482;  // 010 010 010 000 010
    default: return 0;
  }
}

// a word from block (x, y), a colour a letter from colours (cycled)
static void draw_word(int x, int y, const char *s, const uint8_t *colours, int n) {
  for (int k = 0; s[k]; k++, x += 4) {
    uint16_t b = letter(s[k]);
    for (int r = 0; r < 5; r++) {
      for (int c = 0; c < 3; c++) {
        if ((b >> (14 - 3 * r - c)) & 1) {
          field[y + r][x + c] = colours[k % n];
        }
      }
    }
  }
}

// TetriSaraj's heart: 11 x 9 blocks, a black outline on the background
static void draw_heart(int x0, int y0, uint8_t colour) {
  static const uint16_t rows[9] = {0x18c, 0x252, 0x421, 0x401, 0x202, 0x104, 0x088, 0x050,
                                   0x020};
  static const uint16_t fill[9] = {0x000, 0x18c, 0x3de, 0x3fe, 0x1fc, 0x0f8, 0x070, 0x020,
                                   0x000};
  for (int y = 0; y < 9; y++) {
    for (int x = 0; x < 11; x++) {
      uint16_t bit = (uint16_t)(1u << (10 - x));
      if (rows[y] & bit) {
        field[y0 + y][x0 + x] = B_EMPTY;
      }
      else if (fill[y] & bit) {
        field[y0 + y][x0 + x] = colour;
      }
    }
  }
}

static void fill_field(uint8_t id) {
  for (int y = 0; y < FH; y++) {
    for (int x = 0; x < FW; x++) {
      field[y][x] = id;
    }
  }
}

static void draw_title(void) {
  static const uint8_t blue[1] = {2}, orange[1] = {7}, green[1] = {1};
  fill_field(B_EMPTY);
  draw_word(0, 4, "TETRI", blue, 1);
  draw_word(20, 4, "SARAJ", orange, 1);
  draw_word(10, 13, "START", green, 1);
}

static void draw_over(void) {
  static const uint8_t c[4] = {3, 1, 2, 4};
  fill_field(B_WALL);
  draw_word(2, 2, "GAME", c, 4);
  draw_word(22, 2, "OVER", c, 4);
  for (int i = 0; i < LIVES; i++) {
    draw_heart(2 + 12 * i, 11, i < lives ? 3 : B_WALL);
  }
}

static void draw_end(void) {
  static const uint8_t red[1] = {3};
  fill_field(B_EMPTY);
  draw_word(4, 8, "THE", red, 1);
  draw_word(20, 8, "END!", red, 1);
}

//--------------------------------------------------------
// the game
//--------------------------------------------------------
static void field_reset(void) {
  for (int y = 0; y < FH; y++) {
    for (int x = 0; x < FW; x++) {
      field[y][x] = (y < TOP || y > BOTTOM || x == WALL_L || x == WALL_R) ? B_WALL : B_EMPTY;
    }
  }
}

// does piece t, turned r times, fit at (x, y)? Off the field: no
static int fits(int t, int r, int x, int y) {
  for (int j = 0; j < 4; j++) {
    for (int i = 0; i < 4; i++) {
      if (piece_cell(t, r, i, j)) {
        int fx = x + i, fy = y + j;
        if (fx < 0 || fx >= FW || fy < 0 || fy >= FH || field[fy][fx] != B_EMPTY) {
          return 0;
        }
      }
    }
  }
  return 1;
}

static void game_over(void);

// the next piece enters: its side and row at random
static void spawn(void) {
  cur  = next;
  next = (int)(rand32() % 7);
  side = (int)(rand32() & 1);
  py   = 2 + (int)(rand32() % 18);
  rot  = 3;
  px   = side ? FW - 4 : 0;
  rep_t        = cycles() + 200u * 1000u * CLK_MHZ;  // a held direction waits again
  fall_count   = 0;
  status_dirty = 1;
  uart_puts("piece ");
  uart_putdec(pieces + 1);
  uart_puts(": ");
  uart_putc(piece_name[cur]);
  uart_puts(side ? " R y" : " L y");
  uart_putdec((uint32_t)py);
  uart_puts("\n");
  if (!fits(cur, rot, px, py)) {
    game_over();
  }
}

static void game_start(void) {
  if (seed_fixed) {
    rng = FIXED_SEED;
  }
  else {
    rng ^= cycles();
    if (rng == 0) {
      rng = FIXED_SEED;
    }
  }
  games++;
  uart_puts("tetris: game ");
  uart_putdec(games);
  uart_puts(", seed ");
  uart_puthex(rng);
  uart_puts("\n");
  // the song: picked by the seed, before any piece is drawn from it, so
  // the pieces stay the same (and the fixed seed's song too)
  music_start(&songs[rng % SONGS]);
  uart_puts("tetris: music: ");
  uart_puts(mus->name);
  uart_puts(mus_off ? " (off, m: on)\n" : "\n");
  seed_fixed = 0;
  score      = 0;
  lines      = 0;
  pieces     = 0;
  lives      = LIVES;
  field_reset();
  next  = (int)(rand32() % 7);
  state = S_PLAY;
  sound_play(snd_start);
  spawn();
}

static void game_over(void) {
  lives--;
  status_dirty = 1;
  sound_play(snd_over);
  uart_puts("game over: lives ");
  uart_putdec((uint32_t)lives);
  uart_puts(", score ");
  uart_putdec(score);
  uart_puts("\n");
  if (lives > 0) {
    state      = S_OVER;
    wait_count = 120;  // 2 s
    draw_over();
  }
  else {
    state = S_END;
    draw_end();
  }
}

// a full column of the field: rows TOP..BOTTOM all taken
static int column_full(int x) {
  for (int y = TOP; y <= BOTTOM; y++) {
    if (field[y][x] == B_EMPTY) {
      return 0;
    }
  }
  return 1;
}

// the piece stays where it is; full columns flash, then clear
static void lock(void) {
  int x0 = side ? WALL_R + 1 : 0, x1 = side ? FW - 1 : WALL_L - 1, n = 0;
  stamp((uint8_t)(cur + 1));
  pieces++;
  score++;
  for (int x = x0; x <= x1; x++) {
    full[x] = (uint8_t)column_full(x);
    n += full[x];
  }
  status_dirty = 1;
  if (n == 0) {
    sound_play(snd_lock);
    spawn();
    return;
  }
  for (int x = x0; x <= x1; x++) {
    for (int y = TOP; full[x] && y <= BOTTOM; y++) {
      field[y][x] = B_FLASH;
    }
  }
  lines += (uint32_t)n;
  score += (1u << n) * 20u;
  uart_puts("lines ");
  uart_putdec((uint32_t)n);
  uart_puts(": score ");
  uart_putdec(score);
  uart_puts("\n");
  sound_play(snd_line);
  state      = S_FLASH;
  wait_count = 6;  // 0.1 s
}

// the full columns go; the rest of that side moves one column to the wall
// for each, the outer columns become empty
static void collapse(void) {
  int x0 = side ? WALL_R + 1 : 0, x1 = side ? FW - 1 : WALL_L - 1;
  int dir = side ? 1 : -1, dst = side ? x0 : x1;
  for (int src = dst; src >= x0 && src <= x1; src += dir) {
    if (!full[src]) {
      for (int y = TOP; y <= BOTTOM; y++) {
        field[y][dst] = field[y][src];
      }
      dst += dir;
    }
    full[src] = 0;
  }
  for (; dst >= x0 && dst <= x1; dst += dir) {
    for (int y = TOP; y <= BOTTOM; y++) {
      field[y][dst] = B_EMPTY;
    }
  }
}

// toward the wall: +1 from the left, -1 from the right
static int fall_dir(void) {
  return side ? -1 : 1;
}

static void fall(void) {
  if (fits(cur, rot, px + fall_dir(), py)) {
    px += fall_dir();
  }
  else {
    lock();
  }
}

//--------------------------------------------------------
// the inputs: each becomes an action
//--------------------------------------------------------
enum { A_NONE, A_UP, A_DOWN, A_LEFT, A_RIGHT, A_ROT, A_DROP, A_START, A_SEED, A_MUSIC };

static void act(int a) {
  if (a == A_SEED) {
    seed_fixed = 1;
    uart_puts("tetris: the next game with the fixed seed\n");
    return;
  }
  if (a == A_MUSIC) {
    mus_off = !mus_off;
    uart_puts(mus_off ? "tetris: music off\n" : "tetris: music on\n");
    return;
  }
  if (a == A_START) {
    if (state == S_TITLE || state == S_END) {
      game_start();
    }
    else if (state == S_PLAY || state == S_PAUSE) {
      state        = (state == S_PLAY) ? S_PAUSE : S_PLAY;
      status_dirty = 1;
    }
    return;
  }
  if (state != S_PLAY) {
    return;
  }
  switch (a) {
    case A_UP:
    case A_DOWN: {
      int d = (a == A_UP) ? -1 : 1;
      if (fits(cur, rot, px, py + d)) {
        py += d;
      }
      break;
    }
    case A_LEFT:
    case A_RIGHT:
      // only toward the wall, as in TetriSaraj
      if ((a == A_RIGHT) == (side == 0)) {
        fall();
      }
      break;
    case A_ROT:
      if (fits(cur, rot + 1, px, py)) {
        rot = (rot + 1) & 3;
      }
      break;
    case A_DROP:
      while (fits(cur, rot, px + fall_dir(), py)) {
        px += fall_dir();
      }
      lock();
      break;
    default: break;
  }
}

// the console: a key, or an arrow (ESC [ A..D, or ESC O A..D)
static int esc;   // 0, 1 after ESC, 2 after ESC [ or ESC O
static int last;  // the key before: a CR LF is one Enter

static void console_poll(void) {
  int c;
  while ((c = uart_getc()) >= 0) {
    int a = A_NONE, cr_lf = (last == '\r' && c == '\n');
    last  = c;
    if (cr_lf) {
      continue;
    }
    if (esc == 1) {
      esc = (c == '[' || c == 'O') ? 2 : 0;
      if (esc == 2) {
        continue;
      }
    }
    if (esc == 2) {
      esc = 0;
      a   = (c == 'A')   ? A_UP
            : (c == 'B') ? A_DOWN
            : (c == 'C') ? A_RIGHT
            : (c == 'D') ? A_LEFT
                         : A_NONE;
    }
    else {
      switch (c) {
        case 27: esc = 1; break;
        case 'w': a = A_UP; break;
        case 's': a = A_DOWN; break;
        case 'a': a = A_LEFT; break;
        case 'd': a = A_RIGHT; break;
        case 'r':
        case 'x': a = A_ROT; break;
        case ' ': a = A_DROP; break;
        case '\r':
        case '\n':
        case 'p': a = A_START; break;
        case '0': a = A_SEED; break;
        case 'm': a = A_MUSIC; break;
        default: break;
      }
    }
    act(a);
  }
}

// the buttons: S1 up, S2 down, both rotate, when they are released; out
// of play, a release starts the game (or ends a pause)
static uint32_t btn_seen;

static void buttons_poll(void) {
  uint32_t b = CSR(csr.gpio.btn) & (CSR__GPIO__BTN__S1_bm | CSR__GPIO__BTN__S2_bm);
  if (b) {
    btn_seen |= b;
    return;
  }
  if (btn_seen) {
    if (state != S_PLAY) {
      act(A_START);  // start, or go on after a pause
    }
    else {
      act(btn_seen == CSR__GPIO__BTN__S1_bm   ? A_UP
          : btn_seen == CSR__GPIO__BTN__S2_bm ? A_DOWN
                                              : A_ROT);
    }
    btn_seen = 0;
  }
}

// the gamepad: an action when a button goes down; a held direction
// repeats after 200 ms, every 60 ms
#define PAD_POLL_MS     4   // a poll every 4 ms ...
#define PAD_QUIET_MS    13  // ... in the first 13 ms of a frame: none near the blanking
#define REPEAT_MS       200
#define REPEAT_EVERY_MS 60
#define DIRS            (GAMEPAD_UP | GAMEPAD_DOWN | GAMEPAD_LEFT | GAMEPAD_RIGHT)


static int pad_action(uint32_t b) {
  static const struct {
    uint32_t bits;
    int      a;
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

static void pad_poll(uint32_t frame_t0) {
  gamepad_t p;
  uint32_t  now = cycles();
  if (now - pad_t < PAD_POLL_MS * 1000u * CLK_MHZ ||
      now - frame_t0 > PAD_QUIET_MS * 1000u * CLK_MHZ) {
    return;
  }
  pad_t = now;
  if (gamepad_poll(&p)) {
    return;  // no answer: the buttons as they were, so a held one does not act again
  }
  // the buttons, and the left stick as the D-pad
  uint32_t b = p.buttons;
  b |= (p.lx < 0x40) ? GAMEPAD_LEFT : (p.lx > 0xc0) ? GAMEPAD_RIGHT : 0;
  b |= (p.ly < 0x40) ? GAMEPAD_UP : (p.ly > 0xc0) ? GAMEPAD_DOWN : 0;
  uint32_t down = b & ~pad_last;
  for (uint32_t bit = 1; bit < 0x10000u; bit <<= 1) {
    if (down & bit) {
      act(pad_action(bit));
    }
  }
  if (down & DIRS) {
    rep_t = now + REPEAT_MS * 1000u * CLK_MHZ;
  }
  else if ((b & DIRS) && (int32_t)(now - rep_t) >= 0) {
    act(pad_action(b & DIRS));
    rep_t = now + REPEAT_EVERY_MS * 1000u * CLK_MHZ;
  }
  pad_last = b;
}

//--------------------------------------------------------
// a frame: the game's clock
//--------------------------------------------------------
static void frame_step(void) {
  switch (state) {
    case S_PLAY:
      if (++fall_count >= fall_frames()) {
        fall_count = 0;
        fall();
      }
      break;
    case S_FLASH:
      if (--wait_count == 0) {
        collapse();
        state = S_PLAY;
        spawn();
      }
      break;
    case S_OVER:
      if (--wait_count == 0) {
        field_reset();
        state = S_PLAY;
        spawn();
      }
      break;
    default: break;
  }
}

int main(void) {
  int hdmi = (CSR(csr.video.info) & CSR__VIDEO__INFO__HDMI_bm) != 0;

  cols = video_cols();
  if (hdmi) {  // 160 x 45 cells: blocks of 4 x 2, rows 1..22 of the field
    bw = 4, bh = 2, col0 = 0, row0 = 1, ytop = TOP, ybot = BOTTOM, help_row = 0;
  }
  else {  // 100 x 30 cells: blocks of 2 x 1, all 24 rows, the controls below
    bw = 2, bh = 1, col0 = 10, row0 = 2, ytop = 0, ybot = FH - 1, help_row = 27;
  }
  snd_rate = audio_rate();
  audio_enable(1);
  gamepad_analog();
  glyphs_init();
  video_clear(BLACK);
  for (int y = 0; y < FH; y++) {
    for (int x = 0; x < FW; x++) {
      shown[y][x] = 0xff;
    }
  }
  draw_help();
  state = S_TITLE;
  draw_title();

  uart_puts("\ntetris: TetriSaraj, ");
  uart_putdec(cols);
  uart_putc('x');
  uart_putdec(video_rows());
  uart_puts(hdmi ? " cells, HDMI, blocks of 4x2 cells\n" : " cells, LCD, blocks of 2x1 cells\n");
  uart_puts("tetris: press START, Enter or S1\n");

  uint32_t frame = CSR(csr.video.frame), frame_t0 = cycles();
  for (;;) {
    uint32_t f = CSR(csr.video.frame);
    if (f != frame) {  // the vertical blank has begun: draw first, then play
      frame    = f;
      frame_t0 = cycles();
      render();
      if (status_dirty) {
        status_dirty = 0;
        draw_status();
      }
      frame_step();
    }
    console_poll();
    buttons_poll();
    pad_poll(frame_t0);
    sound_feed();
  }
}
