// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 20, part 2: one line buffer, a pixel entry per screen column. A
//   simple dual-port RAM: one write port, one read port, read data the
//   next clock. Deep (2048), so a block RAM.
//
//   The engine reads a buffer or writes it in a line, never both. The
//   read says so (not while we): then a tool needs no logic for a read
//   and a write at one address in one clock.
//==========================================================================

module line_buffer #(
    parameter int AW = 11,  // address bits: 2048 entries
    parameter int DW = 6    // entry bits
) (
    input  logic          clk,

    input  logic          we,     // write port
    input  logic [AW-1:0] waddr,
    input  logic [DW-1:0] wdata,

    input  logic          re,     // read port
    input  logic [AW-1:0] raddr,
    output logic [DW-1:0] rdata   // the clock after re
);

  logic [DW-1:0] mem[1 << AW];

  always_ff @(posedge clk) begin
    if (we == 1'b1) begin
      mem[waddr] <= wdata;
    end
  end

  always_ff @(posedge clk) begin
    if ((re == 1'b1) && (we == 1'b0)) begin
      rdata <= mem[raddr];
    end
  end

endmodule : line_buffer

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites over the fake frame buffer
// -----------------------------------------------------------------------------
