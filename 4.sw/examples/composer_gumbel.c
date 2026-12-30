// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, step 7: step 3's composer (composer_mac.c), and where its clocks
// go once the network is fast: the draw. Lab 22's step 7 bitstream (the
// MAC array with the draw in its output stage, mac_draw.h).
//
// Three ways to draw a code from its logits, the same network:
//   1. step 3's: weights from a table, their sum, a random number in it,
//      a search. Profiled: the network, the draw, the rest
//   2. the Gumbel-max trick in C: each logit plus random noise from a
//      table (gumbel_table.h), the largest wins. One pass, no sum
//   3. the same in the MAC's output stage: the CPU reads one number
//
// 2 and 3 draw the same rows from the same random numbers: the test.
// Their tunes are on the console (gumbel.py tune composes the same).
//==========================================================================

#include "edusoc.h"
#include "audio.h"
#include "synth.h"
#include "mac_draw.h"
#include "composer_table.h"
#include "gumbel_table.h"

#define MAX_NOTES 96u
#define EDGE      0u                // the code before the first note, and after the last
#define NOTE_REST 1u                // a pitch's code: a rest
#define IN_COLS   (WINDOW * CODES)  // the first layer's inputs: a code at a place
#define X_HIDDEN  128u              // the hidden layer in X: after the 120 inputs
#define CHECKS    16u               // random windows for the test of the logits

static uint32_t rnd;  // never 0

static uint32_t random32(void) {  // xorshift32 (Marsaglia)
  rnd ^= rnd << 13;
  rnd ^= rnd >> 17;
  rnd ^= rnd << 5;
  return rnd;
}

//--------------------------------------
// The network on the MAC array, as composer_mac.c; the output layer also
// as two, pitches and lengths, for the draw
//--------------------------------------
static mac_layer_t hidden, out, out_p, out_l;
static uint8_t     hot[2u * WINDOW];  // the inputs at 1 now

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
  out_p  = mac_layer(c, PITCHES, HIDDEN, X_HIDDEN, 0, 0, HIDDEN, OUT_SHIFT, INT32_MIN, INT32_MAX);
  // the lengths but the edge: a length is never the edge
  uint32_t c_l = c + (PITCHES + 1u) * mac_chunks(HIDDEN);
  out_l = mac_layer(c_l, LENGTHS - 1u, HIDDEN, X_HIDDEN, 0, 0, HIDDEN + PITCHES + 1u, OUT_SHIFT,
                    INT32_MIN, INT32_MAX);
  for (uint32_t k = 0; k < CODES; k++) {
    c = mac_load_row(c, out_rows[k], HIDDEN);
    mac_load_post(HIDDEN + k, out_bias[k], OUT_MUL);
  }
  for (uint32_t j = 0; j < 2u * WINDOW; j++) {
    hot[j] = 0;
  }
}

// the window, as 1s in X
static void window(const uint8_t *pitch, const uint8_t *length) {
  for (uint32_t j = 0; j < 2u * WINDOW; j++) {  // the last window's 1s out first:
    mac_x(hot[j], 0);                           // a 1 just set may share a place with an old one
  }
  for (uint32_t j = 0; j < WINDOW; j++) {
    hot[2u * j]      = (uint8_t)(j * CODES + pitch[j]);
    hot[2u * j + 1u] = (uint8_t)(j * CODES + PITCHES + length[j]);
    mac_x(hot[2u * j], 1);
    mac_x(hot[2u * j + 1u], 1);
  }
}

// logit[code], in 1/16 bits, from the last notes (0: the latest)
static void network(const uint8_t *pitch, const uint8_t *length, int32_t *logit) {
  window(pitch, length);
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
// The three draws: one of n codes from first on, by their logits
//--------------------------------------

// 1. step 3's (composer.c's): skip, a code never drawn, or n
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

// 2. Gumbel-max: the first of the largest 16 x logit + noise, in 1/256 bits
static inline uint32_t entry(uint32_t u) {
  if (u < 0x80000000u) {
    return u >> 23;
  }
  uint32_t v = ~u;
  if (v == 0) {
    return 384u + (27u << 4);
  }
  uint32_t z = (uint32_t)__builtin_clz(v);  // 1 to 31
  // the first 4 octaves: 5 bits, 32 steps each
  if (z <= 4u) {
    return 256u + ((z - 1u) << 5) + (((v << z) >> 26) & 31u);
  }
  return 384u + ((z - 5u) << 4) + (((v << z) >> 27) & 15u);
}

static uint32_t draw_gumbel(const int32_t *logit, uint32_t first, uint32_t n) {
  int32_t  best = 0;
  uint32_t pick = first;
  for (uint32_t k = first; k < n; k++) {
    int32_t s = 16 * logit[k] + gumbel_noise[entry(random32())];
    if (k == first || s > best) {
      best = s;
      pick = k;
    }
  }
  return pick;
}

// 3. in the MAC: the pitch layer, then the length layer, each a drawn row
static uint32_t draw_mac_pitch(const uint8_t *pitch, const uint8_t *length) {
  window(pitch, length);
  mac_dense(&hidden);
  mac_dense(&out_p);
  return mac_pick();  // waits for the layer and its draw
}

static uint32_t draw_mac_length(void) {
  mac_dense(&out_l);
  return mac_pick() + 1u;  // its rows start after the edge
}

//--------------------------------------
// The tune, by each draw
//--------------------------------------
enum { BY_STEP3, BY_GUMBEL, BY_MAC };

static uint32_t t_net, t_draw;  // step 3's way: the clocks in each

static uint32_t compose(note_t *tune, uint32_t seed, uint32_t by) {
  uint8_t  pitch[WINDOW], length[WINDOW];  // the last notes, 0: the latest
  int32_t  logit[CODES];
  uint32_t n, p, l;
  for (uint32_t j = 0; j < WINDOW; j++) {
    pitch[j] = length[j] = EDGE;
  }
  rnd = seed * 0x9E3779B9u;  // small seeds, far apart
  mac_seed(rnd);
  t_net = t_draw = 0;
  for (n = 0; n < MAX_NOTES; n++) {
    if (by == BY_STEP3) {
      uint32_t t0 = cycles();
      network(pitch, length, logit);
      uint32_t t1 = cycles();
      p           = draw(logit, PITCHES, PITCHES);
      l           = p == EDGE ? 0 : draw(&logit[PITCHES], LENGTHS, EDGE);
      t_net += t1 - t0;
      t_draw += cycles() - t1;
    }
    else if (by == BY_GUMBEL) {
      network(pitch, length, logit);
      p = draw_gumbel(logit, 0, PITCHES);
      l = p == EDGE ? 0 : draw_gumbel(&logit[PITCHES], 1, LENGTHS);
    }
    else {
      p = draw_mac_pitch(pitch, length);
      l = p == EDGE ? 0 : draw_mac_length();
    }
    if (p == EDGE) {
      break;
    }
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

static note_t  tune[MAX_NOTES], tune_c[MAX_NOTES];
static score_t score = {"a tune", tune, 0, 208333};  // a sixteenth at 72 quarters a minute

static void say(const char *what, uint32_t v) {
  uart_puts(what);
  uart_putdec(v);
}

int main(void) {
  mac_load();
  mac_draw_on(1);
  uint32_t bad = check();
  uart_puts("\ncomposer_gumbel: ");
  uart_putdec(CHECKS);
  uart_puts(" windows, every logit as the CPU's: ");
  uart_puts(bad == 0 ? "pass" : "FAIL");

  // 1. where step 3's clocks go
  uint32_t t0 = cycles();
  uint32_t n  = compose(tune, 2, BY_STEP3);
  uint32_t t  = cycles() - t0;
  say("\ncomposer_gumbel: step 3's draw, seed 2: ", t / n);
  say(" clocks a note: the network ", t_net / n);
  say(", the draw ", t_draw / n);
  say(", the rest ", (t - t_net - t_draw) / n);

  // 2 and 3, seed by seed; the same tune from both
  uint32_t same = 1;
  for (uint32_t seed = 1; seed <= 4; seed++) {
    t0             = cycles();
    uint32_t n_c   = compose(tune_c, seed, BY_GUMBEL);
    uint32_t t_c   = cycles() - t0;
    t0             = cycles();
    n              = compose(tune, seed, BY_MAC);
    uint32_t t_mac = cycles() - t0;
    same &= n == n_c;
    for (uint32_t i = 0; i < n && i < n_c; i++) {
      same &= tune[i].note == tune_c[i].note && tune[i].len == tune_c[i].len;
    }
    say("\ncomposer_gumbel: seed ", seed);
    say(": ", n);
    say(" notes; clocks a note, Gumbel-max in C ", t_c / n_c);
    say(", in the MAC ", t_mac / n);
    uart_puts("\ntune:");
    for (uint32_t i = 0; i < n; i++) {
      uart_putc(' ');
      uart_putdec(tune[i].note);
      uart_putc('.');
      uart_putdec(tune[i].len);
    }
  }
  uart_puts("\ncomposer_gumbel: 4 tunes, the MAC's draws as the C's: ");
  uart_puts(same ? "pass" : "FAIL");
  uart_puts("\ncomposer_gumbel: done; a key: the next tune\n");

  voice_t v;
  synth_rate = audio_rate();
  audio_enable(1);
  for (uint32_t seed = 1;; seed++) {
    score.n = compose(tune, seed, BY_MAC);
    uart_puts("composer_gumbel: plays ");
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
