// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 9: the program, as the start-up contents of the memory, from
//   address 0. Written by 0.common/make-mem.sh from 1.gowin/sw/main.c (sw/build.sh): edit
//   that, then run it again.
//==========================================================================

package prog_pkg;

  localparam int PROG_WORDS = 106;

  localparam logic [31:0] PROG[PROG_WORDS] = '{
      32'h00000093,  // 0x000: addi x1,x0,0
      32'h00000113,  // 0x004: addi x2,x0,0
      32'h00000193,  // 0x008: addi x3,x0,0
      32'h00000213,  // 0x00c: addi x4,x0,0
      32'h00000293,  // 0x010: addi x5,x0,0
      32'h00000313,  // 0x014: addi x6,x0,0
      32'h00000393,  // 0x018: addi x7,x0,0
      32'h00000413,  // 0x01c: addi x8,x0,0
      32'h00000493,  // 0x020: addi x9,x0,0
      32'h00000513,  // 0x024: addi x10,x0,0
      32'h00000593,  // 0x028: addi x11,x0,0
      32'h00000613,  // 0x02c: addi x12,x0,0
      32'h00000693,  // 0x030: addi x13,x0,0
      32'h00000713,  // 0x034: addi x14,x0,0
      32'h00000793,  // 0x038: addi x15,x0,0
      32'h00000813,  // 0x03c: addi x16,x0,0
      32'h00000893,  // 0x040: addi x17,x0,0
      32'h00000913,  // 0x044: addi x18,x0,0
      32'h00000993,  // 0x048: addi x19,x0,0
      32'h00000a13,  // 0x04c: addi x20,x0,0
      32'h00000a93,  // 0x050: addi x21,x0,0
      32'h00000b13,  // 0x054: addi x22,x0,0
      32'h00000b93,  // 0x058: addi x23,x0,0
      32'h00000c13,  // 0x05c: addi x24,x0,0
      32'h00000c93,  // 0x060: addi x25,x0,0
      32'h00000d13,  // 0x064: addi x26,x0,0
      32'h00000d93,  // 0x068: addi x27,x0,0
      32'h00000e13,  // 0x06c: addi x28,x0,0
      32'h00000e93,  // 0x070: addi x29,x0,0
      32'h00000f13,  // 0x074: addi x30,x0,0
      32'h00000f93,  // 0x078: addi x31,x0,0
      32'h00002117,  // 0x07c: auipc x2,0x2
      32'hf8410113,  // 0x080: addi x2,x2,-124
      32'h00000297,  // 0x084: auipc x5,0x0
      32'h12428293,  // 0x088: addi x5,x5,292
      32'h00000317,  // 0x08c: auipc x6,0x0
      32'h15c30313,  // 0x090: addi x6,x6,348
      32'h0062f863,  // 0x094: bgeu x5,x6,a4
      32'h0002a023,  // 0x098: sw x0,0(x5)
      32'h00428293,  // 0x09c: addi x5,x5,4
      32'hff5ff06f,  // 0x0a0: jal x0,94
      32'h00000097,  // 0x0a4: auipc x1,0x0
      32'h028080e7,  // 0x0a8: jalr x1,40(x1)
      32'h0000006f,  // 0x0ac: jal x0,ac
      32'h800007b7,  // 0x0b0: lui x15,0x80000
      32'h0047a683,  // 0x0b4: lw x13,4(x15)
      32'h00478793,  // 0x0b8: addi x15,x15,4
      32'h0007a703,  // 0x0bc: lw x14,0(x15)
      32'h40d70733,  // 0x0c0: sub x14,x14,x13
      32'hfea76ce3,  // 0x0c4: bltu x14,x10,bc
      32'h00008067,  // 0x0c8: jalr x0,0(x1)
      32'hfe010113,  // 0x0cc: addi x2,x2,-32
      32'h00912a23,  // 0x0d0: sw x9,20(x2)
      32'h000004b7,  // 0x0d4: lui x9,0x0
      32'h00112e23,  // 0x0d8: sw x1,28(x2)
      32'h00812c23,  // 0x0dc: sw x8,24(x2)
      32'h01212823,  // 0x0e0: sw x18,16(x2)
      32'h01312623,  // 0x0e4: sw x19,12(x2)
      32'h01412423,  // 0x0e8: sw x20,8(x2)
      32'h01512223,  // 0x0ec: sw x21,4(x2)
      32'h00200793,  // 0x0f0: addi x15,x0,2
      32'h1a848493,  // 0x0f4: addi x9,x9,424
      32'h03f00613,  // 0x0f8: addi x12,x0,63
      32'h00100593,  // 0x0fc: addi x11,x0,1
      32'h04000693,  // 0x100: addi x13,x0,64
      32'h00f48733,  // 0x104: add x14,x9,x15
      32'h00074703,  // 0x108: lbu x14,0(x14)
      32'h08070263,  // 0x10c: beq x14,x0,190
      32'h00178793,  // 0x110: addi x15,x15,1
      32'hfed798e3,  // 0x114: bne x15,x13,104
      32'h80000937,  // 0x118: lui x18,0x80000
      32'h04000a13,  // 0x11c: addi x20,x0,64
      32'h00100993,  // 0x120: addi x19,x0,1
      32'h00500a93,  // 0x124: addi x21,x0,5
      32'h00200413,  // 0x128: addi x8,x0,2
      32'h008487b3,  // 0x12c: add x15,x9,x8
      32'h0007c783,  // 0x130: lbu x15,0(x15)
      32'h00079a63,  // 0x134: bne x15,x0,148
      32'h00892023,  // 0x138: sw x8,0(x18)
      32'h1f400513,  // 0x13c: addi x10,x0,500
      32'h00000097,  // 0x140: auipc x1,0x0
      32'hf70080e7,  // 0x144: jalr x1,-144(x1)
      32'h00140413,  // 0x148: addi x8,x8,1
      32'hff4410e3,  // 0x14c: bne x8,x20,12c
      32'h00000413,  // 0x150: addi x8,x0,0
      32'h008997b3,  // 0x154: sll x15,x19,x8
      32'h00f92023,  // 0x158: sw x15,0(x18)
      32'h06400513,  // 0x15c: addi x10,x0,100
      32'h00140413,  // 0x160: addi x8,x8,1
      32'h00000097,  // 0x164: auipc x1,0x0
      32'hf4c080e7,  // 0x168: jalr x1,-180(x1)
      32'hff5414e3,  // 0x16c: bne x8,x21,154
      32'h008997b3,  // 0x170: sll x15,x19,x8
      32'h00f92023,  // 0x174: sw x15,0(x18)
      32'h06400513,  // 0x178: addi x10,x0,100
      32'hfff40413,  // 0x17c: addi x8,x8,-1
      32'h00000097,  // 0x180: auipc x1,0x0
      32'hf30080e7,  // 0x184: jalr x1,-208(x1)
      32'hfe0414e3,  // 0x188: bne x8,x0,170
      32'hf9dff06f,  // 0x18c: jal x0,128
      32'h00179713,  // 0x190: slli x14,x15,0x1
      32'hf6e66ee3,  // 0x194: bltu x12,x14,110
      32'h00e48533,  // 0x198: add x10,x9,x14
      32'h00b50023,  // 0x19c: sb x11,0(x10)
      32'h00f70733,  // 0x1a0: add x14,x14,x15
      32'hff1ff06f  // 0x1a4: jal x0,194
  };

endpackage : prog_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 9: the program in memory
// -----------------------------------------------------------------------------
