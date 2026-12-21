// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The song sequencer of lab 21 (song_seq.sv), on the lab's own bus page,
// 0x7000_0000 (song.rdl); only that lab's bitstream has it.
//
// A .SEQ file (mid2seq.py) in the SDRAM: 32 bytes of title, then events.
//==========================================================================

#ifndef SONG_H
#define SONG_H

#include "../../1.labs/21.TetriSaraj-Full/1.gowin/src/generated/song_csr.h"
#include "edusoc.h"

#define SONG(member) (*(volatile uint32_t *)(uintptr_t)(0x70000000u + offsetof(song_csr_t, member)))

#define SONG_TITLE 32u  // bytes before the first event

// the .SEQ file at a byte address of the SDRAM, from its start
static inline void song_load(uint32_t at) {
  SONG(song) = at + SONG_TITLE;
}

// 1: play, in a loop; 0: pause, every key up
static inline void song_play(int on) {
  SONG(ctrl) = SONG_CSR__CTRL__LOOP_bm | (on ? SONG_CSR__CTRL__PLAY_bm : 0u);
}

// the channels whose key is on, bit 0 channel 0
static inline uint32_t song_keys(void) {
  return (SONG(status) & SONG_CSR__STATUS__KEYS_bm) >> SONG_CSR__STATUS__KEYS_bp;
}

#endif  // SONG_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
