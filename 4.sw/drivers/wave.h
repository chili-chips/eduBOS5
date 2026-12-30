// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The wave table (2.rtl/1.lib/audio/wave_synth.sv): voices that play
// recordings from the SDRAM. Its registers are on the lab's own bus page,
// 0x5000_0000 (wave.rdl); only those labs' bitstreams have them:
//   lab 18 part 3   8 voices (WAVE_VOICES 8, the default)
//   lab 22 step 9   16 voices: #define WAVE_VOICES 16 before this header
// Each lab makes its own wave_csr.h: status.busy sits above the voices.
//
// An address is in samples of 16 bits: SDRAM byte address / 2.
//==========================================================================

#ifndef WAVE_H
#define WAVE_H

#ifndef WAVE_VOICES
#define WAVE_VOICES 8
#endif

#if WAVE_VOICES == 16
#include "../../1.labs/22.soundmind/LAB_9---Arranger/1.gowin/src/generated/wave_csr.h"
#else
#include "../../1.labs/18.soundsprites/LAB_3---ModPlayer/1.gowin/src/generated/wave_csr.h"
#endif
#include "edusoc.h"

#define WAVE(member) (*(volatile uint32_t *)(uintptr_t)(0x50000000u + offsetof(wave_csr_t, member)))

enum { WAVE_PLAY = 0, WAVE_STOP = 1, WAVE_CHANGE = 2 };

typedef struct {
  uint32_t first, last;           // the recording: from first to just before last
  uint32_t loop_start, loop_end;  // the loop; none: loop_end 0
} wave_sound_t;

static inline uint32_t wave_ticks(void) {
  return WAVE(ticks);
}

static inline void wave_order(uint32_t voice, uint32_t what) {
  WAVE(order) = voice | (what << WAVE_CSR__ORDER__WHAT_bp);
  while (WAVE(status) & WAVE_CSR__STATUS__BUSY_bm) {
  }
}

// step: samples a sample, x 1024. level: 0 to 255
static inline void wave_tone(uint32_t step, uint32_t level, int loop) {
  WAVE(tone) = step | (level << WAVE_CSR__TONE__LOUDNESS_bp) | (loop ? WAVE_CSR__TONE__LOOP_bm : 0);
}

// how fast the next notes fade after their stop: fall of 65535 a sample
static inline void wave_fade(uint32_t fall) {
  WAVE(fade) = fall;
}

static inline void wave_play(uint32_t voice, const wave_sound_t *s, uint32_t step, uint32_t level) {
  WAVE(first)      = s->first;
  WAVE(last)       = s->last;
  WAVE(loop_start) = s->loop_start;
  WAVE(loop_end)   = s->loop_end;
  wave_tone(step, level, s->loop_end != 0);
  wave_order(voice, WAVE_PLAY);
}

// a playing voice: a new pitch and loudness, its place kept
static inline void wave_change(uint32_t voice, uint32_t step, uint32_t level) {
  wave_tone(step, level, 0);
  wave_order(voice, WAVE_CHANGE);
}

// the key up: the voice fades out, as fast as wave_fade said before its play
static inline void wave_stop(uint32_t voice) {
  wave_order(voice, WAVE_STOP);
}

#endif  // WAVE_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
