// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// CPU123 lab 12: the fake frame buffer's driver (ffb.h). Plain C on the
// HAL: it does not know whether a CPU or VProc runs it.

#include "ffb.h"

#include "hal.h"

static uint32_t map_addr(int row, int col) {
  return FFB_BASE + 4u * (((uint32_t)row << 6) | (uint32_t)col);  // {row, col}: 5 + 6 bits
}

static uint32_t cs_addr(int id, int px, int py) {
  return FFB_BASE +
         4u * (0x4000u | ((uint32_t)id << 10) | ((uint32_t)py << 5) | (uint32_t)px);
}

void ffb_set_tile(int row, int col, int id) {
  reg_wr(map_addr(row, col), (uint32_t)id);
}

int ffb_get_tile(int row, int col) {
  return (int)(reg_rd(map_addr(row, col)) & (FFB_CHARS - 1));
}

void ffb_set_pixel(int id, int px, int py, uint32_t rgb444) {
  reg_wr(cs_addr(id, px, py), rgb444 & 0xfffu);
}

uint32_t ffb_get_pixel(int id, int px, int py) {
  return reg_rd(cs_addr(id, px, py)) & 0xfffu;
}

int ffb_in_vblank(void) {
  return (int)(reg_rd(FFB_STATUS) & 1u);
}

void ffb_wait_vblank(void) {
  while (ffb_in_vblank()) {  // in a blanking now: wait for its end
  }
  while (!ffb_in_vblank()) {  // then for the next one
  }
}
