// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// A small synthesizer in software, one sample at a time: the baseline of
// the sound labs. Each function is one block, named as the hardware block
// that replaces it in a later lab, so the CPU clocks it costs can be
// measured before and after (synth_clocks.c, lab 08's README):
//
//   score -> seq_next -> osc_step -> wave_square -> vca -> mix -> i2s_out
//              |                                    ^
//              +--------> env_step -----------------+
//
//   seq_next     the sequencer: the score (from a MIDI file, mid2c.py) to
//                note on, note off and the pitch's phase step; once a sample
//   osc_step     the oscillator: a phase accumulator (DDS)
//   wave_square  the waveform from the phase: a square wave
//   env_step     the envelope: the note's level over time (a pluck)
//   vca          the amplifier: wave x level
//   mix          the voices added, clipped to 16 bits
//   i2s_out      the sample into the I2S FIFO (drivers/audio.h)
//   svf_step     a filter, not used by the game: lab 16's state-variable
//                filter, to measure what it would cost the CPU
//   additive_step  lab 17's partials: sines added, also to measure
//
// A voice is seq + osc + env: the music and the effects are two voices.
// Used by tetris_game.h and synth_clocks.c, and on the PC by
// 5.sim/0.models/song_wav.c (make songs), so a render is what the board
// plays. Set synth_rate (Hz) before a voice starts.
//==========================================================================

#ifndef SYNTH_H
#define SYNTH_H

#include <stdint.h>

static uint32_t synth_rate;  // the sample rate, Hz (csr.i2s.rate on the board)

//--------------------------------------------------------
// the score: notes from a MIDI file (4.sw/music, mid2c.py)
//--------------------------------------------------------
#define REST 0    // a note number: silence
#define TIE  255  // a note number: the note before goes on (a note over 255 units)

typedef struct {
  uint8_t note;  // the MIDI note number: 60 = C4, 69 = A4 (440 Hz); REST, TIE
  uint8_t len;   // in the score's units
} note_t;

typedef struct {
  const char   *name;
  const note_t *notes;
  uint32_t      n;
  uint32_t      unit_us;  // a length unit, in microseconds
} score_t;

//--------------------------------------------------------
// a voice: its sequencer, oscillator and envelope
//--------------------------------------------------------
typedef struct {
  const score_t *score;  // 0: nothing to play
  uint32_t       i;      // the next note
  uint32_t       left;   // samples left of this note
  int            loop;   // 1: start again at the end
} seq_t;

typedef struct {
  uint32_t phase;  // its low 16 bits: a turn is 65536
  uint32_t step;   // added each sample: the pitch
} osc_t;

typedef struct {
  int32_t  level;  // now: 0 to 32767
  int32_t  peak;   // at a note's start
  uint32_t every;  // the level loses 1/64 every that many samples; 0: it stays
  uint32_t tick;
} env_t;

typedef struct {
  seq_t seq;
  osc_t osc;
  env_t env;
} voice_t;

//--------------------------------------------------------
// pitch: a MIDI note number to the oscillator's step
//--------------------------------------------------------
// The top octave (notes 120 to 131, C9 to B9) in Hz x 16; an octave lower
// is half the frequency, one shift right. So 12 numbers serve all 128
// notes (a 128-entry table would take 512 bytes, these 48), the same
// shifter a hardware note table uses; the low octaves lose a few bits,
// about 1 cent at the most for the notes we play.
static const uint32_t top_octave_hz16[12] = {133952, 141918, 150356, 159297, 168769, 178805,
                                             189437, 200702, 212636, 225280, 238676, 252868};

// the phase step of a note: its Hz x 65536 / the sample rate, rounded
static inline uint32_t pitch_step(uint32_t note) {
  uint32_t hz16 = top_octave_hz16[note % 12] >> (10 - note / 12);
  return ((hz16 << 12) + synth_rate / 2) / synth_rate;
}

// a note's length in samples: len units of unit_us. The ms and the rest
// apart, so that 32 bits hold the products (notes up to about 3 minutes)
static inline uint32_t note_samples(uint32_t len, uint32_t unit_us) {
  uint32_t us = len * unit_us;
  uint32_t n  = synth_rate * (us / 1000u) / 1000u + synth_rate * (us % 1000u) / 1000000u;
  return n ? n : 1;
}

//--------------------------------------------------------
// the blocks
//--------------------------------------------------------
// envelope: a note starts at its peak (env_on), a rest is silence (env_off)
static inline void env_on(env_t *e) {
  e->level = e->peak;
  e->tick  = 0;
}

static inline void env_off(env_t *e) {
  e->level = 0;
}

// the sequencer, once a sample: at a note's end the next note starts:
// the oscillator gets its pitch, the envelope its start. 0: the score
// has ended (or there is none), the voice is silent
static inline int seq_next(voice_t *v) {
  seq_t *s = &v->seq;
  if (s->left == 0) {
    if (s->score == 0) {
      return 0;
    }
    if (s->i == s->score->n) {
      if (!s->loop) {
        s->score = 0;
        return 0;
      }
      s->i = 0;
    }
    const note_t *n = &s->score->notes[s->i++];
    s->left         = note_samples(n->len, s->score->unit_us);
    if (n->note == REST) {
      env_off(&v->env);
    }
    else if (n->note != TIE) {
      v->osc.step  = pitch_step(n->note);
      v->osc.phase = 0;
      env_on(&v->env);
    }
  }
  s->left--;
  return 1;
}

// the oscillator: the phase now, then one step on
static inline uint32_t osc_step(osc_t *o) {
  uint32_t p = o->phase;
  o->phase += o->step;
  return p;
}

// a square wave from the phase: its top bit picks +1.0 or -1.0 (Q15:
// 32768 is 1.0). Its sharp edges hold harmonics above half the sample
// rate: they fold back as aliasing (lab 15)
static inline int32_t wave_square(uint32_t phase) {
  return (phase & 0x8000u) ? -32768 : 32768;
}

// the envelope, once a sample: the level now, then the decay: 1/64 of it
// less every `every` samples (a pluck that rings out softer)
static inline int32_t env_step(env_t *e) {
  int32_t l = e->level;
  if (e->every != 0 && ++e->tick == e->every) {
    e->tick = 0;
    e->level -= e->level >> 6;
  }
  return l;
}

// the amplifier: a Q15 wave times the level, one multiply
static inline int32_t vca(int32_t wave, int32_t level) {
  return (wave * level) >> 15;
}

// the mixer: two voices added, clipped (saturated) to 16 bits, not wrapped
static inline int32_t mix(int32_t a, int32_t b) {
  int32_t s = a + b;
  return (s > 32767) ? 32767 : (s < -32768) ? -32768 : s;
}

//--------------------------------------------------------
// a filter (lab 16, synth_filter.sv): the state-variable filter, its
// low-pass, in the hardware's numbers: f x 2^16, q x 128, the states a
// sample x 16, saturated
//--------------------------------------------------------
typedef struct {
  int32_t low, band;
  int32_t f, q;  // f x 2^16, q x 128
} svf_t;

static inline int32_t svf_sat(int64_t v) {
  return (v > 8388607) ? 8388607 : (v < -8388608) ? -8388608 : (int32_t)v;
}

// a sample in, the low-pass out
static inline int32_t svf_step(svf_t *s, int32_t x) {
  int32_t xs   = x * 16;
  s->low       = svf_sat(s->low + (((int64_t)s->band * s->f) >> 16));
  int32_t high = svf_sat((int64_t)xs - s->low - (((int64_t)s->band * s->q) >> 7));
  s->band      = svf_sat(s->band + (((int64_t)high * s->f) >> 16));
  return s->low >> 4;
}

//--------------------------------------------------------
// lab 17's partials, in software: additive_step, a sample of n sines,
// each its own phase, step and gain, added. The sine from a quarter
// table, mirrored, as sine_rom.sv does (64 steps here, 256 there)
//--------------------------------------------------------
typedef struct {
  uint32_t phase;  // a turn is 2^32
  uint32_t step;   // the pitch
  int32_t  gain;   // 0 to 255
} partial_t;

// round(32767 sin(2 pi (i + 0.5) / 256))
static const int16_t sine_q[64] = {
    402,   1206,  2009,  2811,  3612,  4410,  5205,  5998,  6786,  7571,  8351,  9126,  9896,
    10659, 11417, 12167, 12910, 13645, 14372, 15090, 15800, 16499, 17189, 17869, 18537, 19195,
    19841, 20475, 21096, 21705, 22301, 22884, 23452, 24007, 24547, 25072, 25582, 26077, 26556,
    27019, 27466, 27896, 28310, 28706, 29085, 29447, 29791, 30117, 30424, 30714, 30985, 31237,
    31470, 31685, 31880, 32057, 32213, 32351, 32469, 32567, 32646, 32705, 32745, 32765};

static inline int32_t sine_of(uint32_t phase) {
  uint32_t q = phase >> 30;           // the quarter
  uint32_t i = (phase >> 24) & 63u;   // the step in it
  int32_t  s = sine_q[(q & 1u) ? 63u - i : i];
  return (q & 2u) ? -s : s;
}

// n partials, a sample on: their sum
static inline int32_t additive_step(partial_t *p, uint32_t n) {
  int32_t sum = 0;
  for (uint32_t k = 0; k < n; k++) {
    sum += (sine_of(p[k].phase) * p[k].gain) >> 8;
    p[k].phase += p[k].step;
  }
  return sum;
}

//--------------------------------------------------------
// a voice
//--------------------------------------------------------
// its sound: peak, the level a note starts at; every: the decay (0: none)
static inline void voice_init(voice_t *v, int32_t peak, uint32_t every) {
  v->seq.score = 0;
  v->seq.left  = 0;
  v->env.peak  = peak;
  v->env.every = every;
  v->env.level = 0;
}

// play a score from its start; loop: again and again
static inline void voice_play(voice_t *v, const score_t *s, int loop) {
  v->seq.score = s;
  v->seq.i     = 0;
  v->seq.left  = 0;
  v->seq.loop  = loop;
}

// 1 while it has samples to give
static inline int voice_busy(const voice_t *v) {
  const seq_t *s = &v->seq;
  return s->score != 0 && (s->left != 0 || s->i < s->score->n || s->loop);
}

// the voice's next sample: sequencer, oscillator, waveform, envelope, amplifier
static inline int32_t voice_sample(voice_t *v) {
  if (!seq_next(v)) {
    return 0;
  }
  int32_t w = wave_square(osc_step(&v->osc));
  return vca(w, env_step(&v->env));
}

#endif  // SYNTH_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
