// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The full game's sound (lab 21): tetris_full.c names it as tetris_game.h's
// TETRIS_SOUND.
//
//   music    up to 8 songs from the microSD card, SONG0.SEQ to SONG7.SEQ,
//            into the SDRAM. The sequencer plays one on the OPL3, with its
//            instruments; the CPU writes its address, once a game
//   effects  tetris_sb_fx.h, as in lab 19, part 9
//
// A file not there: its sound stays silent, the game plays on.
//==========================================================================

#ifndef TETRIS_FULL_H
#define TETRIS_FULL_H

#include "song.h"
#include "tetris_sb_fx.h"

#define SONGS_MAX   8u
#define SONG_AT(i)  (0x100000u + ((uint32_t)(i) << 14))  // in the SDRAM: 16 KB each

static int      mus_off;   // the m key: the music muted
static int      mus_on;    // the sequencer plays
static uint32_t songs_n;   // on the card
static uint32_t song_now;

#define SONGS (songs_n ? songs_n : 1u)

static void song_start(uint32_t i) {
  song_now = i;
  if (songs_n) {
    song_load(SONG_AT(i));
  }
}

static const char *song_name(void) {
  static char s[SONG_TITLE];
  for (uint32_t i = 0; songs_n && i < SONG_TITLE - 1u; i++) {
    s[i] = (char)SDRAM8[SONG_AT(song_now) + i];
  }
  return s;
}

// the music plays while the game does
static void sound_feed(void) {
  int on = !mus_off && (game.state == S_PLAY || game.state == S_FLASH);
  if (on != mus_on) {
    mus_on = on;
    song_play(on);
  }
  volume_poll();
  fx_poll();
}

static void sound_init(void) {
  char name[] = "SONG0.SEQ";
  volume      = VOL_START;
  if (dsp_reset()) {
    uart_puts("tetris: no Sound Blaster at 220: no sound\n");
    return;
  }
  card_start();
  audio_enable(1);
  uart_puts("tetris: Sound Blaster at 220; microSD:");
  if (sd_init() || fat_mount() < 0) {
    uart_puts(" none\n");
    return;
  }
  while (songs_n < SONGS_MAX && load(name, SONG_AT(songs_n), 16384u)) {
    songs_n++;
    name[4]++;
  }
  uart_puts(" songs ");
  uart_putdec(songs_n);
  fx_load();
  uart_puts("\n");
}

#endif  // TETRIS_FULL_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
