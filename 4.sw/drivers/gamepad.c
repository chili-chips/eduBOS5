// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// DS2 gamepad driver: frames of bytes through csr.gamepad (gamepad.h).
// A pad wants a short pause after ATT falls and between the bytes.
//==========================================================================

#include "edusoc.h"
#include "gamepad.h"

#define GAP_US 10  // between two bytes

static uint8_t pad_xfer(uint8_t b) {
  CSR(csr.gamepad.tx) = b;
  uint32_t r;
  do {
    r = CSR(csr.gamepad.rx);
  } while (r & CSR__GAMEPAD__RX__BUSY_bm);
  delay_us(GAP_US);
  return (uint8_t)(r & CSR__GAMEPAD__RX__DATA_bm);
}

static void pad_att(int on) {
  uint32_t c            = CSR(csr.gamepad.ctrl) & ~CSR__GAMEPAD__CTRL__CS_bm;
  CSR(csr.gamepad.ctrl) = c | (on ? CSR__GAMEPAD__CTRL__CS_bm : 0);
  delay_us(on ? 20 : 50);
}

// one frame: n bytes out, n bytes in
static void pad_frame(const uint8_t *out, uint8_t *in, int n) {
  pad_att(1);
  for (int i = 0; i < n; i++) {
    in[i] = pad_xfer(out[i]);
  }
  pad_att(0);
}

void gamepad_drive(int on) {
  uint32_t c            = CSR(csr.gamepad.ctrl) & ~CSR__GAMEPAD__CTRL__DS2_bm;
  CSR(csr.gamepad.ctrl) = c | (on ? CSR__GAMEPAD__CTRL__DS2_bm : 0);
}

void gamepad_analog(void) {
  static const uint8_t enter[5]  = {0x01, 0x43, 0x00, 0x01, 0x00};  // config mode on
  static const uint8_t analog[9] = {0x01, 0x44, 0x00, 0x01, 0x03, 0x00, 0x00, 0x00, 0x00};
  static const uint8_t leave[9]  = {0x01, 0x43, 0x00, 0x00, 0x5a, 0x5a, 0x5a, 0x5a, 0x5a};
  uint8_t              in[9];
  pad_frame(enter, in, 5);
  pad_frame(analog, in, 9);  // analog, and the mode button locked
  pad_frame(leave, in, 9);
}

int gamepad_poll(gamepad_t *p) {
  static const uint8_t poll[9] = {0x01, 0x42, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00};
  uint8_t              in[9];
  pad_frame(poll, in, 9);
  p->id = 0;
  if (in[2] != 0x5a) {
    return -1;
  }
  p->id      = in[1];
  p->buttons = (uint16_t)~(in[3] | (in[4] << 8));
  p->rx = p->ry = p->lx = p->ly = 0x80;
  if (in[1] == 0x73) {
    p->rx = in[5];
    p->ry = in[6];
    p->lx = in[7];
    p->ly = in[8];
  }
  return 0;
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
