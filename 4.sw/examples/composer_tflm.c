// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, part 2: step 1's composer, its layers run by TFLite Micro, in
// int8. composer_tflm_table.h holds composer.tflite (libs.py, LiteRT Torch)
// and the note vectors in its input's units; tflm_run.cc runs it.
//
// The rest is composer.c's: the note vectors in, the logits in 1/16 bits
// out, and the same draw. The first notes of one tune on the console;
// libs.py tune tflm 1 composes the same.
//==========================================================================

#include "edusoc.h"
#include "tflm_run.h"
#include "composer_tflm_table.h"

#define MAX_NOTES 16u    // as composer_eml.c
#define ARENA     2048u  // bytes for TFLite Micro's tensors and its own state
#define EDGE      0u     // the code before the first note, and after the last
#define NOTE_REST 1u     // a pitch's code: a rest

static uint32_t rnd;  // never 0
static uint8_t  arena[ARENA] __attribute__((aligned(16)));

static uint32_t random32(void) {  // xorshift32 (Marsaglia)
  rnd ^= rnd << 13;
  rnd ^= rnd >> 17;
  rnd ^= rnd << 5;
  return rnd;
}

// logit[code], in 1/16 bits, from the last notes (0: the latest)
static void network(const uint8_t *pitch, const uint8_t *length, int32_t *logit) {
  int8_t *in = tflm_input();
  for (uint32_t j = 0; j < WINDOW; j++) {
    for (uint32_t i = 0; i < EMBED; i++) {
      in[j * EMBED + i]            = pitch_q[pitch[j]][i];
      in[(WINDOW + j) * EMBED + i] = length_q[length[j]][i];
    }
  }
  tflm_invoke();  // TFLite Micro: the two layers
  const int8_t *z = tflm_output();
  for (uint32_t k = 0; k < CODES; k++) {
    logit[k] = ((z[k] - OUT_ZERO) * OUT_MUL + (1 << 15)) >> 16;
  }
}

// one of n codes, drawn by their logits; skip: a code never drawn, or n
static uint32_t draw(const int32_t *logit, uint32_t n, uint32_t skip) {
  uint32_t w[PITCHES];
  int32_t  top   = logit[0];
  uint32_t total = 0;
  for (uint32_t k = 1; k < n; k++) {
    top = logit[k] > top ? logit[k] : top;
  }
  for (uint32_t k = 0; k < n; k++) {
    uint32_t d = (uint32_t)(top - logit[k]);
    w[k]       = (d >> 4) < 16u && k != skip ? (uint32_t)exp2_q15[d & 15u] >> (d >> 4) : 0u;
    total += w[k];
  }
  uint32_t r = (uint32_t)(((uint64_t)random32() * total) >> 32);  // 0 to total - 1
  uint32_t k = 0;
  while (r >= w[k]) {
    r -= w[k];
    k++;
  }
  return k;
}

int main(void) {
  uint8_t  pitch[WINDOW], length[WINDOW];  // the last notes, 0: the latest
  int32_t  logit[CODES];
  uint32_t n, t = 0;
  for (uint32_t j = 0; j < WINDOW; j++) {
    pitch[j] = length[j] = EDGE;
  }
  if (tflm_init(composer_model, arena, ARENA) != 0) {
    uart_puts("\ncomposer: TFLite Micro did not start\n");
    idle_forever();
  }
  rnd = 1u * 0x9E3779B9u;  // seed 1
  uart_puts("\ncomposer: TFLite Micro, seed 1, arena ");
  uart_putdec(tflm_arena_used());
  uart_puts(" bytes\ntune:");
  for (n = 0; n < MAX_NOTES; n++) {
    uint32_t t0 = cycles();  // a note: as composer.c counts it
    network(pitch, length, logit);
    uint32_t p = draw(logit, PITCHES, PITCHES);
    if (p == EDGE) {
      break;
    }
    uint32_t l = draw(&logit[PITCHES], LENGTHS, EDGE);  // a length is never the edge
    for (uint32_t j = WINDOW - 1; j > 0; j--) {
      pitch[j]  = pitch[j - 1];
      length[j] = length[j - 1];
    }
    pitch[0]  = (uint8_t)p;
    length[0] = (uint8_t)l;
    t += cycles() - t0;
    uart_putc(' ');
    uart_putdec(p == NOTE_REST ? 0 : PITCH_0 + p);
    uart_putc('.');
    uart_putdec(lens[l]);
  }
  uart_puts("\ncomposer: ");
  uart_putdec(t / n);
  uart_puts(" clocks a note\ncomposer: done\n");
  idle_forever();
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
