// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The link to the BL616 (csr.hspi, hspi.sv). The BL616 is the master: it
// writes bytes (they wait in the rx FIFO) and reads bytes (from the tx
// FIFO). The BL616 needs its own firmware for this (6.build/README.md).
//==========================================================================

#ifndef HSPI_H
#define HSPI_H

#include "edusoc.h"

// a byte from the BL616, or -1 when there is none
static inline int hspi_getc(void) {
  uint32_t r = CSR(csr.hspi.rx);
  return (r & CSR__HSPI__RX__VALID_bm) ? (int)(r & CSR__HSPI__RX__DATA_bm) : -1;
}

// a byte for the BL616's next read; waits while the tx FIFO is full
static inline void hspi_putc(uint8_t b) {
  while (CSR(csr.hspi.status) & CSR__HSPI__STATUS__TX_FULL_bm) {
  }
  CSR(csr.hspi.tx) = b;
}

#endif  // HSPI_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
