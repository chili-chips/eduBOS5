// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The sine by CORDIC, rolled up (lab 15): cordic_sine's 16 steps, but
//   built once and used 16 times, a step a clock.
//
//     start, phase --> fold the angle (synth_pkg cordic_fold): x, y, z
//                  --> 16 clocks: x, y, z one step on; i the step
//                  --> sine (cordic_out), done
//
//   The same numbers as cordic_sine, phase for phase (tb_sine checks it):
//   the same steps, in the same order, on the same widths. What changes is
//   where the steps live: cordic_sine has 16 stages side by side, a new
//   sine every clock; this has one, and a new sine every 17 clocks. Its
//   shifts by i now move: two barrel shifters, where the stages had fixed
//   wires.
//
//   The timing is cordic_sine's: the sine of a phase CORDIC_LAT (18) clocks
//   after its start. A new start is taken while busy is low, at the
//   earliest 17 clocks after the last.
//==========================================================================

module cordic_sine_rolled
  import synth_pkg::*;
(
    input  logic               clk,
    input  logic               srst_n,

    input  logic               start,   // phase is here: one clock
    input  logic        [19:0] phase,   // a turn is 2**20
    output logic               busy,    // turning: a start now is lost
    output logic               done,    // one clock: sine is new
    output logic signed [15:0] sine     // Q15, held until the next done
);

  logic        [         3:0] i;  // the step: 0 to CORDIC_N - 1
  logic                       turn;  // the steps are running
  logic                       last;  // the last step is done: round y
  logic signed [CORDIC_W-1:0] x;
  logic signed [CORDIC_W-1:0] y;
  logic signed [ ANGLE_W-1:0] z;  // the angle still to turn

  logic                       up;  // turn up: z >= 0

  assign busy = turn;
  assign up   = (z >= 0);

  // a + b or a - b with one adder: a - b = a + ~b + 1. Written as
  // "sub ? a - b : a + b", synthesis builds both and a mux: 30% more logic
  function automatic logic signed [CORDIC_W-1:0] add_sub(
      input logic signed [CORDIC_W-1:0] a,
      input logic signed [CORDIC_W-1:0] b,
      input logic                       sub
  );
    return a + (b ^ {CORDIC_W{sub}}) + CORDIC_W'(sub);
  endfunction

  function automatic logic signed [ANGLE_W-1:0] add_sub_z(
      input logic signed [ANGLE_W-1:0] a,
      input logic        [ANGLE_W-1:0] b,
      input logic                      sub
  );
    return a + (b ^ {ANGLE_W{sub}}) + ANGLE_W'(sub);
  endfunction

  // the steps: start, 16 turns, the last
  always_ff @(negedge srst_n or posedge clk) begin : _ctrl
    if (srst_n == 1'b0) begin
      turn <= 1'b0;
      last <= 1'b0;
      done <= 1'b0;
    end
    else begin
      last <= 1'b0;
      done <= last;
      if (turn == 1'b1) begin
        if (i == 4'(CORDIC_N - 1)) begin
          turn <= 1'b0;
          last <= 1'b1;
        end
      end
      else if (start == 1'b1) begin
        turn <= 1'b1;
      end
    end
  end : _ctrl

  // the data path: one step, used 16 times. No reset: each value is
  // written at the start before it is used. The step i too: with a reset,
  // nextpnr times the reset's path through the barrel shifters as data
  // (nextpnr#1864), and the chip missed 108 MHz in the open tools
  always_ff @(posedge clk) begin : _step
    if (turn == 1'b1) begin  // turn by atan(2**-i), towards z = 0: up while z >= 0
      x <= add_sub(x, y >>> i, up);
      y <= add_sub(y, x >>> i, ~up);
      z <= add_sub_z(z, cordic_atan(int'(i)), up);
      i <= i + 4'd1;
    end
    else if (start == 1'b1) begin
      i <= '0;
      x <= CORDIC_W'(CORDIC_X0);
      y <= '0;
      z <= cordic_fold(phase);
    end
    if (last == 1'b1) begin  // back to Q15, kept within +-32767
      sine <= cordic_out(y);
    end
  end : _step

endmodule : cordic_sine_rolled

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
