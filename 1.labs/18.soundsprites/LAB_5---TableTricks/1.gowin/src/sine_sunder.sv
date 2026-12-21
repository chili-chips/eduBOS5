// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, part 5: coarse and fine tables (Sunderland, 1984). 4096 steps a
// quarter from two tables of 256:
//
//   sin(a + b + c) = sin(a + b) + cos(a) sin(c), nearly
//
// a, b, c: 4 bits each of the step in the quarter, from the top. At the
// peak the two can add up to 32771: clipped, or it would wrap to -32765.
// The sine: 3 clocks after its phase.
//==========================================================================

module sine_sunder
  import tables_pkg::*;
(
    input  logic               clk,
    input  logic               srst_n,
    input  logic        [13:0] phase,   // 2^14 to a turn
    output logic signed [15:0] sine
);

  logic        [11:0] abc;
  logic        [14:0] main;
  logic signed [ 7:0] tiny;
  logic        [15:0] both;  // never below 0
  logic signed [15:0] sum;  // clipped
  logic        [ 1:0] neg;

  assign abc = phase[12] ? ~phase[11:0] : phase[11:0];  // down: read backwards

  assign sum = both[15] ? 16'sd32767 : $signed(both);

  always_ff @(posedge clk) begin : _roms
    main <= COARSE[abc[11:4]];
    tiny <= FINE[{abc[11:8], abc[3:0]}];
  end : _roms

  always_ff @(negedge srst_n or posedge clk) begin : _sum
    if (srst_n == 1'b0) begin
      neg  <= '0;
      both <= '0;
      sine <= '0;
    end
    else begin
      neg  <= {neg[0], phase[13]};
      both <= {1'b0, main} + 16'(tiny);
      sine <= neg[1] ? -sum : sum;
    end
  end : _sum

endmodule : sine_sunder

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
