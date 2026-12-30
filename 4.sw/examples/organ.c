// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example: additive synthesis on the hardware synthesizer (lab 17,
// csr.synth, voices.h). The CPU sets the partials once a sound and starts
// each note; the hardware adds the sines, every sample.
//
// The first line of "Sto cu, majko" (lab 08's first song) on additive
// voice 0, three times: with Hammond's drawbars at 88 8000 000, then at
// 00 8080 800 (odd harmonics: hollow), then as Risset's bell. Then a
// chord, A minor, on three additive voices, nine drawbars each: 27
// partials.
//
// make load APP=organ (in 6.build), with a speaker on the board.
//==========================================================================

#include "edusoc.h"
#include "audio.h"
#include "voices.h"

#define UNIT_MS 163  // a unit of the tune: a quarter beat, the song's tempo (labs 15 to 17)

typedef struct {
  uint8_t  note;  // MIDI: 64 is E4
  uint16_t ms;
} beep_t;

// the tune's first line: {MIDI note, ms}
static const beep_t tune[] = {
    {64, 652}, {64, 326}, {69, 326}, {69, 163}, {67, 163}, {65, 326},
    {64, 326}, {67, 163}, {65, 163}, {64, 326}, {64, 326},
};

// Hammond's nine drawbars, 16' first: each one's ratio to the note x 1024
static const uint16_t bar_ratio[9] = {512, 1536, 1024, 2048, 3072, 4096, 5120, 6144, 8192};

// Risset's bell (J.-C. Risset, 1969; the table of Dodge and Jerse,
// "Computer Music"): ratio x 1024, detune x 256 (1 Hz is 696), gain (the
// loudness x 16.5), decay a sample (gone in its length x 2 s)
typedef struct {
  uint16_t ratio;
  int16_t  detune;
  uint8_t  gain;
  uint16_t decay;
} bell_t;

static const bell_t bell_part[11] = {
    {573, 0, 17, 87},   {573, 696, 11, 97}, {942, 0, 17, 134},   {942, 1183, 30, 158},
    {1219, 0, 44, 268}, {1741, 0, 28, 249}, {2048, 0, 24, 348},  {2806, 0, 22, 435},
    {3072, 0, 22, 580}, {3850, 0, 17, 870}, {4168, 0, 22, 1160},
};

static uint32_t rate;

// a registration as organists write it, "88 8000 000", 16' first: the
// partials first to first + 8 follow additive voice `voice`. A level's
// gain: 3 x the level (all nine at 8: 216 of 255, never clipped)
static void drawbars(uint32_t first, uint32_t voice, const char *reg) {
  hw_envelope(34952, 0, 255, 17403);  // 5 ms up, held, 10 ms down
  for (uint32_t b = 0; b < 9 && *reg; reg++) {
    if (*reg != ' ') {
      hw_partial(first + b, voice, bar_ratio[b], 0, 3u * (uint32_t)(*reg - '0'), HW_SINE);
      b++;
    }
  }
}

// the bell: each partial struck, then down to 0 at its own pace
static void bell(uint32_t first, uint32_t voice) {
  for (uint32_t k = 0; k < 11; k++) {
    const bell_t *b = &bell_part[k];
    hw_envelope(65535, b->decay, 0, b->decay);
    hw_partial(first + k, voice, b->ratio, b->detune, b->gain, HW_SINE);
  }
}

// partials first to first + n - 1: silent
static void silence(uint32_t first, uint32_t n) {
  for (uint32_t p = first; p < first + n; p++) {
    hw_partial(p, 0, 1024, 0, 0, HW_SINE);
  }
}

// wait until `ms` have passed since t0 (samples)
static void wait_from(uint32_t t0, uint32_t ms) {
  uint32_t n = rate * ms / 1000u;
  while (hw_ticks() - t0 < n) {
  }
}

// the tune on additive voice 0: the key up a quarter unit early
static void play_tune(void) {
  for (unsigned i = 0; i < sizeof(tune) / sizeof(tune[0]); i++) {
    uint32_t t0 = hw_ticks();
    hw_play(0 | HW_ADD, hw_step(tune[i].note), rate * (tune[i].ms - UNIT_MS / 4) / 1000u);
    wait_from(t0, tune[i].ms);
  }
}

int main(void) {
  rate = audio_rate();
  hw_steps_init(rate);
  uart_puts("\norgan: drawbars 88 8000 000 at ");
  uart_putdec(rate);
  uart_puts(" Hz\n");
  audio_enable(1);
  silence(0, HW_PARTIALS);

  for (;;) {
    drawbars(0, 0, "88 8000 000");
    play_tune();
    uart_puts("organ: drawbars 00 8080 800\n");
    drawbars(0, 0, "00 8080 800");
    play_tune();
    uart_puts("organ: bell\n");
    bell(0, 0);
    play_tune();
    wait_from(hw_ticks(), 1500);
    uart_puts("organ: chord\n");
    silence(9, 2);  // the bell's last two
    drawbars(0, 0, "88 8000 000");
    drawbars(9, 1, "88 8000 000");
    drawbars(18, 2, "88 8000 000");
    hw_play(0 | HW_ADD, hw_step(57), rate);  // A3, C4, E4: a second each
    hw_play(1 | HW_ADD, hw_step(60), rate);
    hw_play(2 | HW_ADD, hw_step(64), rate);
    wait_from(hw_ticks(), 1500);
    silence(9, 18);
    uart_puts("organ: again\n");
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
