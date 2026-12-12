// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 8: the program, as the start-up contents of the memory, from
//   address 0. Written by 0.common/make-mem.sh from prog.S: edit
//   that, then run it again.
//==========================================================================

package prog_pkg;

  localparam int PROG_WORDS = 29;

  localparam logic [31:0] PROG[PROG_WORDS] = '{
      32'h00000517,  // 0x000: auipc x10,0x0
      32'h06050513,  // 0x004: addi x10,x10,96
      32'h05e720b7,  // 0x008: lui x1,0x5e72
      32'h70c08093,  // 0x00c: addi x1,x1,1804
      32'h00152023,  // 0x010: sw x1,0(x10)
      32'h00054103,  // 0x014: lbu x2,0(x10)
      32'h00154183,  // 0x018: lbu x3,1(x10)
      32'h00250203,  // 0x01c: lb x4,2(x10)
      32'h00254283,  // 0x020: lbu x5,2(x10)
      32'h00251303,  // 0x024: lh x6,2(x10)
      32'h00055383,  // 0x028: lhu x7,0(x10)
      32'h001502a3,  // 0x02c: sb x1,5(x10)
      32'h00151323,  // 0x030: sh x1,6(x10)
      32'h00452403,  // 0x034: lw x8,4(x10)
      32'h001524a3,  // 0x038: sw x1,9(x10)
      32'h00952483,  // 0x03c: lw x9,9(x10)
      32'h001517a3,  // 0x040: sh x1,15(x10)
      32'h00f51583,  // 0x044: lh x11,15(x10)
      32'h00351783,  // 0x048: lh x15,3(x10)
      32'h00355803,  // 0x04c: lhu x16,3(x10)
      32'h00852603,  // 0x050: lw x12,8(x10)
      32'h00c52683,  // 0x054: lw x13,12(x10)
      32'h01052703,  // 0x058: lw x14,16(x10)
      32'hfa5ff06f,  // 0x05c: jal x0,_boot
      32'ha3a2a1a0,  // 0x060: .word 0xa3a2a1a0
      32'ha7a6a5a4,  // 0x064: .word 0xa7a6a5a4
      32'habaaa9a8,  // 0x068: .word 0xabaaa9a8
      32'hafaeadac,  // 0x06c: .word 0xafaeadac
      32'hb3b2b1b0  // 0x070: .word 0xb3b2b1b0
  };

endpackage : prog_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 8: the program in memory
// -----------------------------------------------------------------------------
