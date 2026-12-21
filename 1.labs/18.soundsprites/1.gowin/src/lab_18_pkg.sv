// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 18, soundsprites: the numbers of the lab, its scenes and the tune.
//
//   The sample rate: eduSOC's, 108 MHz / (64 x 70) = 24 107.14 Hz, as
//   labs 15 to 17. The string's root is 24 107.14 / 55 = 438.31 Hz
//   (sounds_pkg): a note's step is its frequency over the root's.
//==========================================================================

package lab_18_pkg;

  import synth_pkg::*;
  import wavetable_pkg::*;
  import sounds_pkg::*;

  localparam int BCLK_HALF = 70;             // 24 107 Hz, as eduSOC
  localparam int UNIT      = 3929;           // a beat's quarter in samples: 163 ms, the song's
  localparam int WT_VOICES = 8;              // the wave table's voices
  localparam int DRUM_V    = WT_VOICES - 1;  // the drum's voice

  //--------------------------------------
  // The scenes, in S1's order
  //--------------------------------------
  typedef enum logic [1:0] {
    SC_TUNE   = 2'd0,  // the tune on the string, a drum with each note
    SC_CHORD  = 2'd1,  // each note a major chord: 3 voices, and the drum
    SC_HIGH   = 2'd2,  // two octaves up: the step near 4, aliasing
    SC_STAIRS = 2'd3   // two octaves down, no line between samples: stairs
  } scene_t;

  localparam logic [ 7:0] LEVEL_MELODY = 8'd180;
  localparam logic [ 7:0] LEVEL_CHORD  = 8'd100;  // 3 of them, with room
  localparam logic [ 7:0] LEVEL_DRUM   = 8'd200;
  localparam logic [15:0] RELEASE      = 16'd48;  // 65535 to 0 in 1365 samples: 57 ms

  //--------------------------------------
  // The tune: the first line of "Sto cu, majko" (lab 08's first song), as
  // in labs 16 and 17. A step: a note, its key down for `hold` units, the
  // next step `after` units later. A rest plays nothing
  //--------------------------------------
  typedef struct packed {
    logic       rest;   // [16]
    pitch_t     pitch;  // [15:8]
    logic [3:0] hold;   // [7:4]
    logic [3:0] after;  // [3:0]
  } tune_step_t;

  localparam int TUNE_LEN = 12;
  localparam int TUNE_W   = $clog2(TUNE_LEN);

  // E4 E4 A4 A4 G4 F4 E4 G4 F4 E4 E4, then a rest
  function automatic tune_step_t tune(input logic [TUNE_W-1:0] i);
    tune_step_t t;
    unique case (i)
      4'd0:    t = '{1'b0, '{4'd4, 4'd4}, 4'd4, 4'd4};
      4'd1:    t = '{1'b0, '{4'd4, 4'd4}, 4'd2, 4'd2};
      4'd2:    t = '{1'b0, '{4'd4, 4'd9}, 4'd2, 4'd2};
      4'd3:    t = '{1'b0, '{4'd4, 4'd9}, 4'd1, 4'd1};
      4'd4:    t = '{1'b0, '{4'd4, 4'd7}, 4'd1, 4'd1};
      4'd5:    t = '{1'b0, '{4'd4, 4'd5}, 4'd2, 4'd2};
      4'd6:    t = '{1'b0, '{4'd4, 4'd4}, 4'd2, 4'd2};
      4'd7:    t = '{1'b0, '{4'd4, 4'd7}, 4'd1, 4'd1};
      4'd8:    t = '{1'b0, '{4'd4, 4'd5}, 4'd1, 4'd1};
      4'd9:    t = '{1'b0, '{4'd4, 4'd4}, 4'd2, 4'd2};
      4'd10:   t = '{1'b0, '{4'd4, 4'd4}, 4'd2, 4'd2};
      default: t = '{1'b1, '{4'd0, 4'd0}, 4'd0, 4'd4};  // a rest, then again
    endcase
    return t;
  endfunction

  localparam wt_note_t DRUM_NOTE = '{
      sound   : DRUM,
      step    : STEP_1,
      level   : LEVEL_DRUM,
      rel_step : RELEASE,
      nearest : 1'b0
  };

endpackage : lab_18_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
