// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example: interrupts (eduSOC's PLUS_RTOS), what an RTOS's tick and a
// driver need. The machine timer (csr.mtimer) interrupts every 100 us, and
// the handler sets the next one, as FreeRTOS does for its tick. A byte from
// the UART interrupts too, and the handler takes it. main only waits and
// prints: all the work is in the handler.
//
// make load APP=irq (in 6.build).
//==========================================================================

#include "edusoc.h"

#define TICK_US 100u  // the timer interrupt's period
#define N_TICKS 20u   // main waits for this many

// mcause: bit 31 for an interrupt, and its number
#define MCAUSE_TIMER (0x80000000u | 7u)
#define MCAUSE_EXT   (0x80000000u | 11u)

#define MIE_MTIE    (1u << 7)   // mie: the timer interrupt on
#define MIE_MEIE    (1u << 11)  // mie: the external interrupt on
#define MSTATUS_MIE (1u << 3)   // mstatus: interrupts on

static volatile uint32_t ticks;      // timer interrupts taken
static volatile uint32_t rx_irqs;    // UART interrupts taken
static volatile uint32_t rx_byte;    // the last byte the handler took
static volatile uint32_t unknown;    // traps of any other cause
static uint64_t          next_tick;  // when the next tick is due, in us

// mtime: hi, lo, then hi again: lo ran over into hi if the two differ
static uint64_t mtime(void) {
  uint32_t hi, lo;
  do {
    hi = CSR(csr.mtimer.mtime_hi);
    lo = CSR(csr.mtimer.mtime_lo);
  } while (hi != CSR(csr.mtimer.mtime_hi));
  return ((uint64_t)hi << 32) | lo;
}

// mtimecmp: hi all ones first, so that between the writes it is never below
// the old value (no early interrupt), then lo, then hi
static void set_mtimecmp(uint64_t t) {
  CSR(csr.mtimer.mtimecmp_hi) = 0xFFFFFFFFu;
  CSR(csr.mtimer.mtimecmp_lo) = (uint32_t)t;
  CSR(csr.mtimer.mtimecmp_hi) = (uint32_t)(t >> 32);
}

// The trap handler, at mtvec. GCC saves the registers it uses and returns
// with mret, to the instruction the interrupt came before
// aligned(4): mtvec takes a word address; with C a function may start at 2 mod 4
__attribute__((interrupt("machine"), aligned(4))) static void trap_handler(void) {
  uint32_t cause, rx;
  __asm__ volatile("csrr %0, mcause" : "=r"(cause));

  if (cause == MCAUSE_TIMER) {
    // the next tick: mtimecmp moves on, which clears the request
    ticks++;
    next_tick += TICK_US;
    set_mtimecmp(next_tick);
  }
  else if (cause == MCAUSE_EXT) {
    // the UART: take every byte, which clears the request
    while ((rx = CSR(csr.uart.rx)) & CSR__UART__RX__VALID_bm) {
      rx_byte = rx & 0xFFu;
    }
    rx_irqs++;
  }
  else {
    unknown++;
  }
}

int main(void) {
  int ok = 1;

  uart_puts("\nirq: timer and UART interrupts\n");

  // the handler, the first tick, then the interrupts on
  __asm__ volatile("csrw mtvec, %0" : : "r"(trap_handler));
  uint64_t t0 = mtime();
  uint32_t c0 = cycles();
  next_tick   = t0 + TICK_US;
  set_mtimecmp(next_tick);
  __asm__ volatile("csrs mie, %0" : : "r"(MIE_MTIE | MIE_MEIE));
  __asm__ volatile("csrs mstatus, %0" : : "r"(MSTATUS_MIE));

  // the ticks come while main waits
  while (ticks < N_TICKS) {
  }
  uint32_t us  = (uint32_t)(mtime() - t0);
  uint32_t clk = cycles() - c0;

  uart_puts("irq: ");
  uart_putdec(N_TICKS);
  uart_puts(" ticks in ");
  uart_putdec(us);
  uart_puts(" us, ");
  uart_putdec(clk / CLK_MHZ);
  uart_puts(" us of cycles\n");
  // the 20th tick at 20 x 100 us; mtime is the cycle counter / CLK_MHZ
  ok &= (us >= N_TICKS * TICK_US) && (us < (N_TICKS + 1) * TICK_US);
  ok &= (clk / CLK_MHZ >= us - 2) && (clk / CLK_MHZ <= us + 2);

  // a byte from the PC: the UART's interrupt
  uart_puts("irq: send a byte\n");
  while (rx_irqs == 0) {
  }
  uart_puts("irq: got ");
  uart_puthex8(rx_byte);
  uart_putc('\n');
  ok &= (rx_irqs == 1) && (unknown == 0);

  uart_puts(ok ? "irq: pass\n" : "irq: FAIL\n");
  uart_puts("irq: done\n");
  idle_forever();
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
