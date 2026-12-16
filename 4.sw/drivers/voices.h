// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The synthesizer in hardware (csr.synth, lab 15): 4 voices, each an
// oscillator, a waveform and an ADSR envelope, added to the I2S samples
// (audio.h; audio_enable(1) turns the amplifier on). Lab 16 adds noise,
// one voice steering the next (ring modulation, hard sync) and a filter
// for the voices routed to it (hw_filter).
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
enum { HW_SQUARE = 0, HW_SAW = 1, HW_TRI = 2, HW_PULSE = 3, HW_SINE = 4, HW_CORDIC = 5, HW_NOISE = 6 };

// lab 16: or'ed into hw_sound's wave. The voice before: voice 0 follows
// voice 3, voice v voice v - 1
#define HW_RING CSR__SYNTH__SHAPE__RING_bm  // the sign flipped while the voice before is high
#define HW_SYNC CSR__SYNTH__SHAPE__SYNC_bm  // the phase back to 0 when the voice before wraps
#define HW_FILT CSR__SYNTH__SHAPE__FILT_bm  // through the filter

// the sound of the notes to come: waveform (with HW_RING, HW_SYNC,
// HW_FILT), pulse width, loudness (0 to 255), envelope (attack, decay,
// release a sample; sustain 0 to 255)
static inline void hw_sound(uint32_t wave, uint32_t width, uint32_t loudness, uint32_t attack,
                            uint32_t decay, uint32_t sustain, uint32_t release) {
  CSR(csr.synth.shape) = ((wave & CSR__SYNTH__SHAPE__WAVE_bm) << CSR__SYNTH__SHAPE__WAVE_bp) |
                         (wave & (HW_RING | HW_SYNC | HW_FILT)) |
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
// the filter (lab 16): one for the voices with HW_FILT
//--------------------------------------------------------
// its outputs, a bit each; those set are added (low + high: a notch)
enum { HW_HIGH = 1, HW_BAND = 2, HW_LOW = 4, HW_LP1 = 8 };

// cutoff: f x 2^16 (hw_cutoff); damping: q x 128, q = 1/Q (128: Q 1; 16:
// Q 8, a peak). The hardware keeps them stable: cutoff at most 57344,
// damping 8 to 192. One write: the filter takes it at its next sample
static inline void hw_filter(uint32_t cutoff, uint32_t damping, uint32_t mode) {
  CSR(csr.synth.filter) = (cutoff << CSR__SYNTH__FILTER__CUTOFF_bp) |
                          (damping << CSR__SYNTH__FILTER__DAMPING_bp) |
                          (mode << CSR__SYNTH__FILTER__MODE_bp);
}

// a cutoff in Hz (up to rate / 6) to f x 2^16: f = 2 sin(pi fc / rate),
// from 2 sin x = 2x - x^3/3 (within 0.1% to 4 kHz); x = pi fc / rate in
// 16 bits, pi x 2^16 = 205887; 32-bit numbers all through
static inline uint32_t hw_cutoff(uint32_t rate, uint32_t hz) {
  uint32_t x  = hz * 205887u / rate;
  uint32_t x3 = (((x * x) >> 16) * x) >> 16;
  return 2u * x - x3 / 3u;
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
