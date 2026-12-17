// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The sine by CORDIC, bit-serial (lab 15): cordic_sine_rolled rolled up
//   once more. The rolled one does a step a clock, on whole words; this one
//   does a bit a clock, with three adders of one bit (x, y, z), each with
//   its carry in a flop.
//
//     x, y, z: shift registers of 21 bits, the lowest bit first. Each clock
//     adds their bit 0 and shifts the new bit in at the top: in 21 clocks,
//     a pass, each holds its new value.
//
//   The shift by i needs no barrel shifter. When x adds bit k of itself
//   (now in place 0), bit k + i of y is in place i of y's register: one tap
//   of 16, a mux of one bit. Past y's top bit, its sign, kept from the
//   pass's first clock. The angle atan(2**-i) is read a bit at a time, too.
//
//   The passes, 21 clocks each:
//     0        the load: x = X0, y = 0, z = the angle folded into
//              +-90 degrees (as synth_pkg's cordic_fold, here a serial
//              add: z = a, 180 - a or -180 - a)
//     1 to 16  the steps, i = 0 to 15: cordic_sine's, bit for bit
//     17       y + 4: cordic_out's rounding
//   then the sine: y / 8, kept within +-32767. Its done comes 380
//   clocks after the start (tb_sine: CORDIC_SERIAL_LAT); the next start can come
//   379 clocks after the last.
//
//   The same numbers as cordic_sine, phase for phase (tb_sine checks it).
//   The load pass reads phase a bit a clock: hold it while busy.
//==========================================================================

module cordic_sine_serial
  import synth_pkg::*;
(
    input  logic               clk,
    input  logic               srst_n,

    input  logic               start,   // phase is here: one clock
    input  logic        [19:0] phase,   // a turn is 2**20: held while busy
    output logic               busy,    // turning: a start now is lost
    output logic               done,    // one clock: sine is new
    output logic signed [15:0] sine     // Q15, held until the next done
);

  localparam int           L       = ANGLE_W;        // 21: the bits of x, y and z
  localparam int           P_LOAD  = 0;              // the passes
  localparam int           P_ROUND = CORDIC_N + 1;
  localparam logic [L-1:0] X0      = L'(CORDIC_X0);

  logic [L-1:0] x;  // the shift registers: bit 0 into the adders
  logic [L-1:0] y;
  logic [L-1:0] z;
  logic [  4:0] k;  // the bit, 0 to L - 1
  logic [  4:0] p;  // the pass: P_LOAD, the steps 1 to CORDIC_N, P_ROUND
  logic [  3:0] i;  // the step's i: p - 1
  logic         run;  // the passes are running
  logic         last;  // they are done: the sine out

  // the signs, kept from the pass's first clock (k = 0), and this clock's
  logic         x_s;
  logic         y_s;
  logic         z_s;
  logic         xs;
  logic         ys;
  logic         zs;  // z < 0: turn down

  // the adders: a + (b ^ sub) + carry, the first carry in = sub
  logic         xa;  // x's operands, a and b; sub: b subtracted
  logic         xb;
  logic         x_sub;
  logic         ya;
  logic         yb;
  logic         y_sub;
  logic         za;
  logic         zb;
  logic         z_sub;
  logic         xc;  // the carries, in a flop from bit to bit
  logic         yc;
  logic         zc;
  logic         xc_in;  // ... into this bit
  logic         yc_in;
  logic         zc_in;

  // the load: z = c - a for 180 - a and -180 - a, else 0 + a
  logic         fold_up;  // a >= 90 degrees
  logic         fold_dn;  // a < -90 degrees
  logic         a_k;  // bit k of a, the phase with its sign
  logic         c_k;  // bit k of 180 (2**19), -180 or 0
  logic [L-1:0] atan;  // the step's angle

  assign busy    = run;
  assign i       = 4'(p - 5'd1);
  assign atan    = cordic_atan(int'(i));
  assign xs      = (k == '0) ? x[L-1] : x_s;
  assign ys      = (k == '0) ? y[L-1] : y_s;
  assign zs      = (k == '0) ? z[L-1] : z_s;
  assign xc_in   = (k == '0) ? x_sub  : xc;
  assign yc_in   = (k == '0) ? y_sub  : yc;
  assign zc_in   = (k == '0) ? z_sub  : zc;

  assign fold_up = (phase[19:18] == 2'b01);
  assign fold_dn = (phase[19:18] == 2'b10);
  assign a_k     = (k > 5'd19) ? phase[19] : phase[k];
  assign c_k     = (fold_up & (k == 5'd19)) | (fold_dn & (k >= 5'd19));

  // bit k + n of r: in place n now, or its sign past the top
  function automatic logic tap(
      input logic [L-1:0] r,
      input logic         s,
      input logic [3:0]   n,
      input logic [4:0]   b
  );
    return ((6'(b) + 6'(n)) < 6'(L)) ? r[5'(n)] : s;
  endfunction

  function automatic logic carry(input logic a, input logic b, input logic c);
    return (a & b) | (a & c) | (b & c);
  endfunction

  always_comb begin : _operands
    if (p == 5'(P_LOAD)) begin
      xa    = 1'b0;  // x = 0 + X0
      xb    = X0[k];
      x_sub = 1'b0;
      ya    = 1'b0;  // y = 0
      yb    = 1'b0;
      y_sub = 1'b0;
      za    = c_k;  // z = c -+ a
      zb    = a_k;
      z_sub = fold_up | fold_dn;
    end
    else if (p == 5'(P_ROUND)) begin
      xa    = x[0];  // x and z as they are
      xb    = 1'b0;
      x_sub = 1'b0;
      ya    = y[0];  // y + 4
      yb    = (k == 5'd2);
      y_sub = 1'b0;
      za    = z[0];
      zb    = 1'b0;
      z_sub = 1'b0;
    end
    else begin  // a step: turn up while z >= 0
      xa    = x[0];  // x -+ (y >>> i)
      xb    = tap(y, ys, i, k);
      x_sub = ~zs;
      ya    = y[0];  // y +- (x >>> i)
      yb    = tap(x, xs, i, k);
      y_sub = zs;
      za    = z[0];  // z -+ atan(2**-i)
      zb    = atan[k];
      z_sub = ~zs;
    end
  end : _operands

  // the passes: the start, 18 passes of L clocks, the last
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
        if ((p == 5'(P_ROUND)) && (k == 5'(L - 1))) begin
          run  <= 1'b0;
          last <= 1'b1;
        end
      end
      else if (start == 1'b1) begin
        run <= 1'b1;
      end
    end
  end : _ctrl

  // the data path: a bit of each a clock. No reset: the start sets k and p,
  // the load pass x, y and z, before they are used (as cordic_sine_rolled)
  always_ff @(posedge clk) begin : _bits
    if (run == 1'b1) begin
      x   <= {xa ^ xb ^ x_sub ^ xc_in, x[L-1:1]};
      y   <= {ya ^ yb ^ y_sub ^ yc_in, y[L-1:1]};
      z   <= {za ^ zb ^ z_sub ^ zc_in, z[L-1:1]};
      xc  <= carry(xa, xb ^ x_sub, xc_in);
      yc  <= carry(ya, yb ^ y_sub, yc_in);
      zc  <= carry(za, zb ^ z_sub, zc_in);
      x_s <= xs;
      y_s <= ys;
      z_s <= zs;
      if (k == 5'(L - 1)) begin
        k <= '0;
        p <= p + 5'd1;
      end
      else begin
        k <= k + 5'd1;
      end
    end
    else if (start == 1'b1) begin
      k <= '0;
      p <= 5'(P_LOAD);
    end
    if (last == 1'b1) begin  // y + 4 is in y: / 8, within +-32767
      sine <= cordic_clip(y[CORDIC_W-1:3]);
    end
  end : _bits

endmodule : cordic_sine_serial

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
