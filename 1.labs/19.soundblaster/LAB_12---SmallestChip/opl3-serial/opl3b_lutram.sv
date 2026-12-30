// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19, part 12: LUT RAM, 64 words or fewer: the scratch files TMP and
//   MIX (16 × 8), the write log (64 × 17). Gowin: RAM16SDP4, 16 words of
//   4 bits each; a write a clock, a read with no clock.
//
//   The read is a multiplexer: an address picks one of 16 bytes, with no
//   LUT per input. A multiplexer of 16 bytes from flops costs about 40.
//==========================================================================

module opl3b_lutram #(
    parameter int AW = 4,  // 2**AW words
    parameter int DW = 8
) (
    input  logic          clk,    //i
    input  logic          we,     //i
    input  logic [AW-1:0] waddr,  //i
    input  logic [DW-1:0] wdata,  //i
    input  logic [AW-1:0] raddr,  //i
    output logic [DW-1:0] rdata   //o now: no clock
);

  // LUT RAM in every tool: Gowin EDA would put 64 words in a block
  (* ram_style = "distributed" *)
  logic [DW-1:0] mem[2**AW]  /* synthesis syn_ramstyle = "distributed_ram" */;

  always_ff @(posedge clk) begin : _write
    if (we == 1'b1) begin
      mem[waddr] <= wdata;
    end
  end : _write

  assign rdata = mem[raddr];

endmodule : opl3b_lutram
