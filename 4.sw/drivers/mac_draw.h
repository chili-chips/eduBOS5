// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//==========================================================================
// Lab 22, step 7: the MAC array with the draw in its output stage
// (mac7_soc); only the step 7 bitstream has it. Step 3's driver (mac.h)
// and the draw.
//
// The draw: each output a layer writes into R gets Gumbel noise, and the
// row of the largest is drawn: a code drawn with odds 2^(logit / 16), for
// logits in 1/16 bits. Its random numbers: xorshift32 from a seed, a step
// an output, as random32() in C.
//==========================================================================

#ifndef MAC_DRAW_H
#define MAC_DRAW_H

#include "../../1.labs/22.soundmind/LAB_7---GumbelDraw/1.gowin/src/generated/mac7_csr.h"
#include "mac.h"

#define MAC7_CSR(member) \
  (*(volatile uint32_t *)(uintptr_t)(MAC_PAGE + offsetof(mac7_csr_t, member)))
#define MAC_PICK (*(volatile uint32_t *)(uintptr_t)(MAC_PAGE + offsetof(mac7_page_t, pick)))

// 1: draw from every layer into R
static inline void mac_draw_on(uint32_t on) {
  MAC7_CSR(draw) = on;
}

// the random numbers from here, as random32() with rnd = seed (never 0)
static inline void mac_seed(uint32_t seed) {
  MAC7_CSR(seed) = seed;
}

// the drawn row of the last layer: waits for it
static inline uint32_t mac_pick(void) {
  return MAC_PICK;
}

#endif  // MAC_DRAW_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
