// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 17, soundmath-plus: the numbers of the lab, its presets (which
//   partials, how loud, how they die) and the tune.
//
//   The sample rate: eduSOC's, 108 MHz / (64 x 70) = 24 107.14 Hz, as labs
//   15 and 16. The note table is synth_pkg's (note_step).
//==========================================================================

package lab_17_pkg;

  import synth_pkg::*;

  localparam int BCLK_HALF = 70;    // 24 107 Hz, as eduSOC
  localparam int UNIT      = 3929;  // a beat's quarter in samples: 163 ms, the song's

  //--------------------------------------
  // The presets, in S1's order
  //--------------------------------------
  typedef enum logic [3:0] {
    PRE_JAZZ     = 4'd0,  // drawbars 88 8000 000: Jimmy Smith's
    PRE_FULL     = 4'd1,  // drawbars 88 8888 888: all nine
    PRE_HOLLOW   = 4'd2,  // drawbars 00 8080 800: odd harmonics, a clarinet
    PRE_SQUARE   = 4'd3,  // a square from its odd harmonics, 1/3, 1/5 ... 1/15
    PRE_SQUARE15 = 4'd4,  // lab 15's square, from the phase: to compare
    PRE_SAW      = 4'd5,  // a saw from 16 harmonics, 1/2, 1/3 ... 1/16
    PRE_SAW15    = 4'd6,  // lab 15's saw, from the phase
    PRE_PLUCK    = 4'd7,  // 8 harmonics, the high ones die first: a plucked string
    PRE_BELL     = 4'd8   // Risset's bell: 11 partials, not whole multiples
  } preset_t;

  localparam int PRESETS = 9;

  //--------------------------------------
  // Hammond's nine drawbars, by their pipe length in feet: 8' is the
  // note, 16' an octave below, 4' an octave above. Each pulls a partial
  // in from level 0 (off) to 8 (loudest)
  //--------------------------------------
  localparam int BARS    = 9;

  // drawbar b's ratio x 1024: 16', 5 1/3', 8', 4', 2 2/3', 2', 1 3/5', 1 1/3', 1'
  function automatic logic [15:0] bar_ratio(input logic [3:0] b);
    logic [15:0] r;
    unique case (b)
      4'd0:    r = 16'd512;  // 16'     1/2: the sub-octave
      4'd1:    r = 16'd1536;  // 5 1/3'  3/2: a fifth above the note
      4'd2:    r = 16'd1024;  // 8'      1:   the note
      4'd3:    r = 16'd2048;  // 4'      2
      4'd4:    r = 16'd3072;  // 2 2/3'  3
      4'd5:    r = 16'd4096;  // 2'      4
      4'd6:    r = 16'd5120;  // 1 3/5'  5
      4'd7:    r = 16'd6144;  // 1 1/3'  6
      default: r = 16'd8192;  // 1'      8
    endcase
    return r;
  endfunction

  // a registration: 9 levels, 16' first, as organists write it ("88 8000 000")
  typedef logic [BARS-1:0][3:0] bars_t;

  localparam bars_t BARS_JAZZ = 36'h888000000;
  localparam bars_t BARS_FULL = 36'h888888888;
  localparam bars_t BARS_HOLLOW = 36'h008080800;
  localparam int BAR_GAIN = 3;  // a level's gain: 8 is 24; all nine at 8, 216 of 255

  //--------------------------------------
  // The envelopes, a change a sample on the scale of 2**22
  //--------------------------------------
  // an organ: 5 ms up, held while the key is down, 10 ms down
  localparam part_env_t ENV_ORGAN = '{
      attack_step: 16'd34952,
      decay_step: 16'd0,
      sustain_level: 8'd255,
      release_step: 16'd17403
  };

  // struck: up at once, then down to 0 in 2**22 / decay samples, key or not
  function automatic part_env_t env_struck(input logic [15:0] decay);
    return
    '{attack_step: 16'd65535, decay_step: decay, sustain_level: 8'd0, release_step: decay}
    ;
  endfunction

  // S2, Hammond's percussion: the 2 2/3' partial struck with each note,
  // gone in 250 ms
  localparam part_t        PERC_PART  = part_t'(PARTIALS - 1);
  localparam logic  [15:0] PERC_DECAY = 16'd696;

  //--------------------------------------
  // Risset's bell (J.-C. Risset, "An Introductory Catalogue of Computer
  // Synthesized Sounds", Bell Labs, 1969; as tabulated in C. Dodge and
  // T. A. Jerse, "Computer Music", 1985). Each partial: its ratio, a
  // detune in Hz (two pairs beat), its loudness, its length (of the
  // bell's 2 s). The high ones die first. Gains: the loudness x 16.5
  //--------------------------------------
  localparam int           BELL_N     = 11;

  typedef struct packed {
    logic [15:0]        ratio;   // [55:40] x 1024
    logic signed [15:0] detune;  // [39:24] x 256 steps: 1 Hz is 696
    logic [7:0]         gain;    // [23:16]
    logic [15:0]        decay;   // [15:0] 2**22 / (length x 2 s x 24 107)
  } bell_partial_t;

  function automatic bell_partial_t bell(input logic [3:0] k);
    bell_partial_t b;
    unique case (k)
      4'd0:    b = '{16'd573, 16'sd0, 8'd17, 16'd87};  // 0.56,         1,    1
      4'd1:    b = '{16'd573, 16'sd696, 8'd11, 16'd97};  // 0.56 + 1 Hz,  0.67, 0.9
      4'd2:    b = '{16'd942, 16'sd0, 8'd17, 16'd134};  // 0.92,         1,    0.65
      4'd3:    b = '{16'd942, 16'sd1183, 8'd30, 16'd158};  // 0.92 + 1.7 Hz, 1.8, 0.55
      4'd4:    b = '{16'd1219, 16'sd0, 8'd44, 16'd268};  // 1.19,         2.67, 0.325
      4'd5:    b = '{16'd1741, 16'sd0, 8'd28, 16'd249};  // 1.7,          1.67, 0.35
      4'd6:    b = '{16'd2048, 16'sd0, 8'd24, 16'd348};  // 2,            1.46, 0.25
      4'd7:    b = '{16'd2806, 16'sd0, 8'd22, 16'd435};  // 2.74,         1.33, 0.2
      4'd8:    b = '{16'd3072, 16'sd0, 8'd22, 16'd580};  // 3,            1.33, 0.15
      4'd9:    b = '{16'd3850, 16'sd0, 8'd17, 16'd870};  // 3.76,         1,    0.1
      default: b = '{16'd4168, 16'sd0, 8'd22, 16'd1160};  // 4.07,         1.33, 0.075
    endcase
    return b;
  endfunction

  //--------------------------------------
  // A preset's partials: what partial p plays (gain 0: silent)
  //--------------------------------------
  // harmonic k of the note, a sine
  function automatic partial_cfg_t harmonic(
      input int              k,
      input logic      [7:0] gain,
      input part_env_t       env
  );
    partial_cfg_t c;
    c       = '0;
    c.wave  = WAVE_SINE;
    c.ratio = 16'(k * 1024);
    c.gain  = gain;
    c.env   = env;
    return c;
  endfunction

  // gain g / k, rounded: the loudness of harmonic k in a square or a saw
  function automatic logic [7:0] over_k(input int g, input int k);
    return 8'((2 * g + k) / (2 * k));
  endfunction

  // S2's percussion, on the last partial
  localparam partial_cfg_t PERC_CFG = harmonic(3, 8'(BAR_GAIN * 8), env_struck(PERC_DECAY));

  // what partial p plays (the player's ROM holds it for each preset and p)
  function automatic partial_cfg_t voicing(input preset_t pre, input logic perc, input part_t p);
    partial_cfg_t  c;
    bars_t         bars;
    bell_partial_t b;
    int            k;
    c    = harmonic(1, 8'd0, ENV_ORGAN);  // silent
    k    = int'(p) + 1;  // the harmonic, for the presets made of harmonics
    bars = (pre == PRE_FULL) ? BARS_FULL : (pre == PRE_HOLLOW) ? BARS_HOLLOW : BARS_JAZZ;
    unique case (pre)
      PRE_JAZZ, PRE_FULL, PRE_HOLLOW: begin
        if (int'(p) < BARS) begin
          c       = harmonic(1, 8'(BAR_GAIN * int'(bars[BARS-1-int'(p)])), ENV_ORGAN);
          c.ratio = bar_ratio(4'(p));
        end
      end
      PRE_SQUARE: begin  // odd harmonics 1 to 15: 160 / k
        if (int'(p) < 8) begin
          c = harmonic(2 * int'(p) + 1, over_k(160, 2 * int'(p) + 1), ENV_ORGAN);
        end
      end
      PRE_SQUARE15: begin  // the same first harmonic: 4 / pi x 126 = 160
        if (p == '0) begin
          c      = harmonic(1, 8'd126, ENV_ORGAN);
          c.wave = WAVE_SQUARE;
        end
      end
      PRE_SAW: begin  // harmonics 1 to 16: 100 / k
        if (int'(p) < 16) begin
          c = harmonic(k, over_k(100, k), ENV_ORGAN);
        end
      end
      PRE_SAW15: begin  // the same first harmonic: 2 / pi x 157 = 100
        if (p == '0) begin
          c      = harmonic(1, 8'd157, ENV_ORGAN);
          c.wave = WAVE_SAW;
        end
      end
      PRE_PLUCK: begin  // harmonics 1 to 8: 120 / k, gone in 1.5 s / k
        if (int'(p) < 8) begin
          c = harmonic(k, over_k(120, k), env_struck(16'(116 * k)));
        end
      end
      default: begin  // PRE_BELL
        if (int'(p) < BELL_N) begin
          b        = bell(4'(p));
          c        = harmonic(1, b.gain, env_struck(b.decay));
          c.ratio  = b.ratio;
          c.detune = b.detune;
        end
      end
    endcase
    if ((perc == 1'b1) && (p == PERC_PART)) begin
      c = PERC_CFG;
    end
    return c;
  endfunction

  //--------------------------------------
  // The tune: the first line of "Sto cu, majko" (lab 08's first song), as
  // in lab 16. A step: a note, its key down for `hold` units, the next
  // step `after` units later. A rest plays nothing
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

endpackage : lab_17_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 17: soundmath-plus
// -----------------------------------------------------------------------------
