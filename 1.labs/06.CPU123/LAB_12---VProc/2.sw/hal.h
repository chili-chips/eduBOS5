// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// CPU123 lab 12: the HAL, the one place that knows how a register is
// reached. The driver (ffb.c) and the program (main.c) only call
// reg_wr() and reg_rd().
//
//   on a CPU (eduBOS5, the lab CPU):  a load or a store, through a pointer
//   with VPROC (this lab's bench):    a VProc bus cycle in the simulation;
//                                     the C runs on the PC
//
// One driver, two places to run it: write it once, test it before the
// CPU is there, then run it on the CPU unchanged.

#ifndef HAL_H
#define HAL_H

#include <stdint.h>

#ifdef VPROC

#include "VUser.h"

static inline void reg_wr(uint32_t addr, uint32_t data) {
  VWrite(addr, data, 0, 0);  // node 0
}

static inline uint32_t reg_rd(uint32_t addr) {
  unsigned data;
  VRead(addr, &data, 0, 0);
  return data;
}

#else

static inline void reg_wr(uint32_t addr, uint32_t data) {
  *(volatile uint32_t *)addr = data;
}

static inline uint32_t reg_rd(uint32_t addr) {
  return *(volatile uint32_t *)addr;
}

#endif

#endif
