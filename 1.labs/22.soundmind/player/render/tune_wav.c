// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The player's renderer for lab 22's tunes: a tune as the models print it
// ("note.len ...", a MIDI note or 0 for a rest, a length in sixteenths)
// into the samples the firmware puts into the I2S FIFO. It includes the
// firmware's own synth (4.sw/examples/synth.h) and sets the voice as
// rules.c, markov.c and composer*.c do: peak 4000, a decay step every
// rate / 375 samples, a sixteenth of 208 333 us, the tune once.
//
//   cc -O2 -I4.sw/examples -o tune_wav tune_wav.c
//   python3 rules.py tune 1 | ./tune_wav > tune.raw   (16-bit mono, 24 107 Hz)
//==========================================================================

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

#include "synth.h"

#define RATE     24107  // csr.i2s.rate: 108 MHz / (2 x 70 x 32)
#define MAXNOTES 1024

int main(void) {
  static note_t tune[MAXNOTES];
  uint32_t      n = 0;
  unsigned      note, len;
  while (n < MAXNOTES && scanf(" %u.%u", &note, &len) == 2) {
    if (note > 127 || len == 0 || len > 255) {
      fprintf(stderr, "tune_wav: note %u: %u.%u\n", n, note, len);
      return 1;
    }
    tune[n].note = (uint8_t)note;
    tune[n].len  = (uint8_t)len;
    n++;
  }
  if (n == 0) {
    fprintf(stderr, "tune_wav: no notes\n");
    return 1;
  }
  score_t score = {"a tune", tune, n, 208333};
  voice_t v;
  synth_rate = RATE;
  voice_init(&v, 4000, synth_rate / 375u);
  voice_play(&v, &score, 0);
  while (voice_busy(&v)) {
    int16_t s = (int16_t)voice_sample(&v);
    fwrite(&s, 2, 1, stdout);  // little-endian on the PC
  }
  return 0;
}
