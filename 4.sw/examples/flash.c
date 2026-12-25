// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example: the SPI flash. Read its JEDEC ID and the first bytes (the start
// of the bitstream), show that the driver refuses to erase the bitstream,
// then erase, program and read back a sector of the user area.
//
// make load APP=flash (in 6.build). It changes one 4 KB sector at
// FLASH_USER_START, never the bitstream.
//==========================================================================

#include "edusoc.h"
#include "flash.h"

static void print_bytes(const uint8_t *b, int n) {
  for (int i = 0; i < n; i++) {
    uart_putc(' ');
    uart_puthex8(b[i]);
  }
  uart_puts("\n");
}

int main(void) {
  uint8_t           id[3], buf[16];
  static const char msg[] = "eduSOC flash ok!";  // 16 characters

  uart_puts("\nflash: SPI flash, SCK ");
  uart_putdec(CLK_MHZ * 1000u / (2u * ((CSR(csr.spi.ctrl) & CSR__SPI__CTRL__DIV_bm) + 1u)));
  uart_puts(" kHz\n");

  flash_id(id);
  uart_puts("flash ID:");
  print_bytes(id, 3);

  flash_read(0, buf, 16);
  uart_puts("bytes at 0x000000:");
  print_bytes(buf, 16);

  uart_puts(flash_erase_sector(0) ? "erase at 0x000000: refused, the bitstream is there\n"
                                  : "erase at 0x000000: DONE (it should not be)\n");

  // the user area: erase a sector, program 16 bytes, read them back
  flash_erase_sector(FLASH_USER_START);
  flash_program(FLASH_USER_START, (const uint8_t *)msg, 16);
  flash_read(FLASH_USER_START, buf, 16);
  int ok = 1;
  for (int i = 0; i < 16; i++) {
    ok &= (buf[i] == (uint8_t)msg[i]);
  }
  uart_puts("at ");
  uart_puthex(FLASH_USER_START);
  uart_puts(ok ? ": erase, program, read back: pass\n" : ": erase, program, read back: FAIL\n");
  uart_puts("flash: done\n");
  idle_forever();
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
