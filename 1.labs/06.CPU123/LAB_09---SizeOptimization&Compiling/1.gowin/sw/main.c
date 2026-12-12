// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// CPU123 lab 9: C on our own CPU. It finds the prime numbers below 64
// (the sieve of Eratosthenes), then shows them on the six LEDs, in binary,
// half a second each; then a light runs left and right; then again.
// RV32I has no multiply and no divide: the sieve needs only adds.

#include <stdint.h>

// the I/O registers (cpu123_lab9.sv): volatile, so the compiler reads and
// writes them every time the code says so
#define LEDS  (*(volatile uint32_t *)0x80000000u)  // bits 5..0: LED5..LED0, 1 lit
#define TICKS (*(volatile uint32_t *)0x80000004u)  // +1 every millisecond

static uint8_t composite[64];  // 1: not a prime. In .bss: 0 at the start

static void wait_ms(uint32_t ms) {
  uint32_t t0 = TICKS;
  while (TICKS - t0 < ms) {  // right even when TICKS wraps to 0
  }
}

int main(void) {
  // the sieve: cross out every multiple of each prime
  for (uint32_t p = 2; p < 64; p++) {
    if (!composite[p]) {
      for (uint32_t m = p + p; m < 64; m += p) {
        composite[m] = 1;
      }
    }
  }

  for (;;) {
    for (uint32_t n = 2; n < 64; n++) {  // 2, 3, 5, 7, 11, ... 61
      if (!composite[n]) {
        LEDS = n;
        wait_ms(500);
      }
    }
    for (uint32_t i = 0; i < 5; i++) {  // LED0 to LED4
      LEDS = 1u << i;
      wait_ms(100);
    }
    for (uint32_t i = 5; i > 0; i--) {  // LED5 back to LED1
      LEDS = 1u << i;
      wait_ms(100);
    }
  }
}
