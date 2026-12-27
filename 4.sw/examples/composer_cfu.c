// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, part 4: step 1's composer, its output layer on the MAC
// instruction (mac_cfu.h; lab 22's step 4 bitstream). composer_table.h as
// in composer.c.
//
// 1. The first layer: as composer.c, 8 rows added up, no multiply. The
//    instruction has nothing to do here: it multiplies.
// 2. The output layer: 30 rows of 32 weights, 8 words each, so 8 mac4
//    instructions a logit. The scale and the bias on the CPU, as step 1.
// 3. The draw: on the CPU, as composer.c.
//
// First two tests: random words, mac4 against the C dot product; random
// windows, every logit against step 1's C. Then the four tunes of
// composer.c, on the console (quant.py composes the same), with their
// clocks. Then a tune after another on the speaker, without end.
//==========================================================================

#include "edusoc.h"
#include "audio.h"
#include "synth.h"
#include "mac_cfu.h"
#include "composer_table.h"

#define MAX_NOTES 96u
#define EDGE      0u   // the code before the first note, and after the last
#define NOTE_REST 1u   // a pitch's code: a rest
#define CHECKS    64u  // random windows for the test
#define WORDS     64u  // random word pairs for the test

static uint32_t rnd;  // never 0

static uint32_t random32(void) {  // xorshift32 (Marsaglia)
  rnd ^= rnd << 13;
  rnd ^= rnd >> 17;
  rnd ^= rnd << 5;
  return rnd;
}

//--------------------------------------
// The network: the output layer on the instruction
//--------------------------------------

// the hidden layer, ReLU, back to int8: step 1's C
static void hidden(const uint8_t *pitch, const uint8_t *length, int8_t *a) {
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
  for (uint32_t i = 0; i < HIDDEN; i++) {  // rounded, not floored
    int32_t v = h[i] < 0 ? 0 : (h[i] + ((1 << HID_SHIFT) >> 1)) >> HID_SHIFT;
    a[i]      = (int8_t)(v > 127 ? 127 : v);
  }
}

// the output layer: logit[code], in 1/16 bits; a word-aligned (inlined,
// as a call would add to the clocks of network())
static inline __attribute__((always_inline)) void output(const int8_t *a, int32_t *logit) {
  for (uint32_t k = 0; k < CODES; k++) {
    int32_t z = mac_row(out_rows[k], a, HIDDEN / 4u);
    logit[k]  = (z * OUT_MUL + out_bias[k] + (1 << (OUT_SHIFT - 1))) >> OUT_SHIFT;
  }
}

// logit[code] from the last notes (0: the latest)
static void network(const uint8_t *pitch, const uint8_t *length, int32_t *logit) {
  int8_t a[HIDDEN] __attribute__((aligned(4)));
  hidden(pitch, length, a);
  output(a, logit);
}

//--------------------------------------
// Step 1's network on the CPU, for the test
//--------------------------------------
static inline __attribute__((always_inline)) void output_cpu(const int8_t *a, int32_t *logit) {
  for (uint32_t k = 0; k < CODES; k++) {
    int32_t z = 0;
    for (uint32_t i = 0; i < HIDDEN; i++) {
      z += a[i] * out_rows[k][i];
    }
    logit[k] = (z * OUT_MUL + out_bias[k] + (1 << (OUT_SHIFT - 1))) >> OUT_SHIFT;
  }
}

static void network_cpu(const uint8_t *pitch, const uint8_t *length, int32_t *logit) {
  int8_t a[HIDDEN];
  hidden(pitch, length, a);
  output_cpu(a, logit);
}

// a note's clocks, layer by layer: the first layer, then the output layer
// in step 1's C and with mac4
static void profile(void) {
  uint8_t  pitch[WINDOW] = {0}, length[WINDOW] = {0};
  int8_t   a[HIDDEN] __attribute__((aligned(4)));
  int32_t  logit[CODES];
  uint32_t t0 = cycles();
  hidden(pitch, length, a);
  uint32_t t1 = cycles();
  output_cpu(a, logit);
  uint32_t t2 = cycles();
  output(a, logit);
  uint32_t t3 = cycles();
  uart_puts("\ncomposer_cfu: the first layer ");
  uart_putdec(t1 - t0);
  uart_puts(" clocks; the output layer ");
  uart_putdec(t2 - t1);
  uart_puts(" in C, ");
  uart_putdec(t3 - t2);
  uart_puts(" with mac4");
}

// 4 int8 products of two words, added up: what mac4 adds
static int32_t dot4_cpu(uint32_t w, uint32_t x) {
  int32_t s = 0;
  for (uint32_t b = 0; b < 32u; b += 8u) {
    s += (int8_t)(w >> b) * (int8_t)(x >> b);
  }
  return s;
}

// random word pairs, in a chain: mac4z, then mac4 on; the sums that differ
static uint32_t check_words(void) {
  uint32_t bad  = 0;
  int32_t  want = 0;
  rnd           = 0x7654321u;
  for (uint32_t n = 0; n < WORDS; n++) {
    uint32_t w = random32(), x = random32();
    int32_t  got = n % 8u == 0 ? mac4z(w, x) : mac4(w, x);
    want         = (n % 8u == 0 ? 0 : want) + dot4_cpu(w, x);
    bad += got != want;
  }
  return bad;
}

// random windows: the instruction's logits against the CPU's; the windows
// that differ
static uint32_t check(void) {
  uint8_t  pitch[WINDOW], length[WINDOW];
  int32_t  got[CODES], want[CODES];
  uint32_t bad = 0;
  rnd          = 0x1234567u;
  for (uint32_t n = 0; n < CHECKS; n++) {
    for (uint32_t j = 0; j < WINDOW; j++) {
      pitch[j]  = (uint8_t)(random32() % PITCHES);
      length[j] = (uint8_t)(random32() % LENGTHS);
    }
    network(pitch, length, got);
    network_cpu(pitch, length, want);
    for (uint32_t k = 0; k < CODES; k++) {
      if (got[k] != want[k]) {
        bad++;
        break;
      }
    }
  }
  return bad;
}

//--------------------------------------
// The draw and the tune: composer.c's
//--------------------------------------

// one of n codes, drawn by their logits; skip: a code never drawn, or n
static uint32_t draw(const int32_t *logit, uint32_t n, uint32_t skip) {
  uint32_t w[PITCHES];
  int32_t  top   = logit[0];
  uint32_t total = 0;
  for (uint32_t k = 1; k < n; k++) {
    top = logit[k] > top ? logit[k] : top;
  }
  for (uint32_t k = 0; k < n; k++) {
    uint32_t d = (uint32_t)(top - logit[k]);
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

static uint32_t t_net;  // the clocks in network(), for the console

// a new tune; its notes
static uint32_t compose(note_t *tune, uint32_t seed) {
  uint8_t  pitch[WINDOW], length[WINDOW];  // the last notes, 0: the latest
  int32_t  logit[CODES];
  uint32_t n;
  for (uint32_t j = 0; j < WINDOW; j++) {
    pitch[j] = length[j] = EDGE;
  }
  rnd   = seed * 0x9E3779B9u;  // small seeds, far apart
  t_net = 0;
  for (n = 0; n < MAX_NOTES; n++) {
    uint32_t t0 = cycles();
    network(pitch, length, logit);
    t_net += cycles() - t0;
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
  uint32_t bad_words = check_words();
  uint32_t bad       = check();
  uart_puts("\ncomposer_cfu: ");
  uart_putdec(WORDS);
  uart_puts(" words, mac4 as the C dot product: ");
  uart_puts(bad_words == 0 ? "pass" : "FAIL");
  uart_puts("\ncomposer_cfu: ");
  uart_putdec(CHECKS);
  uart_puts(" windows, every logit as the CPU's: ");
  uart_puts(bad == 0 ? "pass" : "FAIL");
  profile();
  for (uint32_t seed = 1; seed <= 4; seed++) {
    uint32_t t0 = cycles();
    uint32_t n  = compose(tune, seed);
    uint32_t t  = cycles() - t0;
    uart_puts("\ncomposer_cfu: seed ");
    uart_putdec(seed);
    uart_puts(": ");
    uart_putdec(n);
    uart_puts(" notes, ");
    uart_putdec(t / n);
    uart_puts(" clocks each, the network ");
    uart_putdec(t_net / n);
    uart_puts("\ntune:");
    for (uint32_t i = 0; i < n; i++) {
      uart_putc(' ');
      uart_putdec(tune[i].note);
      uart_putc('.');
      uart_putdec(tune[i].len);
    }
  }
  uart_puts("\ncomposer_cfu: done; a key: the next tune\n");

  voice_t v;
  synth_rate = audio_rate();
  audio_enable(1);
  for (uint32_t seed = 1;; seed++) {
    score.n = compose(tune, seed);
    uart_puts("composer_cfu: plays ");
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
