// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, part 0: a composer that only counts. markov_table.h holds what
// follows each two notes in the sevdalinkas, and how often. From the last two
// notes, the next one is drawn by those odds; the lengths the same way.
//
// First four tunes on the console, for the bench (markov.py composes the
// same). Then a new tune after each other on the speaker, without end; a
// key on the console: the next one.
//==========================================================================

#include "edusoc.h"
#include "audio.h"
#include "synth.h"
#include "markov_table.h"

#define MAX_NOTES 96u
#define EDGE      0u  // the code before the first note, and after the last
#define NOTE_REST 1u  // a pitch's code: a rest

static uint32_t rnd;  // never 0

static uint32_t random32(void) {  // xorshift32 (Marsaglia)
  rnd ^= rnd << 13;
  rnd ^= rnd >> 17;
  rnd ^= rnd << 5;
  return rnd;
}

// one of these codes, drawn by how often each was counted
static uint32_t draw(const odds_t *o, const odds_t *end) {
  uint32_t total = 0;
  for (const odds_t *i = o; i < end; i++) {
    total += i->count;
  }
  uint32_t r = (uint32_t)(((uint64_t)random32() * total) >> 32);  // 0 to total - 1
  while (r >= o->count) {
    r -= o->count;
    o++;
  }
  return o->code;
}

// a new tune; its notes
static uint32_t compose(note_t *tune, uint32_t seed) {
  uint32_t a = EDGE, b = EDGE;  // the last two pitches
  uint32_t c = EDGE, d = EDGE;  // ... and lengths
  uint32_t n;
  rnd = seed * 0x9E3779B9u;  // small seeds, far apart
  for (n = 0; n < MAX_NOTES; n++) {
    const uint16_t *f = &pitch_first[a * PITCHES + b];
    uint32_t        p = draw(&pitch_odds[f[0]], &pitch_odds[f[1]]);
    if (p == EDGE) {
      break;
    }
    f            = &length_first[c * LENGTHS + d];
    uint32_t l   = draw(&length_odds[f[0]], &length_odds[f[1]]);
    a            = b;
    b            = p;
    c            = d;
    d            = l;
    tune[n].note = (uint8_t)(p == NOTE_REST ? REST : PITCH_0 + p);
    tune[n].len  = lens[l];
  }
  return n;
}

static note_t  tune[MAX_NOTES];
static score_t score = {"a tune", tune, 0, 208333};  // a sixteenth at 72 quarters a minute

int main(void) {
  for (uint32_t seed = 1; seed <= 4; seed++) {
    uint32_t t0 = cycles();
    uint32_t n  = compose(tune, seed);
    uint32_t t  = cycles() - t0;
    uart_puts("\nmarkov: seed ");
    uart_putdec(seed);
    uart_puts(": ");
    uart_putdec(n);
    uart_puts(" notes, ");
    uart_putdec(t / n);
    uart_puts(" clocks each\ntune:");
    for (uint32_t i = 0; i < n; i++) {
      uart_putc(' ');
      uart_putdec(tune[i].note);
      uart_putc('.');
      uart_putdec(tune[i].len);
    }
  }
  uart_puts("\nmarkov: done; a key: the next tune\n");

  voice_t v;
  synth_rate = audio_rate();
  audio_enable(1);
  for (uint32_t seed = 1;; seed++) {
    score.n = compose(tune, seed);
    uart_puts("markov: plays ");
    uart_putdec(seed);
    uart_putc('\n');
    voice_init(&v, 4000, synth_rate / 375u);
    voice_play(&v, &score, 0);
    while (voice_busy(&v) && uart_getc() < 0) {
      audio_put((int16_t)voice_sample(&v), 0);
    }
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
