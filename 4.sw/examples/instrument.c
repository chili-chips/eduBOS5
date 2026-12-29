// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, bonus 1: which instrument plays a note? (mac.h; lab 22's step 3
// bitstream). instrument_table.h: from BONUS_1---Correlator/correlator.py.
//
// A note is 32 numbers: the levels of its harmonics. Two ways to name it:
//   the correlator  a dot product with each instrument's template; the
//                   largest wins. One dense layer of 5 rows, no bias
//   the network     32 inputs, 16 ReLU units, 5 logits; the largest wins
// Each on the CPU and on the MAC array: the MAC's answers against the
// CPU's, then the picks on the console (correlator.py expect prints the
// same) and the clocks a note of all four.
//==========================================================================

#include "edusoc.h"
#include "mac.h"
#include "instrument_table.h"

#define X_HIDDEN 32u  // the network's hidden layer in X, after the note

static uint8_t pick_corr[I_NOTES], pick_net[I_NOTES];
static uint8_t mac_corr[I_NOTES], mac_net[I_NOTES];

// the first largest of n scores
static uint32_t argmax(const int32_t *s, uint32_t n) {
  uint32_t best = 0;
  for (uint32_t k = 1; k < n; k++) {
    if (s[k] > s[best]) {
      best = k;
    }
  }
  return best;
}

//--------------------------------------
// The CPU
//--------------------------------------
static int32_t dot8(const int8_t *a, const int8_t *b, uint32_t n) {
  int32_t s = 0;
  for (uint32_t i = 0; i < n; i++) {
    s += a[i] * b[i];
  }
  return s;
}

// (dot x mul + bias) >> sh, rounded half up, as the MAC
static int32_t post(int32_t dot, int32_t mul, int32_t bias, uint32_t sh) {
  return (dot * mul + bias + (sh ? 1 << (sh - 1u) : 0)) >> sh;
}

static uint32_t corr_cpu(const int8_t *q) {
  int32_t s[I_KINDS];
  for (uint32_t k = 0; k < I_KINDS; k++) {
    s[k] = dot8(i_tmpl[k], q, I_HARM);
  }
  return argmax(s, I_KINDS);
}

static uint32_t net_cpu(const int8_t *q) {
  int8_t  h[I_HIDDEN];
  int32_t y[I_KINDS];
  for (uint32_t j = 0; j < I_HIDDEN; j++) {
    int32_t a = post(dot8(i_w1[j], q, I_HARM), i_mul1[j], i_b1[j], I_SH1);
    h[j]      = (int8_t)(a < 0 ? 0 : a > 127 ? 127 : a);  // ReLU, clamped to int8
  }
  for (uint32_t k = 0; k < I_KINDS; k++) {
    y[k] = post(dot8(i_w2[k], h, I_HIDDEN), i_mul2[k], i_b2[k], I_SH2);
  }
  return argmax(y, I_KINDS);
}

//--------------------------------------
// The MAC array
//--------------------------------------
static mac_layer_t l_corr, l_net1, l_net2;

static void mac_load(void) {
  uint32_t c = 0, p = 0;
  mac_init();
  l_corr = mac_layer(c, I_KINDS, I_HARM, 0, 0, 0, p, 0, INT32_MIN, INT32_MAX);
  for (uint32_t k = 0; k < I_KINDS; k++) {
    c = mac_load_row(c, i_tmpl[k], I_HARM);
    mac_load_post(p++, 0, 1);  // the plain dot product
  }
  l_net1 = mac_layer(c, I_HIDDEN, I_HARM, 0, 1, X_HIDDEN, p, I_SH1, 0, 127);
  for (uint32_t j = 0; j < I_HIDDEN; j++) {
    c = mac_load_row(c, i_w1[j], I_HARM);
    mac_load_post(p++, i_b1[j], i_mul1[j]);
  }
  l_net2 = mac_layer(c, I_KINDS, I_HIDDEN, X_HIDDEN, 0, 0, p, I_SH2, INT32_MIN, INT32_MAX);
  for (uint32_t k = 0; k < I_KINDS; k++) {
    c = mac_load_row(c, i_w2[k], I_HIDDEN);
    mac_load_post(p++, i_b2[k], i_mul2[k]);
  }
}

// the note into X: 8 words
static void mac_note(const int8_t *q) {
  const uint32_t *w = (const uint32_t *)q;
  for (uint32_t i = 0; i < I_HARM / 4u; i++) {
    MAC_X[i] = w[i];
  }
}

static uint32_t mac_pick(uint32_t rows) {
  int32_t s[I_KINDS];
  for (uint32_t k = 0; k < rows; k++) {
    s[k] = mac_out(k);  // the first waits for the layer
  }
  return argmax(s, rows);
}

static uint32_t corr_mac(const int8_t *q) {
  mac_note(q);
  mac_dense(&l_corr);
  return mac_pick(I_KINDS);
}

static uint32_t net_mac(const int8_t *q) {
  mac_note(q);
  mac_dense(&l_net1);
  mac_dense(&l_net2);  // waits for the first
  return mac_pick(I_KINDS);
}

//--------------------------------------
// The console
//--------------------------------------
static void picks(const char *tag, const uint8_t *p) {
  for (uint32_t n = 0; n < I_NOTES; n++) {
    if (n % 32u == 0) {
      uart_puts(n ? "\n" : "");
      uart_puts(tag);
    }
    uart_putc((char)('0' + p[n]));
  }
  uart_puts("\n");
}

static void clocks(const char *what, uint32_t t) {
  uart_puts("instrument: ");
  uart_puts(what);
  uart_putdec(t / I_NOTES);
  uart_puts(" clocks a note\n");
}

int main(void) {
  mac_load();
  uint32_t t[4];

  t[0] = cycles();
  for (uint32_t n = 0; n < I_NOTES; n++) {
    pick_corr[n] = (uint8_t)corr_cpu(i_note[n]);
  }
  t[0] = cycles() - t[0];
  t[1] = cycles();
  for (uint32_t n = 0; n < I_NOTES; n++) {
    pick_net[n] = (uint8_t)net_cpu(i_note[n]);
  }
  t[1] = cycles() - t[1];
  t[2] = cycles();
  for (uint32_t n = 0; n < I_NOTES; n++) {
    mac_corr[n] = (uint8_t)corr_mac(i_note[n]);
  }
  t[2] = cycles() - t[2];
  t[3] = cycles();
  for (uint32_t n = 0; n < I_NOTES; n++) {
    mac_net[n] = (uint8_t)net_mac(i_note[n]);
  }
  t[3] = cycles() - t[3];

  uint32_t bad = 0, right_c = 0, right_n = 0;
  for (uint32_t n = 0; n < I_NOTES; n++) {
    bad += (mac_corr[n] != pick_corr[n]) + (mac_net[n] != pick_net[n]);
    right_c += (pick_corr[n] == i_truth[n]);
    right_n += (pick_net[n] == i_truth[n]);
  }
  picks("corr: ", pick_corr);
  picks("net: ", pick_net);
  clocks("correlator, CPU ", t[0]);
  clocks("network, CPU ", t[1]);
  clocks("correlator, MAC ", t[2]);
  clocks("network, MAC ", t[3]);
  uart_puts("instrument: ");
  uart_putdec(I_NOTES);
  uart_puts(" notes; right: correlator ");
  uart_putdec(right_c);
  uart_puts(", network ");
  uart_putdec(right_n);
  uart_puts("\ninstrument: the MAC's picks as the CPU's: ");
  uart_puts(bad == 0 ? "pass" : "FAIL");
  uart_puts("\ninstrument: done\n");
  for (;;) {
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
