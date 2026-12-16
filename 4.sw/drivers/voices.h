// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The synthesizer in hardware (csr.synth, lab 15): 4 voices, each an
// oscillator, a waveform and an ADSR envelope, added to the I2S samples
// (audio.h; audio_enable(1) turns the amplifier on).
//
// A note: set its sound once (hw_sound), then for each note its pitch and
// length (hw_play): three register writes. The voice plays the note to its
// end by itself; hw_ticks() counts the samples, the tune's clock.
//
// Envelope rates are a change a sample on a scale of 2^22 (full): an
// attack of 2^22 / n reaches full scale in n samples.
//==========================================================================

#ifndef VOICES_H
#define VOICES_H

#include "edusoc.h"

#define HW_VOICES 4

// the waveforms (csr.synth.shape.wave)
enum { HW_SQUARE = 0, HW_SAW = 1, HW_TRI = 2, HW_PULSE = 3, HW_SINE = 4, HW_CORDIC = 5 };

// the sound of the notes to come: waveform, pulse width, loudness (0 to
// 255), envelope (attack, decay, release a sample; sustain 0 to 255)
static inline void hw_sound(uint32_t wave, uint32_t width, uint32_t loudness, uint32_t attack,
                            uint32_t decay, uint32_t sustain, uint32_t release) {
  CSR(csr.synth.shape) = (wave << CSR__SYNTH__SHAPE__WAVE_bp) |
                         (width << CSR__SYNTH__SHAPE__WIDTH_bp) |
                         (loudness << CSR__SYNTH__SHAPE__LOUDNESS_bp);
  CSR(csr.synth.rise) = (attack << CSR__SYNTH__RISE__ATTACK_bp) |
                        (decay << CSR__SYNTH__RISE__DECAY_bp);
  CSR(csr.synth.fall) = (release << CSR__SYNTH__FALL__RELEASE_STEP_bp) |
                        (sustain << CSR__SYNTH__FALL__SUSTAIN_bp);
}

// a note on a voice: the oscillator's step (the pitch), the key down for
// `samples`; with the sound hw_sound set last
static inline void hw_play(uint32_t voice, uint32_t step, uint32_t samples) {
  CSR(csr.synth.step)   = step;
  CSR(csr.synth.length) = samples;
  CSR(csr.synth.play)   = voice;
}

// the key of a voice up: its release starts
static inline void hw_stop(uint32_t voice) {
  CSR(csr.synth.play) = voice | CSR__SYNTH__PLAY__STOP_bm;
}

// a bit a voice: 1 while it sounds
static inline uint32_t hw_busy(void) {
  return CSR(csr.synth.status) & CSR__SYNTH__STATUS__BUSY_bm;
}

// samples since reset
static inline uint32_t hw_ticks(void) {
  return CSR(csr.synth.ticks);
}

//--------------------------------------------------------
// the note table: a MIDI note number to the oscillator's step
//--------------------------------------------------------
// The top octave's 12 steps (notes 120 to 131, C9 to B9), computed from
// the sample rate: A9 is 14080 Hz (A4 x 32); each semitone is 2^(1/12)
// above the one before. An octave lower is half the step, a shift right.
static uint32_t hw_top_steps[12];

#define HW_SEMI_UP   1137589835u  // 2^(1/12) x 2^30
#define HW_SEMI_DOWN 1013477326u  // 2^(-1/12) x 2^30

static inline void hw_steps_init(uint32_t rate) {
  // A9: 14080 x 2^32 / rate, in two halves of 16 bits (no 64-bit division)
  uint32_t q = (14080u << 16) / rate;
  uint32_t r = (14080u << 16) % rate;
  hw_top_steps[9] = (q << 16) + (r << 16) / rate;
  for (int i = 10; i < 12; i++) {
    hw_top_steps[i] = (uint32_t)(((uint64_t)hw_top_steps[i - 1] * HW_SEMI_UP) >> 30);
  }
  for (int i = 8; i >= 0; i--) {
    hw_top_steps[i] = (uint32_t)(((uint64_t)hw_top_steps[i + 1] * HW_SEMI_DOWN) >> 30);
  }
}

// a MIDI note's step: 60 is C4, 69 A4 (440 Hz)
static inline uint32_t hw_step(uint32_t note) {
  return hw_top_steps[note % 12] >> (10 - note / 12);
}

#endif  // VOICES_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
