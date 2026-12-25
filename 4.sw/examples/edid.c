// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example: read the EDID of the monitor on the HDMI port over I2C (the DDC
// lines) and print its name and the video modes it lists.
//
// EDID (VESA E-EDID 1.3/1.4), the 128-byte base block at I2C address 0x50:
//    0- 7  header 00 ff ff ff ff ff ff 00
//    8- 9  maker: three letters, 5 bits each ('A' = 1)
//   10-11  product code
//   35-37  established timings (one bit a mode)
//   38-53  standard timings: 8 x 2 bytes
//   54-125 4 descriptors of 18 bytes: the first is the preferred mode
//          (a detailed timing), others may hold the name (tag 0xfc)
//
// make load APP=edid (in 6.build), with a monitor on the HDMI port.
//==========================================================================

#include "edusoc.h"
#include "i2c.h"

#define EDID_ADDR 0x50

static uint8_t edid[128];

// a standard timing (2 bytes) as width x height @ refresh
static void print_std(const uint8_t *s) {
  if (s[0] == 0x01 && s[1] == 0x01) {
    return;  // unused
  }
  uint32_t w = (s[0] + 31u) * 8u;
  uint32_t h;
  switch (s[1] >> 6) {  // the aspect ratio
    case 0:  h = w * 10 / 16; break;
    case 1:  h = w * 3 / 4; break;
    case 2:  h = w * 4 / 5; break;
    default: h = w * 9 / 16; break;
  }
  uart_putc(' ');
  uart_putdec(w);
  uart_putc('x');
  uart_putdec(h);
  uart_putc('@');
  uart_putdec((s[1] & 0x3fu) + 60u);
}

int main(void) {
  uart_puts("\nedid: reading the monitor's EDID (I2C ");
  uart_putdec(CSR(csr.i2c.info));
  uart_puts(" kHz)\n");

  // offset 0, then read 128 bytes (a repeated start in between)
  uint8_t offset = 0;
  if (i2c_write(EDID_ADDR, &offset, 1, 0) || i2c_read(EDID_ADDR, edid, 128)) {
    uart_puts("edid: no monitor (no ACK at 0x50)\n");
    idle_forever();
  }

  static const uint8_t header[8] = {0x00, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x00};
  uint8_t              sum       = 0;
  int                  hdr_ok    = 1;
  for (int i = 0; i < 128; i++) {
    sum += edid[i];
    if (i < 8 && edid[i] != header[i]) {
      hdr_ok = 0;
    }
  }
  uart_puts(hdr_ok && sum == 0 ? "edid: header and checksum ok\n"
                               : "edid: BAD header or checksum\n");

  // the maker's three letters and the product code
  uint32_t m = ((uint32_t)edid[8] << 8) | edid[9];
  uart_puts("maker: ");
  uart_putc((char)('A' - 1 + ((m >> 10) & 0x1f)));
  uart_putc((char)('A' - 1 + ((m >> 5) & 0x1f)));
  uart_putc((char)('A' - 1 + (m & 0x1f)));
  uart_puts(", product ");
  uart_puthex8(edid[11]);
  uart_puthex8(edid[10]);
  uart_puts("\n");

  // the descriptors: the name, and the preferred mode (the first one)
  for (int d = 54; d < 126; d += 18) {
    const uint8_t *p = &edid[d];
    if (p[0] == 0 && p[1] == 0 && p[3] == 0xfc) {  // the monitor's name
      uart_puts("name: ");
      for (int i = 5; i < 18 && p[i] != 0x0a; i++) {
        uart_putc((char)p[i]);
      }
      uart_puts("\n");
    }
    else if (d == 54 && (p[0] | p[1])) {  // a detailed timing
      uint32_t pclk_10k = ((uint32_t)p[1] << 8) | p[0];
      uint32_t ha = p[2] | ((p[4] & 0xf0u) << 4), hb = p[3] | ((p[4] & 0x0fu) << 8);
      uint32_t va = p[5] | ((p[7] & 0xf0u) << 4), vb = p[6] | ((p[7] & 0x0fu) << 8);
      uint32_t hz = (pclk_10k * 10000u + (ha + hb) * (va + vb) / 2) / ((ha + hb) * (va + vb));
      uart_puts("preferred: ");
      uart_putdec(ha);
      uart_putc('x');
      uart_putdec(va);
      uart_puts(" @ ");
      uart_putdec(hz);
      uart_puts(" Hz, pixel clock ");
      uart_putdec(pclk_10k / 100);
      uart_puts(" MHz\n");
    }
  }

  // the established timings: a few of the common ones
  uart_puts("established:");
  if (edid[35] & 0x20) uart_puts(" 640x480@60");
  if (edid[35] & 0x01) uart_puts(" 800x600@60");
  if (edid[36] & 0x08) uart_puts(" 1024x768@60");
  if (edid[36] & 0x01) uart_puts(" 1280x1024@75");
  uart_puts("\nstandard:");
  for (int i = 38; i < 54; i += 2) {
    print_std(&edid[i]);
  }
  uart_puts("\nedid: done\n");
  idle_forever();
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
