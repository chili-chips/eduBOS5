// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 15, soundbeeps: the numbers of the lab, the note table and the
//   tune.
//
//   The sample rate: eduSOC's, 108 MHz / (64 x 70) = 24 107.14 Hz, half of
//   lab 14's. The pitch: an oscillator adds step to its 32-bit phase each
//   sample, so
//
//     f = step x 24 107.14 / 2**32        step = f x 2**32 / 24 107.14
//
//   The note table holds the 12 steps of the top octave (C9 to B9); an
//   octave lower is half the step, one shift right.
//==========================================================================

package lab_15_pkg;

  import synth_pkg::*;

  localparam int BCLK_HALF = 70;    // 24 107 Hz, as eduSOC
  localparam int UNIT      = 3929;  // a beat's quarter in samples: 163 ms, the song's

  // a note: an octave (4: C4 is middle C) and a semitone (0 C ... 11 B)
  typedef struct packed {
    logic [3:0] octave;  // [7:4]
    logic [3:0] semi;    // [3:0]
  } pitch_t;

  // the top octave, C9 to B9: round(f x 2**32 / 24 107.14). f = 440 x
  // 2**((n - 69) / 12) for the MIDI note n: each semitone 2**(1/12) above
  // the one before
  function automatic logic [31:0] top_step(input logic [3:0] semi);
    logic [31:0] s;
    unique case (semi)
      4'd0:    s = 32'd1491572191;  // C9  8372.02 Hz
      4'd1:    s = 32'd1580265689;
      4'd2:    s = 32'd1674233177;  // D9
      4'd3:    s = 32'd1773788262;
      4'd4:    s = 32'd1879263201;  // E9
      4'd5:    s = 32'd1991010006;  // F9
      4'd6:    s = 32'd2109401622;
      4'd7:    s = 32'd2234833170;  // G9
      4'd8:    s = 32'd2367723265;
      4'd9:    s = 32'd2508515417;  // A9 14 080 Hz: A4 x 32
      4'd10:   s = 32'd2657679506;
      default: s = 32'd2815713354;  // B9
    endcase
    return s;
  endfunction

  // a note's step: the top octave's, one shift right an octave down
  function automatic logic [31:0] note_step(input pitch_t p);
    return top_step(p.semi) >> (4'd9 - p.octave);
  endfunction

  //--------------------------------------
  // The sound: S1 the waveform, S2 the envelope
  //--------------------------------------
  // S2: 0 a pluck (fast up, dies away), 1 an organ (held while the key is
  // down). Rates on the envelope's scale, ENV_MAX = 2**22 a full swing
  function automatic env_cfg_t patch(input logic organ);
    env_cfg_t c;
    c = '0;
    if (organ == 1'b0) begin
      c.attack_step   = 16'd58254;  // 3 ms up
      c.decay_step    = 16'd435;  // 400 ms down to 0
      c.sustain_level = 8'd0;
      c.release_step  = 16'd5800;  // 30 ms
    end
    else begin
      c.attack_step   = 16'd17399;  // 10 ms up
      c.decay_step    = 16'd2000;
      c.sustain_level = 8'd255;  // held at full
      c.release_step  = 16'd3480;  // 50 ms
    end
    return c;
  endfunction

  localparam logic [7:0] MELODY_LEVEL = 8'd160;  // voice 0, the tune
  localparam logic [7:0] CHORD_LEVEL  = 8'd96;   // voices 1 to 3: 3 x 96 + 160 > 256: it clips
  localparam logic [7:0] PULSE_WIDTH  = 8'd64;   // a quarter of the period high

  //--------------------------------------
  // The tune: the first line of "Sto cu, majko" (lab 08's first song),
  // then four chords under it. A step: a voice plays a note, its key down
  // for `hold` units; the next step `after` units later (0: at once, a
  // chord). A rest plays nothing
  //--------------------------------------
  typedef struct packed {
    logic       rest;   // [18]
    logic [1:0] voice;  // [17:16]
    pitch_t     pitch;  // [15:8]
    logic [3:0] hold;   // [7:4]
    logic [3:0] after;  // [3:0]
  } tune_step_t;

  localparam int TUNE_LEN = 28;

  function automatic tune_step_t tune(input logic [4:0] i);
    tune_step_t t;
    unique case (i)
      // E4 E4 A4 A4 G4 F4 E4 G4 F4 E4 E4, voice 0
      5'd0:    t = '{1'b0, 2'd0, '{4'd4, 4'd4}, 4'd4, 4'd4};
      5'd1:    t = '{1'b0, 2'd0, '{4'd4, 4'd4}, 4'd2, 4'd2};
      5'd2:    t = '{1'b0, 2'd0, '{4'd4, 4'd9}, 4'd2, 4'd2};
      5'd3:    t = '{1'b0, 2'd0, '{4'd4, 4'd9}, 4'd1, 4'd1};
      5'd4:    t = '{1'b0, 2'd0, '{4'd4, 4'd7}, 4'd1, 4'd1};
      5'd5:    t = '{1'b0, 2'd0, '{4'd4, 4'd5}, 4'd2, 4'd2};
      5'd6:    t = '{1'b0, 2'd0, '{4'd4, 4'd4}, 4'd2, 4'd2};
      5'd7:    t = '{1'b0, 2'd0, '{4'd4, 4'd7}, 4'd1, 4'd1};
      5'd8:    t = '{1'b0, 2'd0, '{4'd4, 4'd5}, 4'd1, 4'd1};
      5'd9:    t = '{1'b0, 2'd0, '{4'd4, 4'd4}, 4'd2, 4'd2};
      5'd10:   t = '{1'b0, 2'd0, '{4'd4, 4'd4}, 4'd2, 4'd2};
      // A minor: A3 C4 E4 under A4
      5'd11:   t = '{1'b0, 2'd1, '{4'd3, 4'd9}, 4'd4, 4'd0};
      5'd12:   t = '{1'b0, 2'd2, '{4'd4, 4'd0}, 4'd4, 4'd0};
      5'd13:   t = '{1'b0, 2'd3, '{4'd4, 4'd4}, 4'd4, 4'd0};
      5'd14:   t = '{1'b0, 2'd0, '{4'd4, 4'd9}, 4'd4, 4'd4};
      // D minor: D4 F4 A4 under D5
      5'd15:   t = '{1'b0, 2'd1, '{4'd4, 4'd2}, 4'd4, 4'd0};
      5'd16:   t = '{1'b0, 2'd2, '{4'd4, 4'd5}, 4'd4, 4'd0};
      5'd17:   t = '{1'b0, 2'd3, '{4'd4, 4'd9}, 4'd4, 4'd0};
      5'd18:   t = '{1'b0, 2'd0, '{4'd5, 4'd2}, 4'd4, 4'd4};
      // E major: E3 G#3 B3 under E4
      5'd19:   t = '{1'b0, 2'd1, '{4'd3, 4'd4}, 4'd4, 4'd0};
      5'd20:   t = '{1'b0, 2'd2, '{4'd3, 4'd8}, 4'd4, 4'd0};
      5'd21:   t = '{1'b0, 2'd3, '{4'd3, 4'd11}, 4'd4, 4'd0};
      5'd22:   t = '{1'b0, 2'd0, '{4'd4, 4'd4}, 4'd4, 4'd4};
      // A minor again, A4 on top
      5'd23:   t = '{1'b0, 2'd1, '{4'd3, 4'd9}, 4'd4, 4'd0};
      5'd24:   t = '{1'b0, 2'd2, '{4'd4, 4'd0}, 4'd4, 4'd0};
      5'd25:   t = '{1'b0, 2'd3, '{4'd4, 4'd4}, 4'd4, 4'd0};
      5'd26:   t = '{1'b0, 2'd0, '{4'd4, 4'd9}, 4'd4, 4'd4};
      // a rest, then again
      default: t = '{1'b1, 2'd0, '{4'd0, 4'd0}, 4'd0, 4'd4};
    endcase
    return t;
  endfunction

endpackage : lab_15_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 15: soundbeeps
// -----------------------------------------------------------------------------
