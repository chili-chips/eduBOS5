// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// TetriSaraj's music (tetris.c): the songs and the music's voice. Included
// by tetris.c, synth_clocks.c and the host renderer
// 4.sim/0.models/song_wav.c, so what it renders is what the firmware plays.
// Set synth_rate (synth.h) before music_start().
//==========================================================================

#ifndef TETRIS_MUSIC_H
#define TETRIS_MUSIC_H

#include "synth.h"
#include "../music/scores.h"  // the .mid files of 5.build/sw/music, as C tables

// The music: a traditional love song (sevdalinka) of Bosnia and Herzegovina,
// looped while the game plays, in a voice of its own, quieter than the
// effects. The tunes alone, as Franjo Kuhač printed them in
// "Južno-slovjenske narodne popievke", vol. I, Zagreb, 1878, at his
// metronome marks (5.build/sw/music/README.md)
#define MUSIC_VOLUME 1200  // a note's start; with an effect at most 4200: no clipping
#define MUSIC_DECAY  375   // the envelope's steps a second: 1/64 less every 2.7 ms

static const score_t *const songs[] = {&sto_cu_majko, &banjaluka, &ja_posetah};
#define SONGS (sizeof(songs) / sizeof(songs[0]))

static voice_t mus;  // the music's voice; mus.seq.score: this game's song, 0: none

static inline void music_start(const score_t *s) {
  voice_init(&mus, MUSIC_VOLUME, synth_rate / MUSIC_DECAY);
  voice_play(&mus, s, 1);
}

// the music's next sample: a square wave whose level decays from the start
// of each note, a pluck: a note ends softer and a repeated one is heard again
static inline int32_t music_sample(void) {
  return voice_sample(&mus);
}

#endif  // TETRIS_MUSIC_H
