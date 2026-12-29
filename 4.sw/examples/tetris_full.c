// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// TetriSaraj, the full game (1.labs/21.TetriSaraj-Full): lab 8's game with
// everything the labs built since. The game: tetris_game.h. Its sound:
// tetris_full.h, songs played by the sequencer in hardware, effects by DMA.
// Its look: tetris_full_look.h, sprites over the cells. Its high scores:
// drivers/hiscore.h, in the flash.
//
// The superloop of tetris.c. The mark POST_FRAME at port 80 tells the bench
// that a frame's work is done.
//
// Lab 21's bitstream (HDMI), then make load APP=tetris_full (in 6.build).
//==========================================================================

#define TETRIS_SOUND "tetris_full.h"
#define TETRIS_LOOK  "tetris_full_look.h"

#include "edusoc.h"
#include "audio.h"
#include "gamepad.h"
#include "video.h"
#include "tetris_game.h"

// an input's action: at once
static void input(int a) {
  act(a);
}

// each byte from the console, but not near the blanking, as the gamepad.
// A drop's work and its log would hold back the frame's sprite writes.
// Meanwhile the Rx FIFO keeps the keys: 64 bytes
static int console_quiet(void) {
  return cycles() - frame_t0 <= PAD_QUIET_MS * 1000u * CLK_MHZ;
}

static void console_poll(void) {
  int c;
  while (console_quiet() && (c = uart_getc()) >= 0) {
    console_key(c);
  }
}

int main(void) {
  tetris_init();        // the card and its files, the screen, the title
  frame_t0 = cycles();  // the gamepad may poll before the first frame
  for (;;) {
    uint32_t f = frame;
    frame_poll();  // a new frame: draw, then the game's step
    if (frame != f) {
      outb(0x80, POST_FRAME);
    }
    console_poll();  // each key an action, not near the blanking
    buttons_poll();  // S1, S2: the volume
    pad_poll();      // the rocker; the DS2 every 4 ms, not near the blanking
    sound_feed();    // an effect's end, the volume, the pause
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
