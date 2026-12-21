// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, part 4: the effects' numbers. Delays in samples at 24 107 Hz.
//==========================================================================

package lab_18_4_pkg;

  typedef logic signed [15:0] sample_t;

  // S1's order
  typedef enum logic [1:0] {
    FX_DRY    = 2'd0,
    FX_ECHO   = 2'd1,
    FX_CHORUS = 2'd2,
    FX_REVERB = 2'd3
  } fx_t;

  //--------------------------------------
  // Echo: 300 ms, each repeat half as loud
  //--------------------------------------
  localparam int ECHO_D = 7232;

  //--------------------------------------
  // Chorus: 16 to 24 ms, there and back in 2 s
  //--------------------------------------
  localparam int CHORUS_D = 384;  // the shortest delay
  localparam logic [31:0] CHORUS_LFO = 32'd89081;  // 0.5 Hz x 2^32 / 24 107

  //--------------------------------------
  // Reverb: Schroeder's six delays, in one memory of 4096. Delay k uses
  // the entries REV_B[k] to REV_B[k] + REV_D[k]
  //--------------------------------------
  localparam int REV_N = 6;  // 0 to 3 the combs, 4 and 5 the all-passes
  localparam int REV_D[REV_N] = '{716, 894, 991, 1053, 121, 41};
  localparam int REV_B[REV_N] = '{0, 717, 1612, 2604, 3658, 3780};
  // the gains, x 32768. The combs': each falls 60 dB in 1 s; the all-passes': 0.7
  localparam logic signed [15:0] REV_G[REV_N] = '{
      16'sd26690,
      16'sd25363,
      16'sd24668,
      16'sd24233,
      16'sd22938,
      16'sd22938
  };

  function automatic sample_t clip(input logic signed [19:0] x);
    return (x > 20'sd32767) ? 16'sd32767 : (x < -20'sd32767) ? -16'sd32767 : sample_t'(x);
  endfunction

endpackage : lab_18_4_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
