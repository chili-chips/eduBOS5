// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, part 5: store sin - x. A straight line, 128 a step, is the
// address itself, shifted. The table holds only what is left: 13 bits an
// entry, not 15. The sine is sine_rom's, to the last bit.
//
// The sine: 3 clocks after its phase.
//==========================================================================

module sine_less_x
  import tables_pkg::*;
(
    input  logic               clk,
    input  logic               srst_n,
    input  logic        [ 9:0] phase,   // 1024 to a turn
    output logic signed [15:0] sine
);

  logic        [ 7:0] addr;
  logic        [ 7:0] x;
  logic        [12:0] rest;
  logic signed [15:0] sum;
  logic        [ 1:0] neg;

  assign addr = phase[8] ? ~phase[7:0] : phase[7:0];

  always_ff @(posedge clk) begin : _rom
    rest <= LESS_X[addr];
  end : _rom

  always_ff @(negedge srst_n or posedge clk) begin : _sum
    if (srst_n == 1'b0) begin
      x    <= '0;
      neg  <= '0;
      sum  <= '0;
      sine <= '0;
    end
    else begin
      x    <= addr;
      neg  <= {neg[0], phase[9]};
      sum  <= $signed({1'b0, x, 7'd64}) + 16'(rest);  // 128 x + 64 + the rest
      sine <= neg[1] ? -sum : sum;
    end
  end : _sum

endmodule : sine_less_x

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
