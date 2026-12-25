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
//
// The memories outside the CPU: SDRAM[i] (words), SDRAM8[i] (bytes),
// VCELL[i], VGLYPH[i]. Use them by index, not through a pointer of your
// own: the co-simulation (VPROC, below) sees only these. End a program with
// idle_forever(), not an empty loop: on the PC, the simulation's time moves
// only with these calls.
//
// VPROC: the co-simulation (5.sim/4.soc-vproc), this firmware compiled for
// the PC as C++ and run by VProc in place of eduBOS5. The same names, each
// access one bus cycle with the same address and byte enables as on
// eduBOS5 (5.sim/4.soc-vproc/native/cosim_hal.cpp).
//==========================================================================

#ifndef EDUSOC_H
#define EDUSOC_H

#include <stddef.h>
#include <stdint.h>
#include "csr.h"

#ifndef VPROC

#define CSR(member) (*(volatile uint32_t *)(uintptr_t)offsetof(eduSOC_t, member))

// the SDRAM, as words and as bytes
#define SDRAM  ((volatile uint32_t *)(uintptr_t)offsetof(eduSOC_t, sdram))
#define SDRAM8 ((volatile uint8_t *)(uintptr_t)offsetof(eduSOC_t, sdram))

// the video frame buffer: cells and glyphs, a word each (video.h)
#define VCELL  ((volatile uint32_t *)(uintptr_t)offsetof(eduSOC_t, vcell))
#define VGLYPH ((volatile uint32_t *)(uintptr_t)offsetof(eduSOC_t, vglyph))

// the cycle counter (Zicntr), low word: wraps every 2**32 clocks
static inline uint32_t cycles(void) {
  uint32_t c;
  __asm__ volatile("rdcycle %0" : "=r"(c));
  return c;
}

// the program's end: nothing more to do, for ever
static inline void idle_forever(void) {
  for (;;) {
  }
}

#else  // VPROC

#ifndef __cplusplus
#error "the co-simulation compiles the firmware as C++"
#endif

// one bus read or write of 1, 2 or 4 bytes; the cycle counter
extern "C" uint32_t edusoc_vp_read(uint32_t addr, uint32_t bytes);
extern "C" void     edusoc_vp_write(uint32_t addr, uint32_t data, uint32_t bytes);
extern "C" uint32_t edusoc_vp_cycles(void);

// a register or a memory location of type T: read where its value is used,
// written where one is assigned
template <typename T>
class edusoc_ref {
 public:
  explicit edusoc_ref(uint32_t a) : a_(a) {}
              operator T() const { return (T)edusoc_vp_read(a_, sizeof(T)); }
  edusoc_ref &operator=(T v) {
    edusoc_vp_write(a_, v, sizeof(T));
    return *this;
  }
  edusoc_ref &operator=(const edusoc_ref &r) { return *this = (T)r; }
  edusoc_ref &operator|=(T v) { return *this = (T)(*this | v); }
  edusoc_ref &operator&=(T v) { return *this = (T)(*this & v); }
  edusoc_ref &operator^=(T v) { return *this = (T)(*this ^ v); }

 private:
  uint32_t a_;
};

// an array of them, from a base address
template <typename T>
class edusoc_array {
 public:
  explicit edusoc_array(uint32_t a) : a_(a) {}
  edusoc_ref<T> operator[](uint32_t i) const { return edusoc_ref<T>(a_ + i * (uint32_t)sizeof(T)); }

 private:
  uint32_t a_;
};

#define CSR(member) edusoc_ref<uint32_t>((uint32_t)offsetof(eduSOC_t, member))
#define SDRAM       edusoc_array<uint32_t>((uint32_t)offsetof(eduSOC_t, sdram))
#define SDRAM8      edusoc_array<uint8_t>((uint32_t)offsetof(eduSOC_t, sdram))
#define VCELL       edusoc_array<uint32_t>((uint32_t)offsetof(eduSOC_t, vcell))
#define VGLYPH      edusoc_array<uint32_t>((uint32_t)offsetof(eduSOC_t, vglyph))

static inline uint32_t cycles(void) {
  return edusoc_vp_cycles();
}

// an empty loop on the PC would stop the simulation's time: this one lets
// it run (and the CPU reset restart the program)
extern "C" void edusoc_vp_idle(void);

static inline void idle_forever(void) {
  edusoc_vp_idle();
}

#endif  // VPROC

// the system clock in MHz
#define CLK_MHZ CSR__SYS__CLK_MHZ__MHZ_reset

// wait us microseconds (up to about 39 s)
static inline void delay_us(uint32_t us) {
  uint32_t t0 = cycles();
  while (cycles() - t0 < us * CLK_MHZ) {
  }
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

// a byte as two hex digits
static inline void uart_puthex8(uint32_t v) {
  uart_putc("0123456789abcdef"[(v >> 4) & 0xf]);
  uart_putc("0123456789abcdef"[v & 0xf]);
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
