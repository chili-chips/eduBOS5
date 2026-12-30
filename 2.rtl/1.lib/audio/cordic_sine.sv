// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The sine by CORDIC (Volder, 1959): no table and no multiplier, only
//   shifts and adds (lab 15).
//
//   Start with the vector (X0, 0) and turn it, step i by an angle of
//   atan(2**-i), left or right, whichever brings the angle left to turn
//   (z) closer to 0. A turn by atan(2**-i) is a shift and an add:
//
//     x' = x -+ (y >>> i)     y' = y +- (x >>> i)     z' = z -+ atan(2**-i)
//
//   Each step stretches the vector a little (1.6468 over 16 steps); X0 is
//   1 / 1.6468 of full scale, so it ends at full length, and y is the sine.
//   The steps reach +-99.9 degrees: the angle is first folded into the
//   right half of the circle, where sin(180 - a) = sin(a).
//
//   Pipelined, a step a stage: a new phase every clock, its sine
//   CORDIC_LAT (18) clocks later. All 16 steps are built side by side;
//   cordic_sine_rolled builds one and uses it 16 times: the same sines,
//   one every 17 clocks, for a ninth of the registers and under half the
//   logic.
//==========================================================================

module cordic_sine
  import synth_pkg::*;
(
    input  logic               clk,
    input  logic        [19:0] phase,  // a turn is 2**20: the oscillator's top 20 bits
    output logic signed [15:0] sine    // Q15
);

  logic signed [CORDIC_W-1:0] x[  CORDIC_N];
  logic signed [CORDIC_W-1:0] y[CORDIC_N+1];
  logic signed [ ANGLE_W-1:0] z[  CORDIC_N];  // the angle still to turn

  always_ff @(posedge clk) begin : _pipe
    // stage 0: the angle folded into -90 to +90 degrees (synth_pkg)
    x[0] <= CORDIC_W'(CORDIC_X0);
    y[0] <= '0;
    z[0] <= cordic_fold(phase);

    // stages 1 to CORDIC_N: turn by atan(2**-i), towards z = 0
    for (int i = 0; i < CORDIC_N; i++) begin
      // (the last step needs only y: x and z end there)
      if (z[i] >= 0) begin
        y[i+1] <= y[i] + (x[i] >>> i);
        if (i < CORDIC_N - 1) begin
          x[i+1] <= x[i] - (y[i] >>> i);
          z[i+1] <= z[i] - cordic_atan(i);
        end
      end
      else begin
        y[i+1] <= y[i] - (x[i] >>> i);
        if (i < CORDIC_N - 1) begin
          x[i+1] <= x[i] + (y[i] >>> i);
          z[i+1] <= z[i] + cordic_atan(i);
        end
      end
    end

    // the last stage: back to Q15, kept within +-32767
    sine <= cordic_out(y[CORDIC_N]);
  end : _pipe

endmodule : cordic_sine

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
