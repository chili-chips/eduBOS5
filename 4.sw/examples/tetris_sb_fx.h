// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// TetriSaraj on the Sound Blaster (drivers/sb.h): the card's start, its
// mixer, the files of the microSD card into the SDRAM, and the effects, 8-bit
// PCM by DMA. The music is the program's: tetris_sb.h's, by the CPU (lab 19,
// part 9), or tetris_full.h's, by the sequencer (lab 21).
//==========================================================================

#ifndef TETRIS_SB_FX_H
#define TETRIS_SB_FX_H

#include "fat.h"
#include "sb.h"
#include "sd.h"

// the effects: their files, in this order
enum { FX_START, FX_LOCK, FX_LINE, FX_OVER, FX_LEVEL, FX_N };

static const char *const fx_file[FX_N] = {"START.RAW", "LOCK.RAW", "LINE.RAW", "OVER.RAW",
                                          "LEVEL.RAW"};

#define FX_AT 0x200000u  // the effects in the SDRAM, a 64 KB DMA page each

// the CT1345's levels, both sides: master, voice (the effects), FM
#define MIX_MASTER 0xffu  // 0 dB
#define MIX_VOICE  0xffu  // 0 dB
#define MIX_FM     0xddu  // -4 dB
#define MIX_DUCK   0x99u  // -11 dB: FM while an effect plays

// The volume: the CT1345's master, 8 levels of about 4 dB: volume 1 is its
// least (-46 dB, near silence; 0 the same), VOL_MAX 0 dB, the start
#define VOL_START VOL_MAX

// the POST code (port 80) at each frame's end, for the bench
#define POST_FRAME 0x40u

static uint32_t fx_len[FX_N];  // bytes, 0: no file
static int      fx_on;         // an effect plays: FM is down

//--------------------------------------------------------
// the files: into the SDRAM
//--------------------------------------------------------
static uint32_t load_at, load_n;

static void load_part(const uint8_t *d, uint32_t n) {
  for (uint32_t i = 0; i < n; i++) {
    SDRAM8[load_at + load_n++] = d[i];
  }
}

// name into the SDRAM at at, at most max bytes; its length, 0: none
static uint32_t load(const char *name, uint32_t at, uint32_t max) {
  fat_entry_t e;
  if (fat_find(name, &e) || e.size > max) {
    return 0;
  }
  load_at = at;
  load_n  = 0;
  return fat_read(&e, load_part) == 0 ? load_n : 0;
}

//--------------------------------------------------------
// the effects: single-cycle DMA, an IRQ at the end
//--------------------------------------------------------
static void sound_play(int i) {
  uint32_t n = fx_len[i];
  if (n == 0) {
    return;
  }
  outb(0x0a, 0x05);   // the DMA masked: the effect playing stops
  (void)sb_irq();     // its IRQ, if it has just ended
  dsp_w(0x14);        // a block of n bytes; the DSP waits for the DMA
  dsp_w(n - 1u);
  dsp_w((n - 1u) >> 8);
  dma1(FX_AT + ((uint32_t)i << 16), n, 0);
  mix_w(0x26, MIX_DUCK);
  fx_on = 1;
}

// the effect's end: the music back up
static void fx_poll(void) {
  if (fx_on && sb_irq()) {
    fx_on = 0;
    mix_w(0x26, MIX_FM);
  }
}

// the volume keys, to the master
static void volume_poll(void) {
  static int vol_set = VOL_START;
  if (volume != vol_set) {
    vol_set      = volume;
    uint32_t lvl = (uint32_t)(volume > 0 ? volume - 1 : 0);  // 0 to 7
    mix_w(0x22, (lvl << 5) | (lvl << 1));
  }
}

// the mixer's levels, the DSP's rate
static void card_start(void) {
  mix_w(0x00, 0x00);  // the mixer's reset
  mix_w(0x22, MIX_MASTER);
  mix_w(0x04, MIX_VOICE);
  mix_w(0x26, MIX_FM);
  dsp_w(0xd1);        // the speaker on
  dsp_w(0x40);        // 22050 Hz: 256 - 1e6 / 22050
  dsp_w(256u - 1000000u / 22050u);
}

// the effects' files
static void fx_load(void) {
  for (int i = 0; i < FX_N; i++) {
    fx_len[i] = load(fx_file[i], FX_AT + ((uint32_t)i << 16), 65536u);
    if (fx_len[i]) {
      uart_puts(" ");
      uart_puts(fx_file[i]);
    }
  }
}

#endif  // TETRIS_SB_FX_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
