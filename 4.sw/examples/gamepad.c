// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example: a DS2 gamepad. Put it in analog mode, then poll it 60 times a
// second and print the buttons and the sticks whenever they change.
//
// The pad's port uses the pins of LED2-LED5 (17-20): those LEDs flicker
// with its traffic. make load APP=gamepad (in 6.build).
//==========================================================================

#include "edusoc.h"
#include "gamepad.h"

static const char *const names[16] = {"SELECT",   "L3",     "R3",    "START", "UP", "RIGHT",
                                      "DOWN",     "LEFT",   "L2",    "R2",    "L1", "R1",
                                      "TRIANGLE", "CIRCLE", "CROSS", "SQUARE"};

static void print_pad(const gamepad_t *p) {
  uart_puts("buttons:");
  for (int i = 0; i < 16; i++) {
    if (p->buttons & (1u << i)) {
      uart_putc(' ');
      uart_puts(names[i]);
    }
  }
  uart_puts("; left ");
  uart_puthex8(p->lx);
  uart_putc(',');
  uart_puthex8(p->ly);
  uart_puts(" right ");
  uart_puthex8(p->rx);
  uart_putc(',');
  uart_puthex8(p->ry);
  uart_puts("\n");
}

int main(void) {
  gamepad_t pad, last = {0, 0, 0, 0, 0, 0};

  uart_puts("\ngamepad: DS2 on pins 17-20\n");
  gamepad_drive(1);  // the pins to the DS2
  gamepad_analog();
  for (;;) {
    if (gamepad_poll(&pad)) {
      if (last.id != 0) {
        uart_puts("gamepad: none\n");
      }
    }
    else {
      if (pad.id != last.id) {
        uart_puts(pad.id == 0x73 ? "gamepad: analog\n" : "gamepad: digital\n");
      }
      if (pad.id != last.id || pad.buttons != last.buttons || pad.lx != last.lx ||
          pad.ly != last.ly || pad.rx != last.rx || pad.ry != last.ry) {
        print_pad(&pad);
      }
    }
    last = pad;
    delay_us(16667);  // 60 times a second
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
