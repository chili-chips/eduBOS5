// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, part 5: phase dither. sine_rom's 1024 steps a turn repeat the same
// error every turn: extra tones. Noise of up to one step, added to the
// phase before its low 22 bits go, makes the error random: a soft hiss.
//
// phase: 2^32 to a turn, a new one at most every 32 clocks (the noise needs
// them to be new too). The sine: 3 clocks later.
//==========================================================================

module sine_dither (
    input  logic               clk,
    input  logic               srst_n,
    input  logic               vld,     // one clock: a new phase
    input  logic        [31:0] phase,
    output logic signed [15:0] sine
);

  logic [31:0] lfsr;  // x^32 + x^22 + x^2 + x + 1: a bit a clock
  logic [31:0] moved;

  always_ff @(negedge srst_n or posedge clk) begin : _noise
    if (srst_n == 1'b0) begin
      lfsr  <= 32'h1;
      moved <= '0;
    end
    else begin
      lfsr <= {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
      if (vld == 1'b1) begin
        moved <= phase + 32'(lfsr[21:0]);
      end
    end
  end : _noise

  sine_rom u_rom (
      .clk    (clk),
      .srst_n (srst_n),
      .phase  (moved[31:22]),
      .sine   (sine)
  );

endmodule : sine_dither

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
