# SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# CPU123 lab 6: LUI and AUIPC. Big constants (lui + addi), the address of
# the code itself (auipc), a call by auipc + jalr, as the assembler's "call"
# expands; then a loop for ever that adds 0xdeadbeef to x8: the LEDs count
# down.
# Make the ROM:  bash ../../../0.common/make-rom.sh "CPU123 lab 6" prog.S ROM.sv

        .text
        .globl _boot
_boot:                          # address
        lui   x2, 1000          # 0x00  x2 = 1000 << 12 = 0x003e8000
        auipc x3, 250           # 0x04  x3 = 0x04 + (250 << 12) = 0x000fa004
        lui   x4, 0x12345       # 0x08  x4 = 0x12345000
        addi  x4, x4, 0x678     # 0x0c  x4 = 0x12345678: lui + addi, any constant
        lui   x5, 0xdeadc       # 0x10  x5 = 0xdeadc000
        addi  x5, x5, -0x111    # 0x14  x5 = 0xdeadbeef: addi's 0xeef is negative,
                                #       so lui took 0xdeadb + 1
        auipc x1, 0             # 0x18  x1 = 0x18          -\ call func: as the
        jalr  x1, 16(x1)        # 0x1c  x1 = 0x20, go to    | assembler's "call",
                                #       0x18 + 16 = 0x28   -/ any distance
        addi  x8, x0, 0         # 0x20  x8 = 0             (back from func)
        jal   x0, loop          # 0x24  go to 0x30
func:   lui   x7, 0x80000       # 0x28  x7 = 0x80000000, the sign bit alone
        jalr  x0, 0(x1)         # 0x2c  return, to 0x20
loop:   auipc x9, 0             # 0x30  x9 = 0x30
        add   x8, x8, x5        # 0x34  x8 += 0xdeadbeef: bits 2..0 go 7, 6, 5, ...
        jalr  x0, 0(x9)         # 0x38  back to loop, by the address auipc gave
