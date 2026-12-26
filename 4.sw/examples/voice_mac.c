// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, part 3: step 1's voice, its three layers on the MAC array
// (mac.h; lab 22's step 3 bitstream). voice_table.h as in voice.c.
//
// 1. The first layer, as a dense one: 56 inputs, 16 at the note's place
//    (its row, the pitch's sines and cosines folded in) and the loudness
//    (dB + 30) last. ReLU and the shift back to int8: its clamp and shift.
// 2. The second layer, from X into X.
// 3. The output layer, into R: the steps, clamped to +-V_U_MAX.
// The CPU only places the note and its loudness in X, and turns each
// step into a gain (v_gain).
//
// First a test: every note at 5 loudnesses, each step of the MAC against
// step 1's C on the CPU. Then voice.c's frames on the console (vquant.py
// frames prints the same), and its phrase without end on the speaker.
//==========================================================================

#include "edusoc.h"
#include "audio.h"
#include "voices.h"
#include "mac.h"
#include "voice_table.h"

#define V_NOTES   (V_NOTE_HI - V_NOTE_LO + 1u)  // 55
#define IN_COLS   (V_NOTES + 1u)                // a place a note, then the loudness
#define X_HIDDEN  64u                           // the first layer's outputs in X
#define X_HIDDEN2 96u                           // the second's

//--------------------------------------
// The network on the MAC array
//--------------------------------------
static mac_layer_t layer1, layer2, layer3;
static uint32_t    hot;  // the note's place in X now

// the weights into W, the scales into P: once
static void mac_load(void) {
  int8_t   row[IN_COLS];
  uint32_t c = 0;
  mac_init();
  for (uint32_t i = 0; i < V_HIDDEN; i++) {  // unit i: its weight for each note, then the dB
    for (uint32_t n = 0; n < V_NOTES; n++) {
      row[n] = v_rows[n][i];
    }
    row[V_NOTES] = v_loud[i];
    c            = mac_load_row(c, row, IN_COLS);
    mac_load_post(i, 0, 1);
  }
  layer1 = mac_layer(0, V_HIDDEN, IN_COLS, 0, 1, X_HIDDEN, 0, V_SH1, 0, 127);
  layer2 = mac_layer(c, V_HIDDEN2, V_HIDDEN, X_HIDDEN, 1, X_HIDDEN2, V_HIDDEN, V_SHIFT, 0, 127);
  for (uint32_t i = 0; i < V_HIDDEN2; i++) {
    c = mac_load_row(c, v_w2[i], V_HIDDEN);
    mac_load_post(V_HIDDEN + i, v_b2[i], v_mul2[i]);
  }
  layer3 = mac_layer(c, V_PARTIALS, V_HIDDEN2, X_HIDDEN2, 0, 0, V_HIDDEN + V_HIDDEN2, V_SHIFT,
                     -V_U_MAX, V_U_MAX);
  for (uint32_t k = 0; k < V_PARTIALS; k++) {
    c = mac_load_row(c, v_w3[k], V_HIDDEN2);
    mac_load_post(V_HIDDEN + V_HIDDEN2 + k, v_b3[k], v_mul3[k]);
  }
  hot = 0;
}

// the steps of the partials for a note (MIDI) at a loudness (dB), in R
static void network(uint32_t note, int32_t db) {
  note = note < V_NOTE_LO ? V_NOTE_LO : note > V_NOTE_HI ? V_NOTE_HI : note;
  db   = db < V_LOUD_LO ? V_LOUD_LO : db > V_LOUD_HI ? V_LOUD_HI : db;
  mac_x(hot, 0);
  hot = note - V_NOTE_LO;
  mac_x(hot, 16);  // the row times 16, as voice.c
  mac_x(V_NOTES, (int8_t)(db + 30));
  mac_dense(&layer1);
  mac_dense(&layer2);  // each waits for the one before
  mac_dense(&layer3);
}

// the gains of the partials
static void voice_gains(uint32_t note, int32_t db, uint8_t *gain) {
  network(note, db);
  for (uint32_t k = 0; k < V_PARTIALS; k++) {
    gain[k] = v_gain[mac_out(k) + V_U_MAX];  // the first waits for the layer
  }
}

//--------------------------------------
// Step 1's network on the CPU, for the test: the steps
//--------------------------------------
static void network_cpu(uint32_t note, int32_t db, int32_t *u) {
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
    int32_t s = (z * v_mul3[k] + v_b3[k] + (1 << (V_SHIFT - 1))) >> V_SHIFT;
    u[k]      = s < -V_U_MAX ? -V_U_MAX : s > V_U_MAX ? V_U_MAX : s;
  }
}

// every note at -50, -40 ... -10 dB: the MAC's steps against the CPU's;
// the frames that differ
static uint32_t check(uint32_t *frames) {
  int32_t  want[V_PARTIALS];
  uint32_t bad = 0;
  *frames      = 0;
  for (uint32_t note = V_NOTE_LO; note <= V_NOTE_HI; note++) {
    for (int32_t db = V_LOUD_LO; db <= V_LOUD_HI; db += 10) {
      network(note, db);
      network_cpu(note, db, want);
      for (uint32_t k = 0; k < V_PARTIALS; k++) {
        if (mac_out(k) != want[k]) {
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
      mac_clear();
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
        uart_puts("voice_mac: ");
        uart_putdec(t);
        uart_puts(" clocks a frame, the MAC busy ");
        uart_putdec(mac_clocks());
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
  uint32_t t_start = cycles();
  mac_load();
  uint32_t t_load = cycles() - t_start;
  uint32_t n;
  uint32_t bad = check(&n);
  uart_puts("\nvoice_mac: ");
  uart_putdec(1u << mac_log2n);
  uart_puts(" lanes, the weights loaded in ");
  uart_putdec(t_load);
  uart_puts(" clocks");
  uart_puts("\nvoice_mac: ");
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
