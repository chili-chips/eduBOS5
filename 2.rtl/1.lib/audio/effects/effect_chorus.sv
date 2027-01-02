// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, part 4: a chorus. The sound and a copy of it, 16 to 24 ms late.
// A slow triangle, 0.5 Hz, moves the delay, so the copy is a little sharp
// on the way back, a little flat on the way out: two players, not one.
//
// The delay moves by parts of a sample. The copy is read as a voice is
// (part 1): two samples, and a straight line between them.
//==========================================================================

module effect_chorus
  import effects_pkg::*;
(
    input  logic    clk,
    input  logic    srst_n,
    output logic    ready,

    input  logic    vld,
    input  sample_t x,
    output sample_t y        // 6 clocks later
);

  localparam int AW = 10;

  logic        [  31:0] lfo;
  logic        [  15:0] swing;  // up, then down
  logic        [  17:0] d;  // the delay, 10.8 bits
  logic        [   5:0] step;
  logic        [AW-1:0] tap;
  sample_t              q;
  sample_t              s0;  // the sample d ago
  logic signed [  16:0] ds;  // to the one before it
  logic signed [  25:0] prod;
  sample_t              late;  // the copy

  delay_line #(
      .AW (AW)
  ) u_line (
      .clk    (clk),
      .srst_n (srst_n),
      .ready  (ready),
      .next   (vld),
      .we     (step[5]),
      .wr_tap ('0),
      .wdat   (x),
      .rd_tap (tap),
      .rdat   (q)
  );

  // swing x 3 / 4: 0 to 192 samples, in 256ths; floor: under 1/256 of a sample
  assign swing = lfo[31] ? ~lfo[30:15] : lfo[30:15];
  assign d     = {AW'(CHORUS_D), 8'd0} + ((18'(swing) + {1'b0, swing, 1'b0}) >> 2);
  assign tap   = d[17:8] + AW'(step[1]);
  assign ds    = 17'(q) - 17'(s0);

  always_ff @(negedge srst_n or posedge clk) begin : _chorus
    if (srst_n == 1'b0) begin
      lfo  <= '0;
      step <= '0;
      s0   <= '0;
      prod <= '0;
      late <= '0;
      y    <= '0;
    end
    else begin
      step <= {step[4:0], vld};
      if (step[1] == 1'b1) begin
        s0 <= q;
      end
      if (step[2] == 1'b1) begin  // q: the sample before s0
        prod <= ds * $signed({1'b0, d[7:0]});
      end
      if (step[3] == 1'b1) begin
        late <= s0 + sample_t'((prod + 26'sd128) >>> 8);
      end
      // half and half: it cannot clip; floor, under 1 LSB low, not fed back
      if (step[4] == 1'b1) begin
        y <= sample_t'((17'(x) + 17'(late)) >>> 1);
      end
      if (step[5] == 1'b1) begin
        lfo <= lfo + CHORUS_LFO;
      end
    end
  end : _chorus

endmodule : effect_chorus

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
