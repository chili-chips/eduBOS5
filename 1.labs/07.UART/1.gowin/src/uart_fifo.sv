// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   A small FIFO: first in, first out. DEPTH bytes in a ring.
//
//     wp: where the next byte goes      rp: the byte that leaves next
//
//         +---+---+---+---+---+---+---+---+
//         |   |   | A | B | C |   |   |   |     3 bytes in: A, B, C
//         +---+---+---+---+---+---+---+---+
//                   ^rp         ^wp
//
//   The pointers have one bit more than the address. The extra bit flips
//   each time a pointer wraps around the ring. So:
//     - empty: wp == rp, all bits;
//     - full:  the addresses are the same, the extra bits differ: wp is a
//       whole lap ahead of rp.
//
//   A write into a full FIFO is lost, and oflow says so for a clock. The
//   oldest byte always waits at rdata ("show-ahead"): no read clock.
//==========================================================================

module uart_fifo #(
    parameter int DEPTH = 16  // bytes; a power of 2
) (
    input  logic       clk,
    input  logic       srst_n,

    input  logic       wr,      // write wdata (lost when full)
    input  logic [7:0] wdata,
    input  logic       rd,      // the byte at rdata is taken (ignored when empty)
    output logic [7:0] rdata,   // the oldest byte, while not empty

    output logic       empty,
    output logic       full,
    output logic       oflow    // 1 for one clock: a write was lost, the FIFO was full
);

  localparam int AW = $clog2(DEPTH);

  logic [7:0] mem[DEPTH];  // the ring itself

  if ((DEPTH < 2) || ((1 << AW) != DEPTH)) begin : g_bad_depth
    $error("uart_fifo: DEPTH = %0d, must be a power of 2, at least 2", DEPTH);
  end

  logic [AW:0] wp;  // write pointer: the address, and one bit for the laps
  logic [AW:0] rp;  // read pointer

  always_comb begin
    empty = (wp == rp);
    full  = (wp[AW] != rp[AW]) & (wp[AW-1:0] == rp[AW-1:0]);
    rdata = mem[rp[AW-1:0]];
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      wp    <= '0;
      rp    <= '0;
      oflow <= 1'b0;
    end
    else begin
      oflow <= wr & full;
      if (wr & ~full) begin
        wp <= wp + 1'b1;
      end
      if (rd & ~empty) begin
        rp <= rp + 1'b1;
      end
    end
  end

  // a write: a small RAM, no reset
  always_ff @(posedge clk) begin
    if (wr & ~full) begin
      mem[wp[AW-1:0]] <= wdata;
    end
  end

endmodule : uart_fifo

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 7: UART
// -----------------------------------------------------------------------------
