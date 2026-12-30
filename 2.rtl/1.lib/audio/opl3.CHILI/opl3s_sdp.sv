// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19, part 11: a block RAM with a write port and a read port,
//   256 x 32, a write enable per byte. Gowin's SDPB in its 32-bit mode,
//   one block; Yosys makes an SDPX9B.
//
//   - A write: the lanes of we, in its step
//   - A read: rdata a step after re. It holds while re is low
//   - Write each lane as a part-select, mem[a][i*8+:8]: Gowin EDA then
//     takes the RAM's byte enables (soc_ram.sv)
//   - The write port clocks only when a lane writes: its own clock
//     enable. Without it, and with ce tied to 1, Gowin EDA makes a block
//     a lane
//
//   BEWARE: a read of the word written in the same step is undefined, in
//   Gowin's block RAM as in Yosys's model of it. The sweep never does it.
//   (* no_rw_check *) tells Yosys so; without it, Yosys adds 76 flops and
//   a compare to return the old word (soc_ram.sv, yosys#6687).
//==========================================================================

module opl3s_sdp
  import opl3s_pkg::*;
(
    input  logic      clk,    //i
    input  logic      ce,     //i clock enable
    input  ram_be_t   we,     //i a write enable per byte
    input  ram_addr_t waddr,  //i
    input  ram_word_t wdata,  //i
    input  logic      re,     //i
    input  ram_addr_t raddr,  //i
    output ram_word_t rdata   //o
);

  // BEWARE (header): without no_rw_check, Yosys wraps it in flops
  (* no_rw_check *)
  ram_word_t mem[2**RAM_AW];

  always_ff @(posedge clk) begin : _write
    if ((ce == 1'b1) && (we != '0)) begin
      for (int i = 0; i < LANES; i++) begin
        if (we[i] == 1'b1) begin
          mem[waddr][i*8+:8] <= wdata[i*8+:8];
        end
      end
    end
  end : _write

  always_ff @(posedge clk) begin : _read
    if ((ce & re) == 1'b1) begin
      rdata <= mem[raddr];
    end
  end : _read

endmodule : opl3s_sdp
