// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CORDIC, the whole of it (lab 15): a vector of any length a, turned by
//   any angle. Out come both of its ends:
//
//     x = a cos(angle)      y = a sin(angle)
//
//   cordic_sine_rolled starts at (X0, 0), a constant: the one length that
//   makes the 16 steps' gain (1.6468) come out as 1. Here the length is an
//   input, so the gain is undone at run time, by the same adder: five
//   passes x = x +- (x >>> k) multiply x by
//
//     (1 - 2**-1)(1 + 2**-2)(1 - 2**-5)(1 + 2**-9)(1 + 2**-10) = 0.60725
//
//   1 / 1.6468 to 16 bits, with no multiplier. Then the 16 steps of
//   cordic_sine_rolled. The uses (synth_voices, ROTATE):
//    - a = 32767: the sine and, in x, the cosine, for free
//    - a = the envelope: the sine already at its loudness: AM with no
//      multiplier
//    - a = a voice's sample, angle = its pan: left = a cos, right = a sin,
//      the constant-power pan law (left**2 + right**2 = a**2)
//
//     start, a, angle --> x = 8a, y = 0, z = the angle folded
//                     --> 5 clocks: x times 0.60725
//                     --> 16 clocks: the steps
//                     --> x, y (Q15, x negated if the angle was folded), done
//
//   done comes 23 clocks after the start (tb_sine: ROTATE_LAT); a new start is taken
//   while busy is low.
//==========================================================================

module cordic_rotate
  import synth_pkg::*;
(
    input  logic               clk,
    input  logic               srst_n,

    input  logic               start,   // a and angle are here: one clock
    input  logic signed [15:0] a,       // the length, Q15: 32767 is 1.0 (a < 0 turns it round)
    input  logic        [19:0] angle,   // a turn is 2**20
    output logic               busy,    // turning: a start now is lost
    output logic               done,    // one clock: x and y are new
    output logic signed [15:0] x,       // a cos(angle), held until the next done
    output logic signed [15:0] y        // a sin(angle)
);

  localparam int SCALE_N = 5;  // the gain's passes

  // straight from flops into the adder: the step i drives the barrel
  // shifters, and the gain's pass is one-hot, sh, each bit a fixed shift.
  // A single pass count p, with i = p - 5 and the gain's shift decoded from
  // p, put an adder or a decoder in front of them: 108.2 MHz in the chip
  logic        [ SCALE_N-1:0] sh;  // the gain's pass, one-hot: 1, 2, 4, 8, 16
  logic        [         3:0] i;  // the step: 0 to 15
  logic                       scaling;  // the gain's passes, then the steps
  logic                       run;  // the passes are running
  logic                       last;  // the last pass is done: round x and y
  logic                       flip;  // the angle was folded: cos changes its sign
  logic signed [CORDIC_W-1:0] xw;
  logic signed [CORDIC_W-1:0] yw;
  logic signed [ ANGLE_W-1:0] zw;  // the angle still to turn
  logic                       up;  // turn up: z >= 0
  logic signed [CORDIC_W-1:0] xb;  // what x's adder adds or takes away
  logic                       x_sub;

  assign busy = run;
  assign up   = (zw >= 0);

  // the gain's passes, x times (1 - 1/2)(1 + 1/4)(1 - 1/32)(1 + 1/512)(1 +
  // 1/1024): the shifted x of the pass sh points at, an AND-OR of fixed
  // shifts; and whether it is taken away. The masks are signed: an unsigned
  // one would make the whole AND unsigned, and >>> shift in 0s, not the sign
  logic signed [CORDIC_W-1:0] xs;
  logic signed [CORDIC_W-1:0] m      [SCALE_N];  // all 1s at the pass sh points at
  logic                       xs_sub;

  always_comb begin : _masks
    for (int k = 0; k < SCALE_N; k++) begin
      m[k] = $signed({CORDIC_W{sh[k]}});
    end
  end : _masks

  assign xs     = (m[0] & (xw >>> 1))
                | (m[1] & (xw >>> 2))
                | (m[2] & (xw >>> 5))
                | (m[3] & (xw >>> 9))
                | (m[4] & (xw >>> 10));
  assign xs_sub = sh[0] | sh[2];

  // the angle lies beyond +-90 degrees: cordic_fold turns it to 180 - a,
  // which keeps the sine and flips the cosine
  function automatic logic folds(input logic [19:0] phase);
    logic signed [ANGLE_W-1:0] s;
    s = ANGLE_W'($signed(phase));
    return (s >= ANGLE_W'(2 ** 18)) | (s < -ANGLE_W'(2 ** 18));
  endfunction

  // a + b or a - b with one adder (cordic_sine_rolled's)
  function automatic logic signed [CORDIC_W-1:0] add_sub(
      input logic signed [CORDIC_W-1:0] a_in,
      input logic signed [CORDIC_W-1:0] b,
      input logic                       sub
  );
    return a_in + (b ^ {CORDIC_W{sub}}) + CORDIC_W'(sub);
  endfunction

  function automatic logic signed [ANGLE_W-1:0] add_sub_z(
      input logic signed [ANGLE_W-1:0] a_in,
      input logic        [ANGLE_W-1:0] b,
      input logic                      sub
  );
    return a_in + (b ^ {ANGLE_W{sub}}) + ANGLE_W'(sub);
  endfunction

  // x's adder serves both: x itself shifted (the gain), or y shifted (a step)
  // an OR, not a mux, after the barrel shifter: y is 0 in the gain's
  // passes, and xs is 0 after them (sh has shifted out)
  assign xb    = xs | (yw >>> i);
  assign x_sub = scaling ? xs_sub : up;

  always_ff @(negedge srst_n or posedge clk) begin : _ctrl
    if (srst_n == 1'b0) begin
      run  <= 1'b0;
      last <= 1'b0;
      done <= 1'b0;
    end
    else begin
      last <= 1'b0;
      done <= last;
      if (run == 1'b1) begin
        if ((scaling == 1'b0) && (i == 4'(CORDIC_N - 1))) begin
          run  <= 1'b0;
          last <= 1'b1;
        end
      end
      else if (start == 1'b1) begin
        run <= 1'b1;
      end
    end
  end : _ctrl

  // the data path: one adder each for x, y and z, used 21 times. No reset:
  // each value is written at the start before it is used (sh, i and scaling
  // too, as cordic_sine_rolled's i: nextpnr#1864)
  always_ff @(posedge clk) begin : _pass
    if (run == 1'b1) begin
      xw <= add_sub(xw, xb, x_sub);
      if (scaling == 1'b1) begin
        sh <= sh << 1;
        if (sh[SCALE_N-1] == 1'b1) begin
          scaling <= 1'b0;
        end
      end
      else begin  // turn by atan(2**-i), towards z = 0: up while z >= 0
        yw <= add_sub(yw, xw >>> i, ~up);
        zw <= add_sub_z(zw, cordic_atan(int'(i)), up);
        i  <= i + 4'd1;
      end
    end
    else if (start == 1'b1) begin
      sh      <= SCALE_N'(1);
      i       <= '0;
      scaling <= 1'b1;
      xw      <= CORDIC_W'(a) <<< 3;  // 3 more bits against rounding
      yw      <= '0;
      zw      <= cordic_fold(angle);
      flip    <= folds(angle);
    end
    if (last == 1'b1) begin  // back to Q15, kept within +-32767
      // -x rounded, by one adder: ~xw = -xw - 1, an inverter, not a second
      // adder after the rounding's (a half-way value rounds the other way)
      x <= cordic_out(flip ? ~xw : xw);
      y <= cordic_out(yw);
    end
  end : _pass

endmodule : cordic_rotate

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
