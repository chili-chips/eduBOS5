// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, part 4: step 1's voice, its dense layers on the MAC instruction
// (mac_cfu.h; lab 22's step 4 bitstream). voice_table.h as in voice.c.
//
// 1. The first layer: as voice.c, the note's row plus the loudness
//    column; two products a unit, on the CPU.
// 2. The second layer: 16 rows of 16 weights, 4 mac4 each.
// 3. The output layer: 32 rows of 16, 4 mac4 each; the steps, clamped,
//    each turned into a gain (v_gain).
// Each row's scale, bias and clamp on the CPU, as step 1.
//
// First a test: every note at 5 loudnesses, each step against step 1's C
// on the CPU. Then voice.c's frames on the console (vquant.py frames
// prints the same), and its phrase without end on the speaker.
//==========================================================================

#include "edusoc.h"
#include "audio.h"
#include "voices.h"
#include "mac_cfu.h"
#include "voice_table.h"

//--------------------------------------
// The network: its dense layers on the instruction
//--------------------------------------

// the first layer, ReLU, back to int8: step 1's C
static void layer1(uint32_t note, int32_t db, int8_t *a1) {
  note              = note < V_NOTE_LO ? V_NOTE_LO : note > V_NOTE_HI ? V_NOTE_HI : note;
  db                = db < V_LOUD_LO ? V_LOUD_LO : db > V_LOUD_HI ? V_LOUD_HI : db;
  const int8_t *row = v_rows[note - V_NOTE_LO];
  for (uint32_t i = 0; i < V_HIDDEN; i++) {
    int32_t h = row[i] * 16 + v_loud[i] * (db + 30);
    int32_t a = h < 0 ? 0 : (h + ((1 << V_SH1) >> 1)) >> V_SH1;  // rounded, not floored
    a1[i]     = (int8_t)(a > 127 ? 127 : a);
  }
}

// the steps of the partials for a note (MIDI) at a loudness (dB)
static void network(uint32_t note, int32_t db, int32_t *u) {
  int8_t a1[V_HIDDEN] __attribute__((aligned(4)));
  int8_t a2[V_HIDDEN2] __attribute__((aligned(4)));
  layer1(note, db, a1);
  for (uint32_t i = 0; i < V_HIDDEN2; i++) {
    int32_t z = mac_row(v_w2[i], a1, V_HIDDEN / 4u);
    int32_t a = (z * v_mul2[i] + v_b2[i] + (1 << (V_SHIFT - 1))) >> V_SHIFT;
    a2[i]     = (int8_t)(a < 0 ? 0 : a > 127 ? 127 : a);
  }
  for (uint32_t k = 0; k < V_PARTIALS; k++) {
    int32_t z = mac_row(v_w3[k], a2, V_HIDDEN2 / 4u);
    int32_t s = (z * v_mul3[k] + v_b3[k] + (1 << (V_SHIFT - 1))) >> V_SHIFT;
    u[k]      = s < -V_U_MAX ? -V_U_MAX : s > V_U_MAX ? V_U_MAX : s;
  }
}

// the gains of the partials
static void voice_gains(uint32_t note, int32_t db, uint8_t *gain) {
  int32_t u[V_PARTIALS];
  network(note, db, u);
  for (uint32_t k = 0; k < V_PARTIALS; k++) {
    gain[k] = v_gain[u[k] + V_U_MAX];
  }
}

//--------------------------------------
// Step 1's network on the CPU, for the test: the steps
//--------------------------------------
static void network_cpu(uint32_t note, int32_t db, int32_t *u) {
  int8_t a1[V_HIDDEN], a2[V_HIDDEN2];
  layer1(note, db, a1);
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
    int32_t s = (z * v_mul3[k] + v_b3[k] + (1 << (V_SHIFT - 1))) >> V_SHIFT;
    u[k]      = s < -V_U_MAX ? -V_U_MAX : s > V_U_MAX ? V_U_MAX : s;
  }
}

// every note at -50, -40 ... -10 dB: the instruction's steps against the
// CPU's; the frames that differ
static uint32_t check(uint32_t *frames) {
  int32_t  got[V_PARTIALS], want[V_PARTIALS];
  uint32_t bad = 0;
  *frames      = 0;
  for (uint32_t note = V_NOTE_LO; note <= V_NOTE_HI; note++) {
    for (int32_t db = V_LOUD_LO; db <= V_LOUD_HI; db += 10) {
      network(note, db, got);
      network_cpu(note, db, want);
      for (uint32_t k = 0; k < V_PARTIALS; k++) {
        if (got[k] != want[k]) {
          bad++;
          break;
        }
      }
      (*frames)++;
    }
  }
  return bad;
}

//--------------------------------------
// The frames and the phrase: voice.c's
//--------------------------------------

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
        uart_puts("voice_cfu: ");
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
  uint32_t n;
  uint32_t bad = check(&n);
  uart_puts("\nvoice_cfu: ");
  uart_putdec(n);
  uart_puts(" frames, every step as the CPU's: ");
  uart_puts(bad == 0 ? "pass" : "FAIL");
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
