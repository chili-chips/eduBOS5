// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, part 2: voice_tflm.c with TFLite Micro's model compiled ahead
// (aot.py): voice_aot_net.cc runs its layers with TFLite Micro's own
// kernel, but no interpreter. Each note's features in the input's units
// still come from voice_tflm_table.h; its .tflite file is not linked.
//
// The gains of the bench's frames on the console; libs.py frames tflm
// prints the same.
//==========================================================================

#include "edusoc.h"
#include "voice_aot_net.h"
#include "voice_tflm_table.h"

// the gains of the partials for a note (MIDI) at a loudness (dB)
static void voice_gains(uint32_t note, int32_t db, uint8_t *gain) {
  int8_t *in      = voice_aot_input();
  note            = note < V_NOTE_LO ? V_NOTE_LO : note > V_NOTE_HI ? V_NOTE_HI : note;
  db              = db < V_LOUD_LO ? V_LOUD_LO : db > V_LOUD_HI ? V_LOUD_HI : db;
  const int8_t *f = v_features[note - V_NOTE_LO];
  in[0]           = f[0];                    // the pitch
  in[1]           = v_loud[db - V_LOUD_LO];  // the loudness
  for (uint32_t i = 2; i < V_FEATURES; i++) {
    in[i] = f[i - 1];  // the pitch's sines and cosines
  }
  voice_aot_invoke();  // the three layers, compiled ahead
  const int8_t *z = voice_aot_output();
  for (uint32_t k = 0; k < V_PARTIALS; k++) {
    int32_t u = ((z[k] - OUT_ZERO) * OUT_MUL + (1 << 15)) >> 16;  // rounded: half up, as libs.py
    u         = u < -V_U_MAX ? -V_U_MAX : u > V_U_MAX ? V_U_MAX : u;
    gain[k]   = v_gain[u + V_U_MAX];
  }
}

// the bench's frames: notes 40 to 94, 9 apart, each at -45, -30, -15 dB
int main(void) {
  uint8_t  gain[V_PARTIALS];
  uint32_t t = 0, n = 0;
  uart_puts("\nvoice: TFLite Micro compiled ahead, arena ");
  uart_putdec(VOICE_AOT_ARENA);
  uart_puts(" bytes");
  for (uint32_t note = 40; note <= 94; note += 9) {
    for (int32_t db = -45; db <= -15; db += 15) {
      uint32_t t0 = cycles();
      voice_gains(note, db, gain);
      t += cycles() - t0;
      n++;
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
    }
  }
  uart_puts("voice: ");
  uart_putdec(t / n);  // floored: as voice_tflm.c
  uart_puts(" clocks a frame\nvoice: done\n");
  idle_forever();
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
