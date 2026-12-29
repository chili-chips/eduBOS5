// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The MAC array of lab 22, step 3 (mac_soc), on the lab's own bus page,
// 0x6000_0000; only that lab's bitstream has it.
//
// It runs a dense layer: for each output (a row), the int8 weights times
// the int8 inputs, added up in int32, then (sum x mul + bias) >> shift,
// rounded, clamped. N lanes take N weights a clock: a chunk.
//
// Its memories, written once by load functions:
//   W  the weights, rows of chunks; a row padded with zeros to N
//   P  each output's bias and mul
//   X  the inputs, int8; a layer can write its outputs here (to_x)
//   R  the outputs, int32
// While a layer runs, the bus waits on every access but a register read:
// mac_dense() returns at once, and the first mac_out() waits for the end.
//==========================================================================

#ifndef MAC_H
#define MAC_H

#include "../../1.labs/22.soundmind/LAB_3---MacArray/1.gowin/src/generated/mac_csr.h"
#include "edusoc.h"

#define MAC_PAGE 0x60000000u

// the page's map, from mac.rdl: mac_page_t
#define MAC_AT(member) (MAC_PAGE + offsetof(mac_page_t, member))
#define MAC_W_BYTES    sizeof(((mac_page_t *)0)->w_mem)
#define MAC_X_BYTES    sizeof(((mac_page_t *)0)->x_mem)
#define MAC_CSR(member) \
  (*(volatile uint32_t *)(uintptr_t)(MAC_AT(csr) + offsetof(mac_csr_t, member)))
#define MAC_W  ((volatile uint32_t *)(uintptr_t)MAC_AT(w_mem))
#define MAC_P  ((volatile uint32_t *)(uintptr_t)MAC_AT(p_mem))
#define MAC_X  ((volatile uint32_t *)(uintptr_t)MAC_AT(x_mem))
#define MAC_XB ((volatile int8_t *)(uintptr_t)MAC_AT(x_mem))
#define MAC_R  ((volatile int32_t *)(uintptr_t)MAC_AT(r_mem))

// a layer, as its registers: worked out once, written for each run
typedef struct {
  uint32_t w_base, shape, x_io, post;
  int32_t  lo, hi;
} mac_layer_t;

static uint32_t mac_log2n;  // the lanes, log2: from the hardware

// the lanes; X to zeros, as it starts unknown
static inline uint32_t mac_init(void) {
  mac_log2n = (MAC_CSR(status) & MAC_CSR__STATUS__LANES_LOG2_bm) >> MAC_CSR__STATUS__LANES_LOG2_bp;
  for (uint32_t i = 0; i < MAC_X_BYTES / 4u; i++) {
    MAC_X[i] = 0;
  }
  return 1u << mac_log2n;
}

// chunks of N for cols inputs, rounded up
static inline uint32_t mac_chunks(uint32_t cols) {
  return (cols + (1u << mac_log2n) - 1u) >> mac_log2n;
}

// one row of weights into W at a chunk, zeros after cols; the next chunk
static inline uint32_t mac_load_row(uint32_t chunk, const int8_t *w, uint32_t cols) {
  uint32_t bytes = mac_chunks(cols) << mac_log2n;
  uint32_t word  = (chunk << mac_log2n) / 4u;
  for (uint32_t i = 0; i < bytes; i += 4u) {
    uint32_t v = 0;
    for (uint32_t b = 0; b < 4u; b++) {
      v |= (i + b < cols ? (uint32_t)(uint8_t)w[i + b] : 0u) << (8u * b);
    }
    MAC_W[word++] = v;
  }
  return chunk + mac_chunks(cols);
}

// output entry e's bias and mul; P keeps mul's low 16 bits, int16
static inline void mac_load_post(uint32_t e, int32_t bias, int32_t mul) {
  MAC_P[2u * e]      = (uint32_t)bias;
  MAC_P[2u * e + 1u] = (uint32_t)mul;
}

// a layer: rows outputs from cols inputs at byte x_in of X (a multiple of
// N); into R, or as int8 into X at x_out (to_x); P from entry p_base
static inline mac_layer_t mac_layer(uint32_t w_base, uint32_t rows, uint32_t cols, uint32_t x_in,
                                    uint32_t to_x, uint32_t x_out, uint32_t p_base, uint32_t shift,
                                    int32_t lo, int32_t hi) {
  mac_layer_t l;
  l.w_base = w_base;
  l.shape  = rows | (mac_chunks(cols) << MAC_CSR__SHAPE__CHUNKS_bp);
  l.x_io   = x_in | (x_out << MAC_CSR__X_IO__X_OUT_bp) | (to_x << MAC_CSR__X_IO__TO_X_bp);
  l.post   = p_base | (shift << MAC_CSR__POST__SHIFT_bp);
  l.lo     = lo;
  l.hi     = hi;
  return l;
}

// run it; returns at once
static inline void mac_dense(const mac_layer_t *l) {
  MAC_CSR(w_base) = l->w_base;
  MAC_CSR(shape)  = l->shape;
  MAC_CSR(x_io)   = l->x_io;
  MAC_CSR(post)   = l->post;
  MAC_CSR(lo)     = (uint32_t)l->lo;
  MAC_CSR(hi)     = (uint32_t)l->hi;
  MAC_CSR(ctrl)   = MAC_CSR__CTRL__START_bm;
}

// an input byte
static inline void mac_x(uint32_t i, int8_t v) {
  MAC_XB[i] = v;
}

// output k of the last layer into R: waits for it
static inline int32_t mac_out(uint32_t k) {
  return MAC_R[k];
}

// the MAC's busy clocks to 0
static inline void mac_clear(void) {
  MAC_CSR(ctrl) = MAC_CSR__CTRL__CLEAR_bm;
}

// the clocks the MAC was busy since mac_clear(): rows x chunks + 9 a layer
static inline uint32_t mac_clocks(void) {
  return MAC_CSR(clocks);
}

#endif  // MAC_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
