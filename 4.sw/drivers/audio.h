// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// I2S audio (csr.i2s, i2s_audio.sv) to the MAX98357A amplifier: 16-bit
// signed samples, left and right, into a 256-sample FIFO; the amplifier
// plays the left one. csr.i2s.rate is the sample rate (24107 Hz).
//==========================================================================

#ifndef AUDIO_H
#define AUDIO_H

#include "edusoc.h"

static inline uint32_t audio_rate(void) {
  return CSR(csr.i2s.rate);
}

// 1: the amplifier on, the samples play; 0: silence
static inline void audio_enable(int on) {
  CSR(csr.i2s.ctrl) = on ? CSR__I2S__CTRL__ENABLE_bm : 0;
}

// one sample, as soon as the FIFO has room
static inline void audio_put(int16_t left, int16_t right) {
  while (CSR(csr.i2s.status) & CSR__I2S__STATUS__FULL_bm) {
  }
  CSR(csr.i2s.data) = ((uint32_t)(uint16_t)left << 16) | (uint16_t)right;
}

// 1: the FIFO is full, no room for a sample
static inline int i2s_full(void) {
  return (CSR(csr.i2s.status) & CSR__I2S__STATUS__FULL_bm) != 0;
}

// a mono sample (both channels) into the FIFO, which has room (i2s_full()
// is 0): the synth's last block (synth.h)
static inline void i2s_out(int16_t s) {
  CSR(csr.i2s.data) = ((uint32_t)(uint16_t)s << 16) | (uint16_t)s;
}

#endif  // AUDIO_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
