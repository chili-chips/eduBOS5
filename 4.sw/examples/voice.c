// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, part 1: the voice as a small neural network, in int8.
// voice_table.h holds it, trained on clarinet recordings. In: a note and its
// loudness; out: the gains of lab 17's 32 partials, the clarinet's harmonics.
// Every 4 ms (a frame) the CPU runs it again and sets the partials; the
// hardware makes the samples between.
//
// 1. The first layer: the note's row (its pitch's sines and cosines folded
//    in) plus the loudness column times the dB. ReLU, a rounded shift.
// 2. The second layer: int8 times int8 into int32; a multiply and a shift
//    for each output (its own scale) back to int8. ReLU.
// 3. The output layer the same way, to the logit in 1/8 steps; one table
//    gives each partial's gain. No float, no division.
//
// First the gains of the bench's frames on the console (vquant.py frames
// prints the same), then a phrase without end on the speaker, each note
// swelling and fading.
//==========================================================================

#include "edusoc.h"
#include "audio.h"
#include "voices.h"
#include "voice_table.h"

// the gains of the partials for a note (MIDI) at a loudness (dB)
static void voice_gains(uint32_t note, int32_t db, uint8_t *gain) {
  int8_t a1[V_HIDDEN], a2[V_HIDDEN2];
  note              = note < V_NOTE_LO ? V_NOTE_LO : note > V_NOTE_HI ? V_NOTE_HI : note;
  db                = db < V_LOUD_LO ? V_LOUD_LO : db > V_LOUD_HI ? V_LOUD_HI : db;
  const int8_t *row = v_rows[note - V_NOTE_LO];
  for (uint32_t i = 0; i < V_HIDDEN; i++) {
    int32_t h = row[i] * 16 + v_loud[i] * (db + 30);
    int32_t a = h < 0 ? 0 : (h + ((1 << V_SH1) >> 1)) >> V_SH1;  // rounded, not floored
    a1[i]     = (int8_t)(a > 127 ? 127 : a);
  }
  for (uint32_t i = 0; i < V_HIDDEN2; i++) {
    int32_t z = 0;
    for (uint32_t j = 0; j < V_HIDDEN; j++) {
      z += a1[j] * v_w2[i][j];
    }
    int32_t a = (z * v_mul2[i] + v_b2[i] + (1 << (V_SHIFT - 1))) >> V_SHIFT;
    a2[i]     = (int8_t)(a < 0 ? 0 : a > 127 ? 127 : a);
  }
  for (uint32_t k = 0; k < V_PARTIALS; k++) {
    int32_t z = 0;
    for (uint32_t j = 0; j < V_HIDDEN2; j++) {
      z += a2[j] * v_w3[k][j];
    }
    int32_t u = (z * v_mul3[k] + v_b3[k] + (1 << (V_SHIFT - 1))) >> V_SHIFT;
    u         = u < -V_U_MAX ? -V_U_MAX : u > V_U_MAX ? V_U_MAX : u;
    gain[k]   = v_gain[u + V_U_MAX];
  }
}

// partial k, harmonic k + 1 of additive voice 0, at this gain
static void set_partials(const uint8_t *gain) {
  for (uint32_t k = 0; k < V_PARTIALS; k++) {
    hw_partial(k, 0, 1024u * (k + 1u), 0, gain[k], HW_SINE);
  }
}

// a note's loudness t ms into it, of len ms: up to -15 dB in 60 ms, then
// down to -35 at its end (a breath)
static int32_t swell(uint32_t t, uint32_t len) {
  if (t < 60u) {
    return -40 + (int32_t)(25u * t / 60u);
  }
  return -15 - (int32_t)(20u * (t - 60u) / (len - 60u));
}

// the bench's frames: notes 40 to 94, 9 apart, each at -45, -30, -15 dB
static void frames(void) {
  uint8_t gain[V_PARTIALS];
  for (uint32_t note = 40; note <= 94; note += 9) {
    for (int32_t db = -45; db <= -15; db += 15) {
      uint32_t t0 = cycles();
      voice_gains(note, db, gain);
      uint32_t t = cycles() - t0;
      uart_puts("\nvoice: ");
      uart_putdec(note);
      uart_putc(' ');
      uart_putc('-');
      uart_putdec((uint32_t)-db);
      uart_puts(": ");
      for (uint32_t k = 0; k < V_PARTIALS; k++) {
        uart_putdec(gain[k]);
        uart_putc(k + 1 < V_PARTIALS ? ' ' : '\n');
      }
      if (note == 40 && db == -45) {
        uart_puts("voice: ");
        uart_putdec(t);
        uart_puts(" clocks a frame");
      }
    }
  }
  uart_puts("\nvoice: done\n");
}

// a phrase of the first song (lab 08's "Sto cu, majko"), a note: MIDI, ms
static const uint16_t phrase[][2] = {
    {64, 400}, {64, 200}, {69, 200}, {69, 100}, {67, 100}, {65, 200},
    {64, 200}, {67, 100}, {65, 100}, {64, 200}, {64, 400},
};

int main(void) {
  frames();
  uint32_t rate  = audio_rate();
  uint32_t frame = rate * 4u / 1000u;  // 4 ms of samples
  uint8_t  gain[V_PARTIALS];
  hw_steps_init(rate);
  audio_enable(1);
  hw_envelope(34952, 0, 255, 17403);  // 5 ms up, held, 10 ms down
  for (;;) {
    for (uint32_t i = 0; i < sizeof(phrase) / sizeof(phrase[0]); i++) {
      uint32_t note = phrase[i][0], len = phrase[i][1];
      voice_gains(note, swell(0, len), gain);
      set_partials(gain);
      uint32_t t0 = hw_ticks();
      hw_play(0 | HW_ADD, hw_step(note), rate * (len - 20u) / 1000u);
      for (uint32_t t = hw_ticks() - t0; t < rate * len / 1000u; t = hw_ticks() - t0) {
        voice_gains(note, swell(t * 1000u / rate, len), gain);  // a new frame
        set_partials(gain);
        while (hw_ticks() - t0 < t + frame) {
        }
      }
    }
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
