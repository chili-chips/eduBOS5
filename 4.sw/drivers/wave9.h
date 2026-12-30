// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22 step 9's wave table: lab 18 part 3's, with 16 voices that play
// recordings from the SDRAM. Its registers are on the lab's own bus page,
// 0x5000_0000 (wave9.rdl); only that step's bitstream has them.
//
// An address is in samples of 16 bits: SDRAM byte address / 2.
//==========================================================================

#ifndef WAVE9_H
#define WAVE9_H

#include "../../1.labs/22.soundmind/LAB_9---Arranger/1.gowin/src/generated/wave9_csr.h"
#include "edusoc.h"

#define WAVE9(member) \
  (*(volatile uint32_t *)(uintptr_t)(0x50000000u + offsetof(wave9_csr_t, member)))

enum { WAVE9_PLAY = 0, WAVE9_STOP = 1, WAVE9_CHANGE = 2 };

typedef struct {
  uint32_t first, last;           // the recording: from first to just before last
  uint32_t loop_start, loop_end;  // the loop; none: loop_end 0
} wave9_sound_t;

static inline uint32_t wave9_ticks(void) {
  return WAVE9(ticks);
}

static inline void wave9_order(uint32_t voice, uint32_t what) {
  WAVE9(order) = voice | (what << WAVE9_CSR__ORDER__WHAT_bp);
  while (WAVE9(status) & WAVE9_CSR__STATUS__BUSY_bm) {
  }
}

// step: samples a sample, x 1024. level: 0 to 255
static inline void wave9_tone(uint32_t step, uint32_t level, int loop) {
  WAVE9(tone) = step | (level << WAVE9_CSR__TONE__LOUDNESS_bp) |
                (loop ? WAVE9_CSR__TONE__LOOP_bm : 0);
}

// how fast the next notes fade after their stop: fall of 65535 a sample
static inline void wave9_fade(uint32_t fall) {
  WAVE9(fade) = fall;
}

static inline void wave9_play(uint32_t voice, const wave9_sound_t *s, uint32_t step,
                              uint32_t level) {
  WAVE9(first)      = s->first;
  WAVE9(last)       = s->last;
  WAVE9(loop_start) = s->loop_start;
  WAVE9(loop_end)   = s->loop_end;
  wave9_tone(step, level, s->loop_end != 0);
  wave9_order(voice, WAVE9_PLAY);
}

// a playing voice: a new pitch and loudness, its place kept
static inline void wave9_change(uint32_t voice, uint32_t step, uint32_t level) {
  wave9_tone(step, level, 0);
  wave9_order(voice, WAVE9_CHANGE);
}

// the key up: the voice fades out, as fast as wave9_fade said before its play
static inline void wave9_stop(uint32_t voice) {
  wave9_order(voice, WAVE9_STOP);
}

#endif  // WAVE9_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
