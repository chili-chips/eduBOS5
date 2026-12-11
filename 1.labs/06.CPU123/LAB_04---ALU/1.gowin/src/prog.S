# SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# CPU123 lab 4: the ALU. Each of the 19 ALU instructions of RV32I at least
# once: 10 with two registers (ALUREG), 9 with an immediate (ALUIMM).
# Past the program the ROM reads 0, an illegal instruction: the CPU skips
# them, and after 256 words the program starts again.
# Make the ROM:  bash ../../../0.common/make-rom.sh "CPU123 lab 4" prog.S ROM.sv

        .text
        .globl _boot
_boot:
        addi  x1, x0, 1         # x1  = 1
        addi  x2, x1, 0         # x2  = 1
        addi  x3, x2, 0         # x3  = 1
        addi  x4, x0, 1         # x4  = 1
        sub   x3, x2, x1        # x3  = 0
        sll   x1, x1, x1        # x1  = 2
        xori  x5, x1, 0         # x5  = 2
        ori   x6, x1, 0         # x6  = 2
        andi  x7, x1, 1         # x7  = 0
        srl   x8, x1, x2        # x8  = 1
        sra   x9, x1, x2        # x9  = 1
        addi  x3, x0, -1        # x3  = -1 = 0xffffffff
        slt   x10, x3, x4       # x10 = 1: -1 < 1
        slt   x10, x4, x3       # x10 = 0
        sltu  x10, x4, x3       # x10 = 1: 1 < 0xffffffff, unsigned
        sltu  x10, x3, x4       # x10 = 0
        xor   x2, x8, x9        # x2  = 0
        or    x2, x8, x9        # x2  = 1
        add   x11, x1, x4       # x11 = 3
        and   x12, x11, x1      # x12 = 2
        slti  x13, x3, 0        # x13 = 1: -1 < 0
        sltiu x14, x4, -1       # x14 = 1: the immediate -1 is 0xffffffff, unsigned
        slli  x15, x4, 31       # x15 = 0x80000000
        srli  x16, x15, 4       # x16 = 0x08000000: 0s come in
        srai  x17, x15, 4       # x17 = 0xf8000000: the sign comes in
        sra   x18, x3, x1       # x18 = 0xffffffff: -1 >> 2, arithmetic
        srl   x19, x3, x1       # x19 = 0x3fffffff: logical
