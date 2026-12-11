// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 5: the program, as a ROM of 32-bit instructions. Written by
//   0.common/make-rom.sh from prog.S: edit that, then run it
//   again. Past the program, the ROM reads 0: an illegal instruction.
//==========================================================================

module ROM (
    input  logic [ 7:0] ad_i,   // the instruction's address, in words
    output logic [31:0] dout_o  // the instruction
);

  always_comb begin : _rom
    unique case (ad_i)
      8'd0:    dout_o = 32'h00100093;  // addi x1,x0,1
      8'd1:    dout_o = 32'h00100113;  // addi x2,x0,1
      8'd2:    dout_o = 32'h00c001ef;  // jal x3,label1
      8'd3:    dout_o = 32'h00100293;  // addi x5,x0,1
      8'd4:    dout_o = 32'h00208663;  // beq x1,x2,label2
      8'd5:    dout_o = 32'hffe18393;  // addi x7,x3,-2
      8'd6:    dout_o = 32'h00238267;  // jalr x4,2(x7)
      8'd7:    dout_o = 32'h00101463;  // bne x0,x1,label3
      8'd8:    dout_o = 32'h00000013;  // addi x0,x0,0
      8'd9:    dout_o = 32'h00104463;  // blt x0,x1,label4
      8'd10:   dout_o = 32'h00000013;  // addi x0,x0,0
      8'd11:   dout_o = 32'h00106463;  // bltu x0,x1,label5
      8'd12:   dout_o = 32'h00000013;  // addi x0,x0,0
      8'd13:   dout_o = 32'h0000d463;  // bge x1,x0,label6
      8'd14:   dout_o = 32'h00000013;  // addi x0,x0,0
      8'd15:   dout_o = 32'h0000f463;  // bgeu x1,x0,label7
      8'd16:   dout_o = 32'h00000013;  // addi x0,x0,0
      8'd17:   dout_o = 32'h00020367;  // jalr x6,0(x4)
      default: dout_o = '0;
    endcase
  end : _rom

endmodule : ROM

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 5: the program ROM
// -----------------------------------------------------------------------------
