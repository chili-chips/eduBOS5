// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// DS2 (PlayStation 2) gamepad, through csr.gamepad: an SPI master in mode
// 3, least significant bit first, about 250 kHz. The DS2 protocol is here,
// in the firmware: a frame is ATT low, then bytes both ways:
//   out 01 42 00 00 00 ...      in  ff ID 5a b1 b2 [rx ry lx ly]
//   ID 0x41: digital, 2 bytes of buttons; 0x73: analog, also 4 sticks
// The buttons are active low: a 0 bit is a pressed button.
//==========================================================================

#ifndef GAMEPAD_H
#define GAMEPAD_H

#include <stdint.h>

typedef struct {
  uint8_t  id;       // 0x41 digital, 0x73 analog; 0: no pad answered
  uint16_t buttons;  // 1: pressed. Bit: GAMEPAD_*
  uint8_t  rx, ry;   // right stick: 0 left/up, 0x80 centre, 0xff right/down
  uint8_t  lx, ly;   // left stick
} gamepad_t;

// the button bits (the DS2's order, inverted: 1 is pressed)
#define GAMEPAD_SELECT   (1u << 0)
#define GAMEPAD_L3       (1u << 1)
#define GAMEPAD_R3       (1u << 2)
#define GAMEPAD_START    (1u << 3)
#define GAMEPAD_UP       (1u << 4)
#define GAMEPAD_RIGHT    (1u << 5)
#define GAMEPAD_DOWN     (1u << 6)
#define GAMEPAD_LEFT     (1u << 7)
#define GAMEPAD_L2       (1u << 8)
#define GAMEPAD_R2       (1u << 9)
#define GAMEPAD_L1       (1u << 10)
#define GAMEPAD_R1       (1u << 11)
#define GAMEPAD_TRIANGLE (1u << 12)
#define GAMEPAD_CIRCLE   (1u << 13)
#define GAMEPAD_CROSS    (1u << 14)
#define GAMEPAD_SQUARE   (1u << 15)

// 1: the DS2 gets pins 17-20 (CLK, ATT, CMD driven); 0, the reset: they
// are inputs, for the 5-way rocker module (csr.gamepad.rocker). Never 1
// with a rocker plugged in: a pressed key would short a driven pin
void gamepad_drive(int on);

// put the pad in analog mode, and lock it there (the sticks report)
void gamepad_analog(void);

// read the pad; 0: ok, -1: no pad (its ID did not come)
int gamepad_poll(gamepad_t *p);

#endif  // GAMEPAD_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
