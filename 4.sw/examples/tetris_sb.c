// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// TetriSaraj with a Sound Blaster (1.labs/19.soundblaster/LAB_9---TetriSaraj):
// lab 8's game, on bare metal, with lab 19's card. The game: tetris_game.h;
// its sound: tetris_sb.h. The music is FM on the OPL3, the effects are
// recordings the DSP plays by DMA, the CT1345 mixes them.
//
// The superloop of tetris.c; the sound needs no samples from the CPU, only
// a few register writes a note. The mark POST_FRAME at port 80 tells the
// bench that a frame's work is done.
//
// Lab 19 part 8's bitstream, then make load APP=tetris_sb (in 6.build).
//==========================================================================

#define TETRIS_SOUND "tetris_sb.h"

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
  tetris_init();          // the card and its files, the screen, the title
  frame_t0 = cycles();    // the gamepad may poll before the first frame
  for (;;) {
    uint32_t f = frame;
    frame_poll();         // a new frame: draw, then the game's step
    if (frame != f) {
      outb(0x80, POST_FRAME);
    }
    console_poll();       // each key an action
    buttons_poll();       // S1, S2: an action when released
    pad_poll();           // the DS2, every 4 ms, not near the blanking
    sound_feed();         // the notes due, the effect's end
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
