// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// TetriSaraj's music (tetris.c): the songs and their synthesis, one sample
// at a time. Included by tetris.c and by the host renderer
// 4.sim/0.models/song_wav.c, so what it renders is what the firmware plays.
// Before it: snd_rate, the I2S sample rate in Hz (uint32_t).
//==========================================================================

#ifndef TETRIS_MUSIC_H
#define TETRIS_MUSIC_H

#include <stdint.h>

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

#endif  // TETRIS_MUSIC_H
