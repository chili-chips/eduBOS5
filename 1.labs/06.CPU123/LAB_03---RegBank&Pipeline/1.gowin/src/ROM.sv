// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 3: a small RISC-V program in a ROM, built by hand from the
//   instruction fields: the opcode on the right, then rd, funct3, rs1, rs2
//   and funct7 or the immediate. No clock: the instruction is there as
//   soon as the address is. The bench checks each against the assembler.
//==========================================================================

module ROM
  import edubos5_pkg::*;
(
    input  logic [ 2:0] ad_i,   // the instruction's address, in words
    output logic [31:0] dout_o  // the instruction
);

  always_comb begin : _rom
    unique case (ad_i)
      //                funct7 rs2   rs1   funct3 rd    opcode
      3'd0:    dout_o = {7'd0, 5'd0, 5'd0, 3'd0, 5'd1, ALUREG};  // add  x1, x0, x0
      //                imm[11:0]    rs1   funct3 rd    opcode
      3'd1:    dout_o = {12'd1, 5'd1, 3'd0, 5'd1, ALUIMM};  // addi x1, x1, 1
      3'd2:    dout_o = {12'd1, 5'd1, 3'd0, 5'd1, ALUIMM};  // addi x1, x1, 1
      3'd3:    dout_o = {12'd1, 5'd1, 3'd0, 5'd1, ALUIMM};  // addi x1, x1, 1
      3'd4:    dout_o = {12'd1, 5'd1, 3'd0, 5'd1, ALUIMM};  // addi x1, x1, 1
      3'd5:    dout_o = {12'd0, 5'd1, 3'd2, 5'd2, LOAD};  // lw   x2, 0(x1)
      //                imm[11:5] rs2 rs1  funct3 imm[4:0] opcode
      3'd6:    dout_o = {7'd0, 5'd2, 5'd1, 3'd2, 5'd0, STORE};  // sw   x2, 0(x1)
      //                imm[11:0]    rs1   funct3 rd    opcode
      3'd7:    dout_o = {12'd1, 5'd0, 3'd0, 5'd0, SYSTEM};  // ebreak
      default: dout_o = '0;
    endcase
  end : _rom

endmodule : ROM

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 3: register file and pipeline
// -----------------------------------------------------------------------------
