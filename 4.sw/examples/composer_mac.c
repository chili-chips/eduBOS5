// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, part 3: step 1's composer, its two layers on the MAC array
// (mac.h; lab 22's step 3 bitstream). composer_table.h as in composer.c.
//
// 1. The first layer, as a dense one: its inputs a 1 for each of the 8
//    codes in the window (pitch and length at each place), 0 for the rest
//    of the 120. The note vectors folded into it as in step 1, so the MAC
//    multiplies 112 zeros of 120: still faster than the CPU's 8 lookups.
//    ReLU and the shift back to int8 are its clamp and shift; its 32
//    outputs stay in X for the next layer.
// 2. The output layer: 30 logits in 1/16 bits, into R.
// 3. The draw: on the CPU, as composer.c.
//
// First a test: random windows, every logit of the MAC against step 1's
// C on the CPU. Then the four tunes of composer.c, on the console (quant.py
// composes the same), with their clocks. Then a tune after another on the
// speaker, without end.
//==========================================================================

#include "edusoc.h"
#include "audio.h"
#include "synth.h"
#include "mac.h"
#include "composer_table.h"

#define MAX_NOTES 96u
#define EDGE      0u                // the code before the first note, and after the last
#define NOTE_REST 1u                // a pitch's code: a rest
#define IN_COLS   (WINDOW * CODES)  // the first layer's inputs: a code at a place
#define X_HIDDEN  128u              // the hidden layer in X: after the 120 inputs
#define CHECKS    64u               // random windows for the test

static uint32_t rnd;  // never 0

static uint32_t random32(void) {  // xorshift32 (Marsaglia)
  rnd ^= rnd << 13;
  rnd ^= rnd >> 17;
  rnd ^= rnd << 5;
  return rnd;
}

//--------------------------------------
// The network on the MAC array
//--------------------------------------
static mac_layer_t hidden, out;
static uint8_t     hot[2u * WINDOW];  // the inputs at 1 now

// the weights into W, the scales into P: once
static void mac_load(void) {
  int8_t   row[IN_COLS];
  uint32_t c = 0;
  mac_init();
  for (uint32_t i = 0; i < HIDDEN; i++) {  // hidden unit i: its weight for each code
    for (uint32_t j = 0; j < WINDOW; j++) {
      for (uint32_t k = 0; k < CODES; k++) {
        row[j * CODES + k] = first_rows[j][k][i];
      }
    }
    c = mac_load_row(c, row, IN_COLS);
    mac_load_post(i, first_bias[i], 1);
  }
  hidden = mac_layer(0, HIDDEN, IN_COLS, 0, 1, X_HIDDEN, 0, HID_SHIFT, 0, 127);
  out    = mac_layer(c, CODES, HIDDEN, X_HIDDEN, 0, 0, HIDDEN, OUT_SHIFT, INT32_MIN, INT32_MAX);
  for (uint32_t k = 0; k < CODES; k++) {
    c = mac_load_row(c, out_rows[k], HIDDEN);
    mac_load_post(HIDDEN + k, out_bias[k], OUT_MUL);
  }
  for (uint32_t j = 0; j < 2u * WINDOW; j++) {
    hot[j] = 0;
  }
}

// logit[code], in 1/16 bits, from the last notes (0: the latest)
static void network(const uint8_t *pitch, const uint8_t *length, int32_t *logit) {
  for (uint32_t j = 0; j < WINDOW; j++) {  // the window, as 1s in X
    mac_x(hot[2u * j], 0);
    mac_x(hot[2u * j + 1u], 0);
    hot[2u * j]      = (uint8_t)(j * CODES + pitch[j]);
    hot[2u * j + 1u] = (uint8_t)(j * CODES + PITCHES + length[j]);
    mac_x(hot[2u * j], 1);
    mac_x(hot[2u * j + 1u], 1);
  }
  mac_dense(&hidden);
  mac_dense(&out);  // its registers wait for the first layer
  for (uint32_t k = 0; k < CODES; k++) {
    logit[k] = mac_out(k);  // the first waits for the second
  }
}

//--------------------------------------
// Step 1's network on the CPU, for the test
//--------------------------------------
static void network_cpu(const uint8_t *pitch, const uint8_t *length, int32_t *logit) {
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

// random windows: the MAC's logits against the CPU's; the windows that differ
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
  uint32_t t0 = cycles();
  mac_load();
  uint32_t t_load = cycles() - t0;
  uint32_t bad    = check();
  uart_puts("\ncomposer_mac: ");
  uart_putdec(1u << mac_log2n);
  uart_puts(" lanes, the weights loaded in ");
  uart_putdec(t_load);
  uart_puts(" clocks");
  uart_puts("\ncomposer_mac: ");
  uart_putdec(CHECKS);
  uart_puts(" windows, every logit as the CPU's: ");
  uart_puts(bad == 0 ? "pass" : "FAIL");
  for (uint32_t seed = 1; seed <= 4; seed++) {
    mac_clear();
    t0         = cycles();
    uint32_t n = compose(tune, seed);
    uint32_t t = cycles() - t0;
    uart_puts("\ncomposer_mac: seed ");
    uart_putdec(seed);
    uart_puts(": ");
    uart_putdec(n);
    uart_puts(" notes, ");
    uart_putdec(t / n);
    uart_puts(" clocks each, the MAC busy ");
    uart_putdec(mac_clocks() / n);
    uart_puts("\ntune:");
    for (uint32_t i = 0; i < n; i++) {
      uart_putc(' ');
      uart_putdec(tune[i].note);
      uart_putc('.');
      uart_putdec(tune[i].len);
    }
  }
  uart_puts("\ncomposer_mac: done; a key: the next tune\n");

  voice_t v;
  synth_rate = audio_rate();
  audio_enable(1);
  for (uint32_t seed = 1;; seed++) {
    score.n = compose(tune, seed);
    uart_puts("composer_mac: plays ");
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
