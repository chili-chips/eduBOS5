// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example: text and coloured tiles on the screen (HDMI or the LCD, as the
// bitstream was built). A title, the 16 colours, the tiles, then a ball
// that bounces along a row, a step a frame (csr.video.frame).
//
// make load APP=video (in 6.build).
//==========================================================================

#include "edusoc.h"
#include "video.h"

// n as decimal digits into s; returns the end
static char *put_dec(char *s, uint32_t n) {
  char b[10];
  int  k = 0;
  do {
    b[k++] = (char)('0' + n % 10);
    n /= 10;
  } while (n);
  while (k) {
    *s++ = b[--k];
  }
  return s;
}

int main(void) {
  uint32_t cols = video_cols(), rows = video_rows();
  int      hdmi = (CSR(csr.video.info) & CSR__VIDEO__INFO__HDMI_bm) != 0;
  char     title[48], *p = title;

  // "eduSOC video: 160x45 cells, HDMI"
  for (const char *t = "eduSOC video: "; *t; t++) {
    *p++ = *t;
  }
  p    = put_dec(p, cols);
  *p++ = 'x';
  p    = put_dec(p, rows);
  for (const char *t = hdmi ? " cells, HDMI" : " cells, LCD"; *t; t++) {
    *p++ = *t;
  }
  *p = 0;

  video_clear(BLUE);
  video_print(0, 0, title, WHITE, BLUE);

  // the 16 colours: two cells each, as backgrounds
  for (uint32_t c = 0; c < 16; c++) {
    video_put(2 + 2 * c, 2, ' ', WHITE, (uint8_t)c);
    video_put(3 + 2 * c, 2, ' ', WHITE, (uint8_t)c);
  }
  // the tiles 0x01-0x0f, in yellow on black
  for (uint32_t g = 1; g < 16; g++) {
    video_put(1 + 2 * g, 4, (uint8_t)g, YELLOW, BLACK);
  }
  video_print(0, 6, "A ball bounces along row 8:", LIGHT_CYAN, BLUE);

  uart_puts("\nvideo: ");
  uart_puts(title);
  uart_puts("\nvideo: done\n");

  // the ball: a step each frame
  uint32_t x = 0, dx = 1, frame = CSR(csr.video.frame);
  for (;;) {
    while (CSR(csr.video.frame) == frame) {
    }
    frame = CSR(csr.video.frame);
    video_put(x, 8, ' ', WHITE, BLUE);
    if ((x == 0 && dx != 1) || x + 1 == cols) {
      dx = (uint32_t)-dx;
    }
    x += dx;
    video_put(x, 8, VIDEO_BALL, LIGHT_RED, BLUE);
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
