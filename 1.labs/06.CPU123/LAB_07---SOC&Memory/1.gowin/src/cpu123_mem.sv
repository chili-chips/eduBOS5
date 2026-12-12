// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 7: the memory, 8 KB in block RAM, that holds the program.
//   One read port, for the instructions: a word comes a clock after its
//   address (a block RAM's read is clocked; the ROM of labs 1 to 6 was
//   not). The program is loaded at power-up, from prog_pkg (make-mem.sh):
//   the FPGA's bitstream carries it, and the simulation starts with it.
//   The rest of the memory starts at 0 in the FPGA, unknown (X) in a
//   4-state simulation: the loop loads the program's words only (Gowin
//   stops a loop at 2000 turns).
//
//   A plain always, not always_ff: the initial block that loads the
//   program writes mem too (IEEE 1800, 9.2.2.4); the vendor RAM templates
//   have the same form.
//==========================================================================

module cpu123_mem
  import prog_pkg::*;
#(
    parameter int WORDS = 2048  // 32-bit words: 8 KB
) (
    input  logic                     clk,
    input  logic [$clog2(WORDS)-1:0] i_addr,  // the instruction's address, in words
    output logic [             31:0] i_rdat   // its word, a clock later
);

  // never written: a ROM to the synthesis, which would make it of LUTs,
  // and its contents part of the logic. Block RAM, as a program memory is:
  // syn_romstyle for Gowin EDA, rom_style for Yosys (it does not know
  // "block_rom")
  (* syn_romstyle = "block_rom", rom_style = "block" *) logic [31:0] mem[WORDS];

  initial begin
    for (int w = 0; w < PROG_WORDS; w++) begin
      mem[w] = PROG[w];
    end
  end

  always @(posedge clk) begin : _i_port
    i_rdat <= mem[i_addr];
  end : _i_port

endmodule : cpu123_mem

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 7: the memory
// -----------------------------------------------------------------------------
