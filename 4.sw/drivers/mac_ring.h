// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//==========================================================================
// Lab 22, step 6: the MAC array with X as a ring (mac6_soc); only the
// step 6 bitstream has it. Step 3's driver (mac.h) and two registers more.
//
// The ring is the first 2^log2 bytes of X. A push writes one sample at
// the ring's head, moves the head on, and runs the layer on the newest
// chunks x N samples, oldest first: a sliding window, one sample a push.
// The layer's first weight meets the oldest sample. So for an FIR filter,
// y[n] = sum c[k] x[n - k], the taps go into W backwards.
//==========================================================================

#ifndef MAC_RING_H
#define MAC_RING_H

#include "../../1.labs/22.soundmind/LAB_6---MacRing/1.gowin/src/generated/mac6_csr.h"
#include "mac.h"

#define MAC6_CSR(member) \
  (*(volatile uint32_t *)(uintptr_t)(MAC_PAGE + offsetof(mac6_csr_t, member)))

// a layer's registers, without the start: a push starts it
static inline void mac_ring_layer(const mac_layer_t *l) {
  MAC_CSR(w_base) = l->w_base;
  MAC_CSR(shape)  = l->shape;
  MAC_CSR(x_io)   = l->x_io;
  MAC_CSR(post)   = l->post;
  MAC_CSR(lo)     = (uint32_t)l->lo;
  MAC_CSR(hi)     = (uint32_t)l->hi;
}

// X's first 2^log2 bytes as the ring, from its byte 0 on; 0: no ring
static inline void mac_ring(uint32_t log2) {
  MAC6_CSR(ring) = log2;
  MAC_CSR(ctrl)  = MAC_CSR__CTRL__CLEAR_bm;  // the head to byte 0
}

// a sample in, and the layer runs; mac_out() waits for its outputs
static inline void mac_push(int8_t sample) {
  MAC6_CSR(push) = (uint8_t)sample;
}

#endif  // MAC_RING_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
