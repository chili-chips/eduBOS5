// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, step 6: an FIR filter on the MAC array, X as a ring (mac_ring.h;
// lab 22's step 6 bitstream). fir_table.h: a clarinet's A4 and 32 taps of
// a low-pass, from LAB_6---MacRing/fir.py.
//
//   y[n] = (sum c[k] x[n - k] + 128) >> 8, clamped to int8
//
// The same dot product as a dense layer's row, over a window that slides
// one sample at a time. On the MAC: one push and one read a sample. On
// the CPU: a ring of its own, and 32 multiplies.
//
// Every output of the MAC against the CPU's, then the outputs on the
// console (fir.py expect prints the same) and the clocks a sample.
//==========================================================================

#include "edusoc.h"
#include "mac_ring.h"
#include "fir_table.h"

#define RING_LOG2 6u  // 64 bytes: room for the 32 taps
#define RING      (1u << RING_LOG2)

static int8_t y_mac[FIR_SAMPLES];
static int8_t y_cpu[FIR_SAMPLES];

// the MAC: the taps backwards, as the window starts with its oldest sample
static void fir_load(void) {
  int8_t rev[FIR_TAPS];
  for (uint32_t k = 0; k < FIR_TAPS; k++) {
    rev[k] = fir_c[FIR_TAPS - 1u - k];
  }
  mac_init();  // X to zeros: the samples before the first
  mac_load_row(0, rev, FIR_TAPS);
  mac_load_post(0, 0, 1);  // no bias, mul 1
  mac_layer_t l = mac_layer(0, 1, FIR_TAPS, 0, 0, 0, 0, FIR_SHIFT, -128, 127);
  mac_ring_layer(&l);
  mac_ring(RING_LOG2);
}

// a sample in, its output out
static inline int8_t fir_mac(int8_t x) {
  mac_push(x);
  return (int8_t)mac_out(0);
}

// the CPU: its own ring, the newest sample at head
static int8_t   ring[RING];
static uint32_t head;

static int8_t fir_cpu(int8_t x) {
  head       = (head + 1u) & (RING - 1u);
  ring[head] = x;
  int32_t s  = 1 << (FIR_SHIFT - 1u);
  for (uint32_t k = 0; k < FIR_TAPS; k++) {
    s += fir_c[k] * ring[(head - k) & (RING - 1u)];
  }
  s >>= FIR_SHIFT;
  return (int8_t)(s < -128 ? -128 : (s > 127 ? 127 : s));
}

static void putint(int32_t v) {
  if (v < 0) {
    uart_putc('-');
    v = -v;
  }
  uart_putdec((uint32_t)v);
}

int main(void) {
  fir_load();
  for (uint32_t i = 0; i < RING; i++) {
    ring[i] = 0;
  }
  head = 0;

  uint32_t t0 = cycles();
  for (uint32_t n = 0; n < FIR_SAMPLES; n++) {
    y_mac[n] = fir_mac(fir_x[n]);
  }
  uint32_t t_mac = cycles() - t0;
  t0             = cycles();
  for (uint32_t n = 0; n < FIR_SAMPLES; n++) {
    y_cpu[n] = fir_cpu(fir_x[n]);
  }
  uint32_t t_cpu = cycles() - t0;

  uint32_t bad = 0;
  for (uint32_t n = 0; n < FIR_SAMPLES; n++) {
    bad += (y_mac[n] != y_cpu[n]);
  }
  for (uint32_t n = 0; n < FIR_SAMPLES; n++) {
    if (n % 16u == 0) {
      uart_puts("\nfir: ");
    }
    else {
      uart_putc(' ');
    }
    putint(y_mac[n]);
  }
  uart_puts("\nfir_ring: ");
  uart_putdec(1u << mac_log2n);
  uart_puts(" lanes, ");
  uart_putdec(FIR_TAPS);
  uart_puts(" taps; a sample: ");
  uart_putdec(t_mac / FIR_SAMPLES);
  uart_puts(" clocks on the MAC, ");
  uart_putdec(t_cpu / FIR_SAMPLES);
  uart_puts(" on the CPU");
  uart_puts("\nfir_ring: ");
  uart_putdec(FIR_SAMPLES);
  uart_puts(" samples, every one as the CPU's: ");
  uart_puts(bad == 0 ? "pass" : "FAIL");
  uart_puts("\nfir_ring: done\n");
  for (;;) {
  }
}

// -----------------------------------------------------------------------------
