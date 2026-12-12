# SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# CPU123 lab 5: jumps and branches. A jump forward, a jump back, then each
# beq taken once, then the other five branches in a loop for ever.
# Make the ROM:  bash ../../../0.common/make-rom.sh "CPU123 lab 5" prog.S ROM.sv

        .text
        .globl _boot
_boot:                          # address
        addi x1, x0, 1          # 0x00  x1 = 1
        addi x2, x0, 1          # 0x04  x2 = 1
        jal  x3, label1         # 0x08  x3 = 0x0c, go to 0x14
back:   addi x5, x0, 1          # 0x0c  x5 = 1        (jalr comes back here)
        beq  x1, x2, label2     # 0x10  1 == 1: taken, go to 0x1c
label1: addi x7, x3, -2         # 0x14  x7 = 0x0a
        jalr x4, 2(x7)          # 0x18  x4 = 0x1c, go to x7 + 2 = 0x0c
label2: bne  x0, x1, label3     # 0x1c  0 != 1: taken
        addi x0, x0, 0          # 0x20  nop: skipped
label3: blt  x0, x1, label4     # 0x24  0 < 1: taken
        addi x0, x0, 0          # 0x28  nop: skipped
label4: bltu x0, x1, label5     # 0x2c  0 < 1: taken
        addi x0, x0, 0          # 0x30  nop: skipped
label5: bge  x1, x0, label6     # 0x34  1 >= 0: taken
        addi x0, x0, 0          # 0x38  nop: skipped
label6: bgeu x1, x0, label7     # 0x3c  1 >= 0: taken
        addi x0, x0, 0          # 0x40  nop: skipped
label7: jalr x6, 0(x4)          # 0x44  x6 = 0x48, go to x4 = 0x1c: for ever
