// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// TetriSaraj on bare metal (1.labs/08.TetriSaraj-Bare): the game of
// openXC7-TetriSaraj, ported to eduSOC. The game itself: tetris_game.h.
//
// A superloop, no interrupts:
//   - a new frame (csr.video.frame): draw the blocks that changed, while
//     the screen is in its vertical blank; then the frame's game step
//   - the inputs: the console, the buttons, the DS2 gamepad; each action
//     at once
//   - the sound: samples into the I2S FIFO while it has room: the effects,
//     and a traditional melody under them, picked by each game's seed
//
// make load APP=tetris (in 6.build).
//==========================================================================

#include "edusoc.h"
#include "audio.h"
#include "gamepad.h"
#include "video.h"
#include "tetris_game.h"

// an input's action: at once
static void input(int a) {
  act(a);
}

// each byte from the console
static void console_poll(void) {
  int c;
  while ((c = uart_getc()) >= 0) {
    console_key(c);
  }
}

int main(void) {
  tetris_init();

  uint32_t frame = CSR(csr.video.frame), frame_t0 = cycles();
  for (;;) {
    uint32_t f = CSR(csr.video.frame);
    if (f != frame) {  // the vertical blank has begun: draw first, then play
      frame    = f;
      frame_t0 = cycles();
      frame_new();
    }
    console_poll();
    buttons_poll();
    pad_poll(frame_t0);
    sound_feed();
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
