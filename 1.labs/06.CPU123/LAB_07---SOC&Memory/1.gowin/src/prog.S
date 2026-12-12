# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# CPU123 lab 7: the program now lives in memory. Fibonacci: each number is
# the sum of the two before it, up to F(47) = 2971215073, the last that
# fits 32 bits. Then it checks the result, and waits there for ever.
# Make the memory's contents:
#   bash ../../../0.common/make-mem.sh "CPU123 lab 7" prog.S prog_pkg.sv

        .text
        .globl _boot
_boot:                          # address
        addi x1, x0, 0          # 0x00  x1 = a = F(0) = 0
        addi x2, x0, 1          # 0x04  x2 = b = F(1) = 1
        addi x3, x0, 1          # 0x08  x3 = n = 1: b is F(n)
        addi x4, x0, 47         # 0x0c  x4 = 47, the last n
next:   add  x5, x1, x2         # 0x10  x5 = F(n + 1)
        addi x1, x2, 0          # 0x14  a = b
        addi x2, x5, 0          # 0x18  b = F(n + 1)
        addi x3, x3, 1          # 0x1c  n = n + 1
        bltu x3, x4, next       # 0x20  until n = 47
        lui  x6, 0xb1192        # 0x24  x6 = 0xb1192000   -\ F(47) =
        addi x6, x6, 0x4e1      # 0x28  x6 = 0xb11924e1   -/ 2971215073
        bne  x2, x6, wrong      # 0x2c  b is not F(47): go to wrong
done:   jal  x0, done           # 0x30  right: wait here for ever
wrong:  ebreak                  # 0x34  SYSTEM: all LEDs off
