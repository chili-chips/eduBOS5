// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 4: the program, as a ROM of 32-bit instructions. Written by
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
      8'd1:    dout_o = 32'h00008113;  // addi x2,x1,0
      8'd2:    dout_o = 32'h00010193;  // addi x3,x2,0
      8'd3:    dout_o = 32'h00100213;  // addi x4,x0,1
      8'd4:    dout_o = 32'h401101b3;  // sub x3,x2,x1
      8'd5:    dout_o = 32'h001090b3;  // sll x1,x1,x1
      8'd6:    dout_o = 32'h0000c293;  // xori x5,x1,0
      8'd7:    dout_o = 32'h0000e313;  // ori x6,x1,0
      8'd8:    dout_o = 32'h0010f393;  // andi x7,x1,1
      8'd9:    dout_o = 32'h0020d433;  // srl x8,x1,x2
      8'd10:   dout_o = 32'h4020d4b3;  // sra x9,x1,x2
      8'd11:   dout_o = 32'hfff00193;  // addi x3,x0,-1
      8'd12:   dout_o = 32'h0041a533;  // slt x10,x3,x4
      8'd13:   dout_o = 32'h00322533;  // slt x10,x4,x3
      8'd14:   dout_o = 32'h00323533;  // sltu x10,x4,x3
      8'd15:   dout_o = 32'h0041b533;  // sltu x10,x3,x4
      8'd16:   dout_o = 32'h00944133;  // xor x2,x8,x9
      8'd17:   dout_o = 32'h00946133;  // or x2,x8,x9
      8'd18:   dout_o = 32'h004085b3;  // add x11,x1,x4
      8'd19:   dout_o = 32'h0015f633;  // and x12,x11,x1
      8'd20:   dout_o = 32'h0001a693;  // slti x13,x3,0
      8'd21:   dout_o = 32'hfff23713;  // sltiu x14,x4,-1
      8'd22:   dout_o = 32'h01f21793;  // slli x15,x4,0x1f
      8'd23:   dout_o = 32'h0047d813;  // srli x16,x15,0x4
      8'd24:   dout_o = 32'h4047d893;  // srai x17,x15,0x4
      8'd25:   dout_o = 32'h4011d933;  // sra x18,x3,x1
      8'd26:   dout_o = 32'h0011d9b3;  // srl x19,x3,x1
      default: dout_o = '0;
    endcase
  end : _rom

endmodule : ROM

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 4: the program ROM
// -----------------------------------------------------------------------------
