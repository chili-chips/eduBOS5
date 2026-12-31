// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, part 4: an echo with feedback. y[n] = x[n] + y[n - D] / 2: the
// output goes back into the delay line, so each echo has its own echo,
// half as loud, 300 ms later. The half is a shift: no multiplier.
//
// The half rounds towards 0. A plain shift rounds down: -1 / 2 is -1
// again, and the echo would never end.
//==========================================================================

module effect_echo
  import effects_pkg::*;
(
    input  logic    clk,
    input  logic    srst_n,
    output logic    ready,

    input  logic    vld,     // one clock: a new sample
    input  sample_t x,
    output sample_t y        // 4 clocks later
);

  localparam int AW = 13;

  logic    [   3:0] step;  // vld, one to four clocks ago
  sample_t          old;  // y, D samples ago
  sample_t          half;

  logic [AW-1:0] rd_tap;
  assign         rd_tap = AW'(ECHO_D);

  delay_line #(
      .AW (AW)
  ) u_line (
      .clk    (clk),
      .srst_n (srst_n),
      .ready  (ready),
      .next   (vld),
      .we     (step[3]),
      .wr_tap ('0),
      .wdat   (y),
      .rd_tap (rd_tap),
      .rdat   (old)
  );

  always_ff @(negedge srst_n or posedge clk) begin : _echo
    if (srst_n == 1'b0) begin
      step <= '0;
      half <= '0;
      y    <= '0;
    end
    else begin
      step <= {step[2:0], vld};
      if (step[1] == 1'b1) begin  // old is there
        half <= (old + sample_t'(old[15] & old[0])) >>> 1;
      end
      if (step[2] == 1'b1) begin
        y <= clip(20'(x) + 20'(half));
      end
    end
  end : _echo

endmodule : effect_echo

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
