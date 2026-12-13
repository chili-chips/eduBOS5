// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 9: the memory, 8 KB in block RAM, for the program and its
//   data: one memory, two ports (a dual-port block RAM).
//    - port I: the instructions, read only
//    - port D: the loads and stores. A write enable per byte lane: SB
//      writes one byte of the word, SH two, SW four; the other bytes keep
//      their value
//   A read's word comes a clock after its address. Port D writes, or else
//   reads: in a clock of a write, its read data do not change.
//   Port I reading the word that port D writes in the same clock (a store
//   into the next instruction): the block RAM gives the old byte or the
//   new, not said which. The RTL says so: x, unknown. So the synthesis need
//   not build logic around the block RAM to keep one of them, and a
//   simulation shows the x. The lab's programs never do it.
//
//   One 8-bit RAM per byte lane, each with its own write enable: the
//   byte-write form of a 32-bit RAM does not map to Gowin block RAM in every
//   design (as eduSOC's soc_ram). The program is loaded at power-up, from
//   prog_pkg (make-mem.sh); the rest of the memory starts at 0 in the FPGA,
//   unknown (X) in a 4-state simulation (Gowin stops a loop at 2000 turns).
//
//   A plain always per port, not always_ff: both write mem (the initial
//   block too), and IEEE 1800 (9.2.2.4) allows only one always_ff to write
//   a variable. It is the form of the vendor RAM templates.
//==========================================================================

module cpu123_mem
  import prog_pkg::*;
#(
    parameter int WORDS = 2048  // 32-bit words: 8 KB
) (
    input  logic                     clk,
    // port I: the instructions
    input  logic [$clog2(WORDS)-1:0] i_addr,  // the word address
    output logic [             31:0] i_rdat,  // its word, a clock later
    // port D: the data
    input  logic [$clog2(WORDS)-1:0] d_addr,  // the word address
    input  logic [              3:0] d_we,    // write these byte lanes
    input  logic [             31:0] d_wdat,  // the bytes, each in its lane
    output logic [             31:0] d_rdat   // the word, a clock later
);

  for (genvar i = 0; i < 4; i++) begin : g_lane
    logic [7:0] mem[WORDS];
    logic [7:0] i_q, d_q;  // the read data of each port

    initial begin
      for (int w = 0; w < PROG_WORDS; w++) begin
        mem[w] = PROG[w][i*8+:8];
      end
    end

    always @(posedge clk) begin : _i_port
      if ((d_we[i] == 1'b1) && (d_addr == i_addr)) begin
        i_q <= 'x;  // port D writes this byte now: old or new, unknown
      end
      else begin
        i_q <= mem[i_addr];
      end
    end : _i_port

    always @(posedge clk) begin : _d_port
      if (d_we[i] == 1'b1) begin
        mem[d_addr] <= d_wdat[i*8+:8];
      end
      else begin
        d_q <= mem[d_addr];
      end
    end : _d_port

    assign i_rdat[i*8+:8] = i_q;
    assign d_rdat[i*8+:8] = d_q;
  end : g_lane

endmodule : cpu123_mem

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 8: the memory
// -----------------------------------------------------------------------------
