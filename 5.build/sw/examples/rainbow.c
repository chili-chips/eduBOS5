// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example: a rainbow on the board's WS2812 LED. The colour walks round the
// colour wheel, a step every 5 ms, at 1/8 of the full brightness.
//
// make load APP=rainbow (in 5.build).
//==========================================================================

#include "edusoc.h"
#include "ws2812.h"

#define STEP_US 5000
#define DIM     3  // brightness: 1 / 2**DIM

// the colour wheel: 0 red, 85 green, 170 blue, and back to red at 255
static void wheel(uint8_t pos, uint8_t *r, uint8_t *g, uint8_t *b) {
  if (pos < 85) {
    *r = (uint8_t)(255 - pos * 3);
    *g = (uint8_t)(pos * 3);
    *b = 0;
  }
  else if (pos < 170) {
    pos -= 85;
    *r = 0;
    *g = (uint8_t)(255 - pos * 3);
    *b = (uint8_t)(pos * 3);
  }
  else {
    pos -= 170;
    *r = (uint8_t)(pos * 3);
    *g = 0;
    *b = (uint8_t)(255 - pos * 3);
  }
}

int main(void) {
  uart_puts("\nrainbow: the WS2812 LED walks the colour wheel\n");
  uint8_t pos = 0;
  for (;;) {
    uint8_t r, g, b;
    wheel(pos, &r, &g, &b);
    ws2812_put(r >> DIM, g >> DIM, b >> DIM);
    ws2812_wait();
    pos += 2;
    delay_us(STEP_US);
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
