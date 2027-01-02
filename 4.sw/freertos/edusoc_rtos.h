// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// FreeRTOS on eduSOC: what each program needs before vTaskStartScheduler(),
// and a measure of the interrupts' stack.
//
// The interrupts' stack is main's, at the top of DMEM (link.lds:
// __freertos_irq_stack_top): main runs only until the scheduler starts.
// rtos_start() fills the free DMEM below main's frame with a pattern;
// irq_stack_used() finds the deepest word no longer the pattern: how far
// main, then the interrupts, went.
//==========================================================================

#ifndef EDUSOC_RTOS_H
#define EDUSOC_RTOS_H

#include "edusoc.h"

#define IRQ_STACK_FILL 0xEEEEEEEEu

extern uint32_t _bss_end[], _stack_top[];
extern char     STACK_SIZE[];  // link.lds: its value is the address

// every trap to the kernel's handler (portASM.S). Vectors off: the
// handler's address is 256-byte aligned, its low bits 0
static inline void rtos_start(void) {
  extern void freertos_risc_v_trap_handler(void);
  uint32_t   *p = _bss_end;
  uintptr_t   sp;  // an address, not a pointer: it is in no C object
  __asm__ volatile("mv %0, sp" : "=r"(sp));
  while ((uintptr_t)p < sp - 64) {  // 16 words below main's frame
    *p++ = IRQ_STACK_FILL;
  }
  __asm__ volatile("csrw mtvec, %0" : : "r"(freertos_risc_v_trap_handler));
}

// the words of the interrupts' (and main's) stack ever used
static inline uint32_t irq_stack_used(void) {
  uint32_t *p = _bss_end;
  while (*p == IRQ_STACK_FILL) {
    p++;
  }
  // by address: _stack_top and p are in different C objects; both are word
  // aligned, so the / 4 is exact
  return (uint32_t)(((uintptr_t)_stack_top - (uintptr_t)p) / 4);
}

// the words link.lds keeps for that stack at the least (STACK_SIZE)
static inline uint32_t irq_stack_words(void) {
  return (uint32_t)STACK_SIZE / 4;
}

#endif  // EDUSOC_RTOS_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
