// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// WS2812 RGB LEDs (csr.ws2812, ws2812.sv): one colour a write; the first
// write goes to the first LED of the chain. A pause after the last colour
// latches them all (the hardware makes it).
//==========================================================================

#ifndef WS2812_H
#define WS2812_H

#include "edusoc.h"

// the next LED's colour
static inline void ws2812_put(uint8_t r, uint8_t g, uint8_t b) {
  while (CSR(csr.ws2812.status) & CSR__WS2812__STATUS__FULL_bm) {
  }
  CSR(csr.ws2812.rgb) = ((uint32_t)r << 16) | ((uint32_t)g << 8) | b;
}

// wait until the colours are out and latched
static inline void ws2812_wait(void) {
  while (CSR(csr.ws2812.status) & CSR__WS2812__STATUS__BUSY_bm) {
  }
}

#endif  // WS2812_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
