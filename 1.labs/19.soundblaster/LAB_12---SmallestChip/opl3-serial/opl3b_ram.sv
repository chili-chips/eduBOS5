// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19, part 12: a block RAM with a write port and a read port, as
//   part 11's opl3s_sdp, of any size. Here: the registers and state,
//   2048 x 8, and the write log, 128 x 17.
//
//   - A write: in its clock
//   - A read: rdata a clock after re. It holds while re is low
//
//   BEWARE: a read of the word written in the same clock is undefined, in
//   Gowin's block RAM as in Yosys's model of it. The sweep never does it.
//   (* no_rw_check *) tells Yosys so (opl3s_sdp.sv, yosys#6687).
//==========================================================================

module opl3b_ram #(
    parameter int AW = 11,  // 2**AW words
    parameter int DW = 8
) (
    input  logic          clk,    //i
    input  logic          we,     //i
    input  logic [AW-1:0] waddr,  //i
    input  logic [DW-1:0] wdata,  //i
    input  logic          re,     //i
    input  logic [AW-1:0] raddr,  //i
    output logic [DW-1:0] rdata   //o
);

  // BEWARE (header): without no_rw_check, Yosys wraps it in flops
  (* no_rw_check *)
  logic [DW-1:0] mem[2**AW];

  always_ff @(posedge clk) begin : _write
    if (we == 1'b1) begin
      mem[waddr] <= wdata;
    end
  end : _write

  always_ff @(posedge clk) begin : _read
    if (re == 1'b1) begin
      rdata <= mem[raddr];
    end
  end : _read

endmodule : opl3b_ram
