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
//   - the inputs: the console, the rocker or the DS2 gamepad, the volume
//     buttons; each action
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
  tetris_init();         // the screen, the sound, the title
  frame_t0 = cycles();   // the gamepad may poll before the first frame
  for (;;) {
    frame_poll();        // a new frame: draw, then the game's step
    console_poll();      // each key an action
    buttons_poll();      // S1, S2: the volume
    pad_poll();          // the rocker; the DS2 every 4 ms, not near the blanking
    sound_feed();        // samples into the I2S FIFO while it has room
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
