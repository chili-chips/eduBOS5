// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, bonus 3: step 6's FIR filter (fir_ring.c), its outputs drained
// from the MAC's result queue by its hardware counters (mac_queue.h; lab
// 22's bonus 3 bitstream). fir_table.h: from LAB_6---MacRing/fir.py.
//
// 1. Flow control: push as many samples as there is room for results,
//    then pop as many as wait. No pointer in the firmware: the counters.
// 2. Overflow: push past the room on purpose. The flag goes up and stays
//    up; the results that fit are kept; a write of 1 clears the flag.
// Every output against the CPU's own filter; the outputs on the console
// (fir.py expect prints the same) and the clocks a sample.
//==========================================================================

#include "edusoc.h"
#include "mac_queue.h"
#include "fir_table.h"

#define RING_LOG2 6u  // 64 bytes: room for the 32 taps
#define RING      (1u << RING_LOG2)
#define IN_FLIGHT 1u  // results a push may still have on the way: its rows

static int8_t   y_mac[FIR_SAMPLES];
static int8_t   y_cpu[FIR_SAMPLES];
static uint32_t slots;

static void fir_load(void) {
  int8_t rev[FIR_TAPS];
  for (uint32_t k = 0; k < FIR_TAPS; k++) {
    rev[k] = fir_c[FIR_TAPS - 1u - k];
  }
  mac_init();
  mac_load_row(0, rev, FIR_TAPS);
  mac_load_post(0, 0, 1);
  mac_layer_t l = mac_layer(0, 1, FIR_TAPS, 0, 0, 0, 0, FIR_SHIFT, -128, 127);
  mac_ring_layer(&l);
  mac_ring(RING_LOG2);
  slots = mac_queue(1);
}

// the CPU's own filter, as fir_ring.c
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

// 1. bursts: push while there is room, pop what waits
static uint32_t bursts;

static void stream(void) {
  uint32_t in = 0, out = 0;
  while (out < FIR_SAMPLES) {
    uint32_t room = mac_free();
    room          = room > IN_FLIGHT ? room - IN_FLIGHT : 0;  // the last push may not be in yet
    for (; room > 0 && in < FIR_SAMPLES; room--) {
      mac_push(fir_x[in++]);
    }
    for (uint32_t n = mac_entries(); n > 0; n--) {
      y_mac[out++] = (int8_t)mac_pop();
    }
    bursts++;
  }
}

// 2. overflow on purpose: slots + 3 pushes, no pops
static uint32_t overflow_test(void) {
  uint32_t bad = 0;
  mac_init();  // X to zeros: the same start as stream()
  mac_ring(RING_LOG2);
  mac_queue(1);
  for (uint32_t i = 0; i < slots + 3u; i++) {
    mac_push(fir_x[i]);
  }
  (void)mac_out(0);  // waits for the last layer
  bad += (mac_overflow() != 1u) + (mac_entries() != slots) + (mac_free() != 0);
  mac_overflow_clear();
  bad += (mac_overflow() != 0);
  for (uint32_t i = 0; i < slots; i++) {  // the first ones are kept, in order
    bad += (mac_pop() != y_cpu[i]);
  }
  bad += (mac_entries() != 0) + (mac_free() != slots) + (mac_pop() != 0);  // empty reads 0
  return bad;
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
  stream();
  uint32_t t_mac = cycles() - t0;
  for (uint32_t n = 0; n < FIR_SAMPLES; n++) {
    y_cpu[n] = fir_cpu(fir_x[n]);
  }
  uint32_t bad = 0;
  for (uint32_t n = 0; n < FIR_SAMPLES; n++) {
    bad += (y_mac[n] != y_cpu[n]);
  }
  uint32_t bad_ovf = overflow_test();

  for (uint32_t n = 0; n < FIR_SAMPLES; n++) {
    if (n % 16u == 0) {
      uart_puts("\nfir: ");
    }
    else {
      uart_putc(' ');
    }
    putint(y_mac[n]);
  }
  uart_puts("\nfir_queue: a queue of ");
  uart_putdec(slots);
  uart_puts(", ");
  uart_putdec(bursts);
  uart_puts(" bursts; a sample: ");
  uart_putdec(t_mac / FIR_SAMPLES);
  uart_puts(" clocks on the MAC");
  uart_puts("\nfir_queue: overflow on purpose, the flag and the kept results: ");
  uart_puts(bad_ovf == 0 ? "ok" : "FAIL");
  uart_puts("\nfir_queue: ");
  uart_putdec(FIR_SAMPLES);
  uart_puts(" samples, every one as the CPU's: ");
  uart_puts(bad == 0 && bad_ovf == 0 ? "pass" : "FAIL");
  uart_puts("\nfir_queue: done\n");
  for (;;) {
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
