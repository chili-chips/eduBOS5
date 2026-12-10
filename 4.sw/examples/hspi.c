// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example: the BL616 link. Every byte the BL616 writes comes back to it,
// plus one, on its next read; the console shows each one.
//
// The BL616 side needs its own firmware (6.build/README.md): the stock one
// does not drive the link. make load APP=hspi (in 6.build).
//==========================================================================

#include "edusoc.h"
#include "hspi.h"

int main(void) {
  uart_puts("\nhspi: ready, echoing each byte + 1\n");
  for (;;) {
    int c = hspi_getc();
    if (c >= 0) {
      hspi_putc((uint8_t)(c + 1));
      uart_puts("hspi: got ");
      uart_puthex8((uint32_t)c);
      uart_puts("\n");
    }
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
