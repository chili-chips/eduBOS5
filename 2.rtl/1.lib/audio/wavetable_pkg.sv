// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The wave table's numbers and types (lab 18, soundsprites): where a
//   recording sits in memory, and what a note tells a voice.
//
//   The numbers, all fixed point:
//    - a sample's address: 22 bits, 4M samples, the SDRAM's 8 MB
//    - the position in a recording: an address and a fraction, 1024ths
//    - the step: 3 bits and 10 of fraction. 1.0 (1024) plays the
//      recording as made, 2.0 an octave up, 0.5 an octave down; at most
//      7.999, almost three octaves up
//    - the gain: 16 bits, 65535 is 1.0
//==========================================================================

package wavetable_pkg;

  localparam int SAW    = 22;  // a sample's address
  localparam int FRAC_W = 10;  // the fraction of a position: 1024ths
  localparam int STEP_W = 13;  // the step: 3.10
  localparam int GAIN_W = 16;

  typedef logic [SAW-1:0] saddr_t;

  typedef logic [SAW-2:0] waddr_t;  // a word's address: two samples

  typedef logic [STEP_W-1:0] wstep_t;

  localparam wstep_t STEP_1 = wstep_t'(1 << FRAC_W);  // 1.0: as recorded

  // a recording: where it starts and ends, and its loop
  typedef struct packed {
    saddr_t start;       // [88:67] the first sample
    saddr_t loop_start;  // [66:45] the loop: from here
    saddr_t loop_end;    // [44:23] ... to just before here
    saddr_t stop;        // [22:1] one past the last sample
    logic   loop;        // [0]    1: loop until the voice is silent
  } sound_t;

  // a note: a recording, how fast and how loud
  typedef struct packed {
    sound_t      sound;     // [126:38]
    wstep_t      step;      // [37:25] samples a sample: 1.0 is 1024
    logic [7:0]  level;     // [24:17] 0 to 255 (1.0)
    logic [15:0] rel_step;  // [16:1]  the gain's fall a sample, once the key is up
    logic        nearest;   // [0]     1: no line between samples: the stairs
  } wt_note_t;

endpackage : wavetable_pkg

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
