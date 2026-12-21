// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, part 5: a Taylor step. A sine's slope is its cosine, and the
// cosine is in the same table, a quarter turn on:
//
//   sin(t + d) = sin t + d cos t, nearly
//
// t: the table's step, the top 10 bits of the phase; d: the next 10, less
// half a step, as the table's entries sit in the middle. sine_rom gives a
// value a clock, so one table reads both, one after the other.
//
// The sine: 5 clocks after vld.
//==========================================================================

module sine_taylor (
    input  logic               clk,
    input  logic               srst_n,
    input  logic               vld,     // one clock: a new phase
    input  logic        [19:0] phase,   // 2^20 to a turn, steady until the next
    output logic signed [15:0] sine
);

  // d in radians: 2 pi / 2^20, x 2^25 = 201
  localparam logic signed [17:0] RAD = 18'sd201;

  logic        [ 3:0] step;
  logic signed [15:0] q;
  logic signed [15:0] s;  // sin t
  logic signed [17:0] d;
  logic signed [33:0] prod;

  logic [ 9:0] rom_phase;
  assign       rom_phase = phase[19:10] + {1'b0, step[0], 8'd0};

  sine_rom u_rom (
      .clk    (clk),
      .srst_n (srst_n),
      .phase  (rom_phase),  // then a quarter on
      .sine   (q)
  );

  always_ff @(negedge srst_n or posedge clk) begin : _taylor
    if (srst_n == 1'b0) begin
      step <= '0;
      s    <= '0;
      d    <= '0;
      prod <= '0;
      sine <= '0;
    end
    else begin
      step <= {step[2:0], vld};
      d    <= 18'($signed({~phase[9], phase[8:0]})) * RAD;  // -512 to 511
      if (step[1] == 1'b1) begin
        s <= q;
      end
      if (step[2] == 1'b1) begin  // q: cos t
        prod <= q * d;
      end
      if (step[3] == 1'b1) begin
        sine <= s + 16'((prod + 34'sd16777216) >>> 25);
      end
    end
  end : _taylor

endmodule : sine_taylor

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
