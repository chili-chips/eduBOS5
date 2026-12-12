// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 6: the program, as a ROM of 32-bit instructions. Written by
//   0.common/make-rom.sh from prog.S: edit that, then run it
//   again. Past the program, the ROM reads 0: an illegal instruction.
//==========================================================================

module ROM (
    input  logic [ 7:0] ad_i,   // the instruction's address, in words
    output logic [31:0] dout_o  // the instruction
);

  always_comb begin : _rom
    unique case (ad_i)
      8'd0:    dout_o = 32'h003e8137;  // lui x2,0x3e8
      8'd1:    dout_o = 32'h000fa197;  // auipc x3,0xfa
      8'd2:    dout_o = 32'h12345237;  // lui x4,0x12345
      8'd3:    dout_o = 32'h67820213;  // addi x4,x4,1656
      8'd4:    dout_o = 32'hdeadc2b7;  // lui x5,0xdeadc
      8'd5:    dout_o = 32'heef28293;  // addi x5,x5,-273
      8'd6:    dout_o = 32'h00000097;  // auipc x1,0x0
      8'd7:    dout_o = 32'h010080e7;  // jalr x1,16(x1)
      8'd8:    dout_o = 32'h00000413;  // addi x8,x0,0
      8'd9:    dout_o = 32'h00c0006f;  // jal x0,loop
      8'd10:   dout_o = 32'h800003b7;  // lui x7,0x80000
      8'd11:   dout_o = 32'h00008067;  // jalr x0,0(x1)
      8'd12:   dout_o = 32'h00000497;  // auipc x9,0x0
      8'd13:   dout_o = 32'h00540433;  // add x8,x8,x5
      8'd14:   dout_o = 32'h00048067;  // jalr x0,0(x9)
      default: dout_o = '0;
    endcase
  end : _rom

endmodule : ROM

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 6: the program ROM
// -----------------------------------------------------------------------------
