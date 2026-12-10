// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example: a short melody on the speaker (I2S, the MAX98357A amplifier).
// Each note is a square wave from a phase accumulator: 16 bits of phase,
// a step of freq x 65536 / rate a sample; the top bit gives + or -.
//
// make load APP=melody (in 6.build), with a speaker on the board's
// connector.
//==========================================================================

#include "edusoc.h"
#include "audio.h"

#define VOLUME 4000  // of 32767

typedef struct {
  uint16_t hz;  // 0: a rest
  uint16_t ms;
} note_t;

// "Mary had a little lamb"
static const note_t melody[] = {
    {659, 300}, {587, 300}, {523, 300}, {587, 300}, {659, 300}, {659, 300}, {659, 600},
    {587, 300}, {587, 300}, {587, 600}, {659, 300}, {784, 300}, {784, 600}, {0, 300},
};

static void play(const note_t *n, uint32_t rate) {
  uint32_t step  = ((uint32_t)n->hz << 16) / rate;
  uint32_t count = rate * n->ms / 1000u;
  uint32_t phase = 0;
  for (uint32_t i = 0; i < count; i++) {
    int16_t s = 0;
    if (n->hz) {
      s = (phase & 0x8000u) ? -VOLUME : VOLUME;
    }
    audio_put(s, s);
    phase += step;
  }
}

int main(void) {
  uint32_t rate = audio_rate();

  uart_puts("\nmelody: playing at ");
  uart_putdec(rate);
  uart_puts(" Hz\n");
  audio_enable(1);
  for (;;) {
    for (unsigned i = 0; i < sizeof(melody) / sizeof(melody[0]); i++) {
      play(&melody[i], rate);
    }
    uart_puts("melody: again\n");
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
