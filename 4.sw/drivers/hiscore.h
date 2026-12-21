// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The best 5 scores, in the SPI flash, so they outlive the power.
//
// Flash is erased by the 4 KB sector and wears out, so a record is not
// written over: each new one goes into the next of 256 slots of 32 bytes, in
// two sectors, round and round. The highest number is the newest. A sector is
// erased when its first slot is next; the newest record is then in the other
// one, so a power cut at any moment loses at most the new score.
//==========================================================================

#ifndef HISCORE_H
#define HISCORE_H

#include "flash.h"

#define HI_N     5
#define HI_AT    0x7fc000u  // two sectors near the end of the flash
#define HI_SLOTS 256u       // 2 x 4096 / 32

typedef struct {
  uint32_t number;  // 1, 2, ...; erased: ffffffff
  uint32_t score[HI_N];
  uint32_t spare;
  uint32_t check;  // the sum of the words before, inverted
} hiscore_t;

static hiscore_t hi;       // the newest record
static uint32_t  hi_slot;  // where the next one goes

static uint32_t hi_check(const hiscore_t *h) {
  const uint32_t *w = (const uint32_t *)h;
  uint32_t        s = 0;
  for (int i = 0; i < 7; i++) {
    s += w[i];
  }
  return ~s;
}

// the newest good record of the flash; none: all scores 0
static void hiscore_load(void) {
  hiscore_t h;
  for (uint32_t i = 0; i < HI_SLOTS; i++) {
    flash_read(HI_AT + i * sizeof(h), (uint8_t *)&h, sizeof(h));
    if (h.check == hi_check(&h) && h.number > hi.number) {
      hi      = h;
      hi_slot = (i + 1u) % HI_SLOTS;
    }
  }
}

// a game's score into the table and the flash; its place 0 to 4, -1: none
static int hiscore_add(uint32_t score) {
  int at = 0;
  while (at < HI_N && score <= hi.score[at]) {
    at++;
  }
  if (at == HI_N) {
    return -1;
  }
  for (int i = HI_N - 1; i > at; i--) {
    hi.score[i] = hi.score[i - 1];
  }
  hi.score[at] = score;
  hi.number++;
  hi.check    = hi_check(&hi);
  uint32_t to = HI_AT + hi_slot * sizeof(hi);
  int      rc = (to % FLASH_SECTOR == 0) ? flash_erase_sector(to) : 0;
  rc |= flash_program(to, (const uint8_t *)&hi, sizeof(hi));
  hi_slot = (hi_slot + 1u) % HI_SLOTS;
  uart_puts(rc ? "tetris: the flash took no score\n" : "tetris: high score saved\n");
  return at;
}

#endif  // HISCORE_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
