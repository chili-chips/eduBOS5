// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example: the hardware synthesizer (lab 15, csr.synth, voices.h). The CPU
// only says which note, how loud and how long; four voices play it.
//
// The first line of "Sto cu, majko" (lab 08's first song) on voice 0, a
// sine, plucked; then four chords under it, on voices 1 to 3, as an organ.
// The note table comes from the rate: each semitone 2^(1/12) above the
// last (hw_steps_init). Between notes the CPU only waits.
//
// make load APP=beeps (in 6.build), with a speaker on the board.
//==========================================================================

#include "edusoc.h"
#include "audio.h"
#include "voices.h"

#define UNIT_MS 163  // a unit of the tune: a quarter beat, the song's tempo (labs 15 to 17)

typedef struct {
  uint8_t  note;  // MIDI: 64 is E4; 0 a rest
  uint16_t ms;
} beep_t;

// the tune's first line, one voice: {MIDI note, ms}
static const beep_t tune[] = {
    {64, 652}, {64, 326}, {69, 326}, {69, 163}, {67, 163}, {65, 326},
    {64, 326}, {67, 163}, {65, 163}, {64, 326}, {64, 326},
};

// the chords: A minor, D minor, E major, A minor; the tune's note on top
static const uint8_t chords[4][4] = {
    {69, 57, 60, 64},
    {74, 62, 65, 69},
    {64, 52, 56, 59},
    {69, 57, 60, 64},
};

static uint32_t rate;

// wait until `ms` have passed since t0 (samples): the voices play meanwhile
static void wait_from(uint32_t t0, uint32_t ms) {
  uint32_t n = rate * ms / 1000u;
  while (hw_ticks() - t0 < n) {
  }
}

int main(void) {
  rate = audio_rate();
  hw_steps_init(rate);
  uart_puts("\nbeeps: playing at ");
  uart_putdec(rate);
  uart_puts(" Hz, A4 step ");
  uart_putdec(hw_step(69));
  uart_puts("\n");
  audio_enable(1);

  for (;;) {
    // the tune: a sine, plucked (3 ms up, 652 ms down to nothing: the first note)
    hw_sound(HW_SINE, 128, 160, 58254, 267, 0, 5800);
    for (unsigned i = 0; i < sizeof(tune) / sizeof(tune[0]); i++) {
      uint32_t t0 = hw_ticks();
      if (tune[i].note != 0) {
        // the key up a quarter unit early: a breath between notes
        hw_play(0, hw_step(tune[i].note), rate * (tune[i].ms - UNIT_MS / 4) / 1000u);
      }
      wait_from(t0, tune[i].ms);
    }
    uart_puts("beeps: chords\n");
    // the chords: an organ (10 ms up, held, 50 ms down), quieter voices
    for (unsigned c = 0; c < 4; c++) {
      uint32_t t0  = hw_ticks();
      uint32_t len = rate * (4 * UNIT_MS - UNIT_MS / 4) / 1000u;
      hw_sound(HW_SAW, 128, 96, 17399, 2000, 255, 3480);
      for (unsigned v = 1; v < HW_VOICES; v++) {
        hw_play(v, hw_step(chords[c][v]), len);
      }
      hw_sound(HW_PULSE, 64, 160, 17399, 2000, 255, 3480);
      hw_play(0, hw_step(chords[c][0]), len);
      wait_from(t0, 4 * UNIT_MS);
    }
    wait_from(hw_ticks(), 4 * UNIT_MS);
    uart_puts("beeps: again\n");
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
