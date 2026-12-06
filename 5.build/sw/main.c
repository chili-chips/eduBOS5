// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// eduSOC's first program: hello, a bus and SDRAM check, then LED0 blinks
// twice a second, LED1 shows button S1, a press of S1 or S2 is reported,
// and every byte from the console is echoed back.
//==========================================================================

#include "edusoc.h"

#define BLINK_CYCLES (CSR__SYS__CLK_MHZ__MHZ_reset * 250000u)  // 250 ms

// the SDRAM: a pattern into words spread over every bank and many rows,
// then byte writes into one word; 1 when all reads back
static int sdram_check(void) {
  const uint32_t n = 64, step = 32749;  // a prime number of words apart
  int            ok = 1;

  for (uint32_t i = 0; i < n; i++) {
    SDRAM[(i * step) & 0x1fffff] = 0xa5a5a5a5u ^ (i * 0x01010101u);
  }
  for (uint32_t i = 0; i < n; i++) {
    if (SDRAM[(i * step) & 0x1fffff] != (0xa5a5a5a5u ^ (i * 0x01010101u))) {
      ok = 0;
    }
  }
  volatile uint8_t *b = (volatile uint8_t *)&SDRAM[7];
  SDRAM[7] = 0;
  b[1] = 0x5a;
  b[3] = 0xc3;
  if (SDRAM[7] != 0xc3005a00u) {
    ok = 0;
  }
  return ok;
}

int main(void) {
  uint32_t v = CSR(csr.sys.version);

  uart_puts("\neduSOC: hello from eduBOS5\n");
  uart_puts("id ");
  uart_puthex(CSR(csr.sys.id));
  uart_puts(", version ");
  uart_putdec((v & CSR__SYS__VERSION__MAJOR_bm) >> CSR__SYS__VERSION__MAJOR_bp);
  uart_putc('.');
  uart_putdec((v & CSR__SYS__VERSION__MINOR_bm) >> CSR__SYS__VERSION__MINOR_bp);
  uart_putc('.');
  uart_putdec(v & CSR__SYS__VERSION__PATCH_bm);
  uart_puts(", ");
  uart_putdec(CSR(csr.sys.clk_mhz));
  uart_puts(" MHz\n");

  CSR(csr.sys.scratch) = 0x600dcafeu;
  uart_puts(CSR(csr.sys.scratch) == 0x600dcafeu ? "CSR: pass\n" : "CSR: FAIL\n");
  uart_puts(sdram_check() ? "SDRAM: pass\n" : "SDRAM: FAIL\n");
  uart_puts("Type: the console echoes.\n");

  uint32_t t0 = cycles(), led0 = 0, btn_last = 0;

  for (;;) {
    int c = uart_getc();
    if (c >= 0) {
      uart_putc((char)c);
    }

    if (cycles() - t0 >= BLINK_CYCLES) {
      t0 += BLINK_CYCLES;
      led0 ^= 1;
    }

    uint32_t btn = CSR(csr.gpio.btn);
    if ((btn & ~btn_last) & CSR__GPIO__BTN__S1_bm) {
      uart_puts("[S1]");
    }
    if ((btn & ~btn_last) & CSR__GPIO__BTN__S2_bm) {
      uart_puts("[S2]");
    }
    btn_last = btn;

    CSR(csr.gpio.led) = (led0 ? CSR__GPIO__LED__LED0_bm : 0) |
                        ((btn & CSR__GPIO__BTN__S1_bm) ? CSR__GPIO__LED__LED1_bm : 0);
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
