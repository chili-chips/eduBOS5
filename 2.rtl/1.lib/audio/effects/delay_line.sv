// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, part 4: a delay line, the memory behind every effect. The last
// 2^AW samples, by age: tap 0 is the newest, tap d is d samples old.
//
// It is a circle. The samples stay where they are, and the start, p, moves
// back one entry a sample: what was at tap d is then at tap d + 1.
//
// Each clock it writes or reads, never both; rdat comes a clock after
// rd_tap and holds during a write. After the reset it writes zeros
// everywhere, 2^AW clocks; then ready is 1.
//==========================================================================

module delay_line
  import effects_pkg::*;
#(
    parameter int AW = 12
) (
    input  logic             clk,
    input  logic             srst_n,
    output logic             ready,

    input  logic             next,    // a sample later: every tap + 1
    input  logic             we,
    input  logic    [AW-1:0] wr_tap,
    input  sample_t          wdat,
    input  logic    [AW-1:0] rd_tap,
    output sample_t          rdat
);

  sample_t          mem[2**AW];
  logic    [AW-1:0] p;

  always_ff @(negedge srst_n or posedge clk) begin : _start
    if (srst_n == 1'b0) begin
      p     <= '0;
      ready <= 1'b0;
    end
    else if (ready == 1'b0) begin  // the zeros: p goes round once
      p     <= p - 1'b1;
      ready <= (p == AW'(1));
    end
    else if (next == 1'b1) begin
      p <= p - 1'b1;
    end
  end : _start

  // before ready the tap is 0: every entry gets its zero
  logic             m_we;
  logic    [AW-1:0] m_wa;
  sample_t          m_wd;

  assign m_we = we | ~ready;
  assign m_wa = ready ? p + wr_tap : p;
  assign m_wd = ready ? wdat       : '0;

  always_ff @(posedge clk) begin : _mem
    if (m_we == 1'b1) begin
      mem[m_wa] <= m_wd;
    end
    else begin
      rdat <= mem[p+rd_tap];
    end
  end : _mem

endmodule : delay_line

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
