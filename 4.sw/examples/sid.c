// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example: subtractive synthesis on the hardware synthesizer (lab 16,
// csr.synth, voices.h). The CPU says which note and moves the filter; the
// voices and the filter do the rest.
//
// The first line of "Sto cu, majko" (lab 08's first song) on voice 0: a
// saw through the low-pass, its cutoff swept up and down while the notes
// hold: the "wah". Then four bars SID style: a filtered pulse bass
// (voice 1), a saw hard-synced to it (voice 2: set a minor tenth over
// the bass, it sounds at the bass's pitch, with its own color), a triangle ring-modulated by that saw (voice 3: a bell), and a
// noise hi-hat on each beat (voice 0).
//
// make load APP=sid (in 6.build), with a speaker on the board.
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

// a bar: the bass, its synced saw, the bell (MIDI notes)
static const uint8_t bars[4][3] = {
    {45, 60, 72},  // A minor: A2; C4 synced; C5
    {50, 65, 77},  // D minor: D3; F4 synced; F5
    {40, 55, 68},  // E major: E2; G3 synced; G#4
    {45, 60, 72},  // A minor
};

static uint32_t rate;

// the sweep: the cutoff between 240 and 2440 Hz, a step each millisecond,
// up and down in 16 units of the tune (2.6 s)
static uint32_t f_lo, f_hi, f_now, f_step;
static int      f_down;

static void sweep(void) {
  if (!f_down) {
    f_now += f_step;
    if (f_now >= f_hi) {
      f_down = 1;
    }
  }
  else {
    f_now -= f_step;
    if (f_now <= f_lo) {
      f_down = 0;
    }
  }
  hw_filter(f_now, 90, HW_LOW);  // Q 1.4
}

// wait until `ms` have passed since t0 (samples), the filter swept once a
// millisecond; the voices play meanwhile
static void wait_from(uint32_t t0, uint32_t ms) {
  uint32_t n    = rate * ms / 1000u;
  uint32_t next = hw_ticks() + rate / 1000u;
  while (hw_ticks() - t0 < n) {
    if ((int32_t)(hw_ticks() - next) >= 0) {
      next += rate / 1000u;
      sweep();
    }
  }
}

int main(void) {
  rate = audio_rate();
  hw_steps_init(rate);
  f_lo   = hw_cutoff(rate, 240);
  f_hi   = hw_cutoff(rate, 2440);
  f_step = (f_hi - f_lo) / (8u * UNIT_MS);
  f_now  = f_lo;
  hw_filter(f_now, 90, HW_LOW);
  uart_puts("\nsid: playing at ");
  uart_putdec(rate);
  uart_puts(" Hz, cutoff ");
  uart_putdec(f_lo);
  uart_puts(" to ");
  uart_putdec(f_hi);
  uart_puts("\n");
  audio_enable(1);

  for (;;) {
    // the tune: a saw, through the filter (3 ms up, held at 3/4, 30 ms down)
    hw_sound(HW_SAW | HW_FILT, 128, 160, 58254, 1000, 192, 5800);
    for (unsigned i = 0; i < sizeof(tune) / sizeof(tune[0]); i++) {
      uint32_t t0 = hw_ticks();
      if (tune[i].note != 0) {
        // the key up a quarter unit early: a breath between notes
        hw_play(0, hw_step(tune[i].note), rate * (tune[i].ms - UNIT_MS / 4) / 1000u);
      }
      wait_from(t0, tune[i].ms);
    }
    uart_puts("sid: bars\n");
    for (unsigned b = 0; b < 4; b++) {
      uint32_t t0  = hw_ticks();
      uint32_t len = rate * (4 * UNIT_MS - UNIT_MS / 4) / 1000u;
      hw_sound(HW_PULSE | HW_FILT, 64, 128, 17399, 2000, 200, 3480);
      hw_play(1, hw_step(bars[b][0]), len);
      hw_sound(HW_SAW | HW_SYNC, 128, 72, 17399, 2000, 200, 3480);
      hw_play(2, hw_step(bars[b][1]), len);
      hw_sound(HW_TRI | HW_RING, 128, 72, 58254, 300, 0, 3480);
      hw_play(3, hw_step(bars[b][2]), len);
      // the hi-hat: noise, high (white), 30 ms
      hw_sound(HW_NOISE, 128, 96, 65535, 6000, 0, 6000);
      for (unsigned k = 0; k < 4; k++) {
        hw_play(0, hw_step(108), rate * (UNIT_MS - UNIT_MS / 4) / 1000u);
        wait_from(t0, (k + 1) * UNIT_MS);
      }
    }
    wait_from(hw_ticks(), 4 * UNIT_MS);
    uart_puts("sid: again\n");
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
