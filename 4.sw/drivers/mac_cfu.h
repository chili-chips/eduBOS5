// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The MAC as an instruction: lab 22, step 4 (mac_cfu, eduBOS5's PLUS_CFU);
// only that lab's bitstream has it. Elsewhere custom-0 halts the CPU.
//
// Two R-type instructions on the custom-0 opcode:
//   mac4   rd, rs1, rs2   funct3 0: acc = acc + rs1 . rs2; rd = acc
//   mac4z  rd, rs1, rs2   funct3 1: acc = rs1 . rs2;       rd = acc
// rs1 . rs2: 4 int8 weights times 4 int8 inputs, a word each, byte 0
// first, added up. The accumulator is in the unit; every instruction
// also gives it back in rd. GCC's .insn writes them with no new assembler.
//
// The rows and the inputs are int8 arrays, read a word at a time: they
// must be word-aligned, and a row a multiple of 4 bytes.
//==========================================================================

#ifndef MAC_CFU_H
#define MAC_CFU_H

#include <stdint.h>  // only the types: step 5's C++ kernel includes it too

// a row's first word: acc = w . x
static inline int32_t mac4z(uint32_t w, uint32_t x) {
  int32_t acc;
  __asm__ volatile(".insn r CUSTOM_0, 1, 0, %0, %1, %2" : "=r"(acc) : "r"(w), "r"(x));
  return acc;
}

// the next word: acc = acc + w . x
static inline int32_t mac4(uint32_t w, uint32_t x) {
  int32_t acc;
  __asm__ volatile(".insn r CUSTOM_0, 0, 0, %0, %1, %2" : "=r"(acc) : "r"(w), "r"(x));
  return acc;
}

// a dense row: words of 4 weights times words of 4 inputs, added up
static inline int32_t mac_row(const int8_t *w, const int8_t *x, uint32_t words) {
  const uint32_t *wv  = (const uint32_t *)(const void *)w;
  const uint32_t *xv  = (const uint32_t *)(const void *)x;
  int32_t         acc = mac4z(wv[0], xv[0]);
  for (uint32_t i = 1; i < words; i++) {
    acc = mac4(wv[i], xv[i]);
  }
  return acc;
}

#endif  // MAC_CFU_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
