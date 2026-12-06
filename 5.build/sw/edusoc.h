// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// eduSOC for the firmware: register access, the console, the cycle counter.
//
// The register layout comes from csr_build/generated-files/csr.h (PeakRDL,
// from csr.rdl): eduSOC_t is the whole address map, so the address of a
// register is its offset in it, and a field's mask is CSR__<REG>__<FIELD>_bm.
//
//   CSR(csr.uart.tx) = 'A';                 one 32-bit store
//   if (CSR(csr.gpio.btn) & CSR__GPIO__BTN__S1_bm) ...   one 32-bit load
//
// Always access a register through CSR(): one load or store of the whole
// word. The generated structs are packed, so a dereference through them
// becomes byte accesses on rv32im, and a register whose access has an effect
// (uart.rx pops a byte) would see four.
//==========================================================================

#ifndef EDUSOC_H
#define EDUSOC_H

#include <stddef.h>
#include <stdint.h>
#include "csr.h"

#define CSR(member) (*(volatile uint32_t *)(uintptr_t)offsetof(eduSOC_t, member))

// the SDRAM, as words
#define SDRAM ((volatile uint32_t *)(uintptr_t)offsetof(eduSOC_t, sdram))

// the cycle counter (Zicntr), low word: wraps every 2**32 clocks
static inline uint32_t cycles(void) {
  uint32_t c;
  __asm__ volatile("rdcycle %0" : "=r"(c));
  return c;
}

// the console
static inline void uart_putc(char c) {
  while (CSR(csr.uart.tx) & CSR__UART__TX__BUSY_bm) {
  }
  CSR(csr.uart.tx) = (uint8_t)c;
}

static inline void uart_puts(const char *s) {
  while (*s) {
    if (*s == '\n') {
      uart_putc('\r');
    }
    uart_putc(*s++);
  }
}

static inline void uart_puthex(uint32_t v) {
  for (int i = 28; i >= 0; i -= 4) {
    uart_putc("0123456789abcdef"[(v >> i) & 0xf]);
  }
}

static inline void uart_putdec(uint32_t v) {
  char b[11];
  int  n = 0;
  do {
    b[n++] = (char)('0' + v % 10);
    v /= 10;
  } while (v);
  while (n) {
    uart_putc(b[--n]);
  }
}

// a received byte, or -1 when there is none
static inline int uart_getc(void) {
  uint32_t r = CSR(csr.uart.rx);
  return (r & CSR__UART__RX__VALID_bm) ? (int)(r & CSR__UART__RX__DATA_bm) : -1;
}

#endif  // EDUSOC_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
