// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example: the synth of synth.h, block by block, in CPU clocks per sample.
// The baseline of the sound labs (lab 08's README, "The sound in clocks"):
// each lab that moves a block into hardware measures again.
//
// Each block runs N times in a function of its own, called through a
// pointer and never inlined; the clocks (rdcycle) less those of an empty
// function of the same kind (the call, the loop) are the block's. The voice
// is the music's, playing TetriSaraj's first song; the effects' voice plays
// the column-clear arpeggio. i2s_out writes into the FIFO with the
// amplifier off: N samples or fewer each time, so it never fills.
//
// Then the same note in hardware (lab 15, voices.h): the voices count and
// play every sample, the CPU only starts a note. hw_play: its three
// register writes; a new note, hardware: the score's next note, its step
// from the note table, its length in samples, hw_play. Once a note; no
// work a sample.
//
// Lab 16's filter: svf_step, the state-variable filter in software, a
// sample of it; hw_filter, the hardware's: a register write, when the
// cutoff moves.
//
// Lab 17's partials: additive_step, nine sines (a drawbar organ's note)
// in software, a sample of them; hw_partial, the hardware's: a partial set,
// once a sound; then the hardware adds 32 every sample.
//
// make load APP=synth_clocks (in 6.build); the table on the console.
//==========================================================================

#include "edusoc.h"
#include "audio.h"
#include "voices.h"
#include "tetris_music.h"

#define N 120  // calls a block; twice N fit in the FIFO (256)

static voice_t          fx;                        // the effects' voice, as in tetris_game.h
static svf_t            svf = {0, 0, 17046, 181};  // fc 1000 Hz, Q 0.7
static partial_t        organ[9];                  // nine drawbars at 8: A4's nine pitches
static volatile int32_t sink;                      // the results, so that no call is left out

typedef int32_t (*block_fn)(uint32_t);

#define BLOCK __attribute__((noinline, noipa))

// each block alone; i is the loop's count
static BLOCK int32_t t_none(uint32_t i) {
  return (int32_t)i;
}
static BLOCK int32_t t_seq(uint32_t i) {
  (void)i;
  return seq_next(&mus);  // a sample within a note: counting down
}
static BLOCK int32_t t_note(uint32_t i) {
  (void)i;
  mus.seq.left = 0;  // a new note each time: pitch_step, note_samples
  return seq_next(&mus);
}
static BLOCK int32_t t_osc(uint32_t i) {
  (void)i;
  return (int32_t)osc_step(&mus.osc);
}
static BLOCK int32_t t_wave(uint32_t i) {
  return wave_square(i << 11);  // + and - in turn
}
static BLOCK int32_t t_env(uint32_t i) {
  (void)i;
  return env_step(&mus.env);
}
static BLOCK int32_t t_vca(uint32_t i) {
  return vca((int32_t)i, mus.env.level);
}
static BLOCK int32_t t_mix(uint32_t i) {
  return mix((int32_t)i, mus.env.level);
}
static BLOCK int32_t t_i2s(uint32_t i) {
  if (!i2s_full()) {
    i2s_out((int16_t)i);
  }
  return 0;
}
// a voice: seq_next, osc_step, wave_square, env_step, vca
static BLOCK int32_t t_voice(uint32_t i) {
  (void)i;
  return voice_sample(&mus);
}
// a whole sample, as tetris_game.h's sound_feed() makes it: two voices, mixed,
// into the FIFO
static BLOCK int32_t t_sample(uint32_t i) {
  (void)i;
  if (!i2s_full()) {
    i2s_out((int16_t)mix(voice_sample(&fx), voice_sample(&mus)));
  }
  return 0;
}

// lab 16: the filter, a sample in software; its register, in hardware
static BLOCK int32_t t_svf(uint32_t i) {
  return svf_step(&svf, (int32_t)(i << 8) - 16384);
}
static BLOCK int32_t t_hw_filter(uint32_t i) {
  hw_filter(17046u + i, 181u, HW_LOW);
  return 0;
}

// lab 17: nine partials, a sample in software; a partial set, in hardware
static BLOCK int32_t t_additive(uint32_t i) {
  (void)i;
  return additive_step(organ, 9);
}
static BLOCK int32_t t_hw_partial(uint32_t i) {
  hw_partial(i & 31u, 0, 1024u + i, 0, 0, HW_SINE);  // gain 0: silent
  return 0;
}

// the same in hardware: the CPU's work once a note, none a sample
static BLOCK int32_t t_hw_play(uint32_t i) {
  hw_play(0, 78391571u, 1000u + i);  // A4, 1000 samples or more
  return 0;
}
static BLOCK int32_t t_hw_note(uint32_t i) {
  const score_t *s = mus.seq.score;
  const note_t  *n = &s->notes[i % s->n];
  if (n->note != REST && n->note != TIE) {
    hw_play(0, hw_step(n->note), note_samples(n->len, s->unit_us));
  }
  return 0;
}

// N calls of f, in clocks
static uint32_t clocks_of(block_fn f) {
  int32_t  acc = 0;
  uint32_t t0  = cycles();
  for (uint32_t i = 0; i < N; i++) {
    acc += f(i);
  }
  uint32_t t = cycles() - t0;
  sink       = acc;
  return t;
}

// a block's clocks a call, in tenths, less the empty function's
static uint32_t tenths(block_fn f) {
  uint32_t base = clocks_of(t_none);
  uint32_t t    = clocks_of(f);
  return (t > base) ? ((t - base) * 10u + N / 2) / N : 0;
}

static void put_tenths(uint32_t t) {
  uart_putdec(t / 10);
  uart_putc('.');
  uart_putdec(t % 10);
}

static void line(const char *name, uint32_t t, uint32_t budget) {
  uart_puts("synth_clocks: ");
  uart_puts(name);
  uart_putc(' ');
  put_tenths(t);
  uart_puts(" (");
  put_tenths(t * 100u / budget);  // tenths of a percent
  uart_puts("%)\n");
}

int main(void) {
  synth_rate      = audio_rate();
  uint32_t budget = CLK_MHZ * 1000000u / synth_rate;
  uart_puts("\nsynth_clocks: ");
  uart_putdec(synth_rate);
  uart_puts(" Hz at ");
  uart_putdec(CLK_MHZ);
  uart_puts(" MHz: ");
  uart_putdec(budget);
  uart_puts(" clocks a sample\n");

  hw_steps_init(synth_rate);
  music_start(songs[0]);
  voice_init(&fx, 3000, 0);
  voice_play(&fx, &fx_line, 0);
  seq_next(&mus);  // the first note: from here on, samples within it
  static const uint16_t bar[9] = {512, 1536, 1024, 2048, 3072, 4096, 5120, 6144, 8192};
  for (uint32_t k = 0; k < 9; k++) {  // A4: 440 Hz x 2^32 / the rate, x the ratio
    organ[k].step = ((440u << 20) / synth_rate << 12) / 1024u * bar[k];
    organ[k].gain = 24;
  }

  line("seq_next", tenths(t_seq), budget);
  line("osc_step", tenths(t_osc), budget);
  line("wave_square", tenths(t_wave), budget);
  line("env_step", tenths(t_env), budget);
  line("vca", tenths(t_vca), budget);
  line("mix", tenths(t_mix), budget);
  line("i2s_out", tenths(t_i2s), budget);
  line("voice_sample", tenths(t_voice), budget);
  line("a sample", tenths(t_sample), budget);
  line("a new note", tenths(t_note), budget);
  line("hw_play", tenths(t_hw_play), budget);
  line("a new note, hardware", tenths(t_hw_note), budget);
  line("svf_step", tenths(t_svf), budget);
  line("hw_filter", tenths(t_hw_filter), budget);
  line("additive_step", tenths(t_additive), budget);
  line("hw_partial", tenths(t_hw_partial), budget);
  uart_puts("synth_clocks: done\n");
  idle_forever();
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
