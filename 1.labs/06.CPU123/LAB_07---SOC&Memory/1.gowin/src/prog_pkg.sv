// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 7: the program, as the start-up contents of the memory, from
//   address 0. Written by 0.common/make-mem.sh from prog.S: edit
//   that, then run it again.
//==========================================================================

package prog_pkg;

  localparam int PROG_WORDS = 14;

  localparam logic [31:0] PROG[PROG_WORDS] = '{
      32'h00000093,  // 0x000: addi x1,x0,0
      32'h00100113,  // 0x004: addi x2,x0,1
      32'h00100193,  // 0x008: addi x3,x0,1
      32'h02f00213,  // 0x00c: addi x4,x0,47
      32'h002082b3,  // 0x010: add x5,x1,x2
      32'h00010093,  // 0x014: addi x1,x2,0
      32'h00028113,  // 0x018: addi x2,x5,0
      32'h00118193,  // 0x01c: addi x3,x3,1
      32'hfe41e8e3,  // 0x020: bltu x3,x4,next
      32'hb1192337,  // 0x024: lui x6,0xb1192
      32'h4e130313,  // 0x028: addi x6,x6,1249
      32'h00611463,  // 0x02c: bne x2,x6,wrong
      32'h0000006f,  // 0x030: jal x0,done
      32'h00100073  // 0x034: ebreak
  };

endpackage : prog_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 7: the program in memory
// -----------------------------------------------------------------------------
