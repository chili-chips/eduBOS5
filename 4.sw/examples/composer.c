// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, part 1: the composer as a small neural network, in int8.
// composer_table.h holds it, trained on the sevdalinka library. From the
// last WINDOW notes, the odds of the next pitch and length; a draw by them,
// as markov.c draws.
//
// 1. The hidden sums: a row a note's pitch and a row its length, added up.
//    The note vectors and the first layer are folded into these rows, so
//    there is no multiply here.
// 2. ReLU, then a rounded shift back to int8.
// 3. The output layer: int8 times int8 into int32; one multiply and a shift
//    make each sum a logit in 1/16 bits.
// 4. A code's odds: 2 to the power of (its logit - the top one) / 16, from
//    a 16-entry table and a shift. No float, no division.
//
// First four tunes on the console, for the bench (quant.py composes the
// same). Then a new tune after each other on the speaker, without end; a
// key on the console: the next one.
//==========================================================================

#include "edusoc.h"
#include "audio.h"
#include "synth.h"
#include "composer_table.h"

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

// logit[code], in 1/16 bits, from the last notes (0: the latest)
static void network(const uint8_t *pitch, const uint8_t *length, int32_t *logit) {
  int32_t h[HIDDEN];
  for (uint32_t i = 0; i < HIDDEN; i++) {
    h[i] = first_bias[i];
  }
  for (uint32_t j = 0; j < WINDOW; j++) {
    const int8_t *p = first_rows[j][pitch[j]];
    const int8_t *l = first_rows[j][PITCHES + length[j]];
    for (uint32_t i = 0; i < HIDDEN; i++) {
      h[i] += p[i] + l[i];
    }
  }
  int8_t a[HIDDEN];  // ReLU, back to int8: rounded, not floored
  for (uint32_t i = 0; i < HIDDEN; i++) {
    int32_t v = h[i] < 0 ? 0 : (h[i] + ((1 << HID_SHIFT) >> 1)) >> HID_SHIFT;
    a[i]      = (int8_t)(v > 127 ? 127 : v);
  }
  for (uint32_t k = 0; k < CODES; k++) {
    int32_t z = 0;
    for (uint32_t i = 0; i < HIDDEN; i++) {
      z += a[i] * out_rows[k][i];
    }
    logit[k] = (z * OUT_MUL + out_bias[k] + (1 << (OUT_SHIFT - 1))) >> OUT_SHIFT;
  }
}

// one of n codes, drawn by their logits; skip: a code never drawn, or n
static uint32_t draw(const int32_t *logit, uint32_t n, uint32_t skip) {
  uint32_t w[PITCHES];
  int32_t  top   = logit[0];
  uint32_t total = 0;
  for (uint32_t k = 1; k < n; k++) {
    top = logit[k] > top ? logit[k] : top;
  }
  for (uint32_t k = 0; k < n; k++) {
    uint32_t d = (uint32_t)(top - logit[k]);  // the shift floors: at most 1 of 32768
    w[k]       = (d >> 4) < 16u && k != skip ? (uint32_t)exp2_q15[d & 15u] >> (d >> 4) : 0u;
    total += w[k];
  }
  uint32_t r = (uint32_t)(((uint64_t)random32() * total) >> 32);  // 0 to total - 1
  uint32_t k = 0;
  while (r >= w[k]) {
    r -= w[k];
    k++;
  }
  return k;
}

// a new tune; its notes
static uint32_t compose(note_t *tune, uint32_t seed) {
  uint8_t  pitch[WINDOW], length[WINDOW];  // the last notes, 0: the latest
  int32_t  logit[CODES];
  uint32_t n;
  for (uint32_t j = 0; j < WINDOW; j++) {
    pitch[j] = length[j] = EDGE;
  }
  rnd = seed * 0x9E3779B9u;  // small seeds, far apart
  for (n = 0; n < MAX_NOTES; n++) {
    network(pitch, length, logit);
    uint32_t p = draw(logit, PITCHES, PITCHES);
    if (p == EDGE) {
      break;
    }
    uint32_t l = draw(&logit[PITCHES], LENGTHS, EDGE);  // a length is never the edge
    for (uint32_t j = WINDOW - 1; j > 0; j--) {
      pitch[j]  = pitch[j - 1];
      length[j] = length[j - 1];
    }
    pitch[0]     = (uint8_t)p;
    length[0]    = (uint8_t)l;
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
    uart_puts("\ncomposer: seed ");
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
  uart_puts("\ncomposer: done; a key: the next tune\n");

  voice_t v;
  synth_rate = audio_rate();
  audio_enable(1);
  for (uint32_t seed = 1;; seed++) {
    score.n = compose(tune, seed);
    uart_puts("composer: plays ");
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
