// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// TetriSaraj's sound on eduSOC's I2S: two voices of the synth (synth.h),
// mixed: the effects, and the music under them. An effect is a short score
// from a MIDI file (4.sw/music/fx-*.mid, in scores.h). The default sound of
// tetris_game.h (labs 8 and 9); lab 19 part 9 plays the Sound Blaster
// instead (tetris_sb.h).
//
// What the game calls:
//   sound_init()      at the start
//   sound_play(FX_*)  an effect
//   song_start(i)     song i of songs[] loops while the game plays
//   song_name()       its name
//   sound_feed()      in the superloop (or the sound task)
//   mus_off           the m key: the music muted
//   volume            S1, S2: 0 off, 1 to VOL_MAX; sound_feed() applies it
// Included by tetris_game.h, after the game's state.
//==========================================================================

#ifndef TETRIS_SOUND_H
#define TETRIS_SOUND_H

#include "tetris_music.h"

#define FX_VOLUME 3000  // the effects: a square wave, no decay

// The volume scales both voices' levels (the VCA's), so it costs nothing a
// sample. Level 5, the start, is 1: effects +-3000, music +-1200, at most
// +-4200 (27 mW into 8 ohm). Each step is about 3 dB (x 1.456); level 8
// peaks at +-12944: 250 mW into 8 ohm, 500 mW into 4. Never clips.
#define VOL_START 5
static const uint16_t vol_gain[VOL_MAX + 1] = {0, 57, 83, 121, 176, 256, 373, 542, 789};

static inline int32_t vol_level(int32_t level) {
  return (level * vol_gain[volume]) >> 8;
}

// the effects; a new level has no sound of its own here
#define FX_START (&fx_start)
#define FX_LOCK  (&fx_lock)
#define FX_LINE  (&fx_line)
#define FX_OVER  (&fx_over)
#define FX_LEVEL FX_LOCK

static voice_t fx;       // the effects' voice
static int     mus_off;  // the m key: the music muted

static inline void sound_init(void) {
  volume     = VOL_START;
  synth_rate = audio_rate();
  audio_enable(1);
}

// An effect to start. The game asks; sound_feed() starts it, so only the
// sound's code writes the voices. On FreeRTOS that is the sound task: the
// game task must not reset a voice in the middle of its next note. A request
// between the two reads below starts its effect twice, a few clocks apart.
static const score_t *volatile fx_score;
static volatile uint32_t       fx_asked, fx_started;

static void sound_play(const score_t *s) {
  if (synth_rate) {
    fx_score = s;
    fx_asked++;
  }
}

// song i of songs[], looped from its start
static inline void song_start(uint32_t i) {
  music_start(songs[i]);
  mus.env.peak = vol_level(MUSIC_VOLUME);
}

static inline const char *song_name(void) {
  return mus.seq.score->name;
}

// samples into the FIFO while it has room: the effect's voice plus the
// music's while the game plays (paused, the music waits where it is)
static void sound_feed(void) {
  static int vol_set = VOL_START;
  if (volume != vol_set) {  // the music's next note at the new level
    vol_set      = volume;
    mus.env.peak = vol_level(MUSIC_VOLUME);
  }
  uint32_t asked = fx_asked;
  if (asked != fx_started) {
    fx_started = asked;
    voice_init(&fx, vol_level(FX_VOLUME), 0);
    voice_play(&fx, fx_score, 0);
  }
  int music = mus.seq.score && !mus_off && synth_rate &&
              (game.state == S_PLAY || game.state == S_FLASH);
  for (;;) {
    if (!voice_busy(&fx) && !music) {
      return;
    }
    if (i2s_full()) {
      return;
    }
    int32_t s = voice_sample(&fx);
    if (music) {
      s = mix(s, music_sample());
    }
    i2s_out((int16_t)s);
  }
}

#endif  // TETRIS_SOUND_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
