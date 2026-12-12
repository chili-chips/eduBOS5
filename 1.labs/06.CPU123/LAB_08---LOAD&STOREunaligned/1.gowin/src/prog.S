# SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# CPU123 lab 8: loads and stores. Every kind, at every byte offset that
# matters: byte lanes, the sign of LB and LH, and accesses that cross into
# the next word (two memory accesses). Then again, for ever: each pass
# stores the same, so each pass loads the same.
# The data: 20 bytes after the code, each byte at first 0xa0 + its offset.
# Make the memory's contents:
#   bash ../../../0.common/make-mem.sh "CPU123 lab 8" prog.S prog_pkg.sv

        .text
        .globl _boot
_boot:
        la    x10, data         # x10 = data: auipc + addi (lab 6)
        lui   x1, 0x5e72        # -\ x1 = 0x05e7270c (99034892): its bytes,
        addi  x1, x1, 0x70c     # -/ low first, 0c 27 e7 05 (little-endian)
        sw    x1, 0(x10)        # data + 0..3 = 0c 27 e7 05
        lbu   x2, 0(x10)        # x2 = 0x0000000c
        lbu   x3, 1(x10)        # x3 = 0x00000027
        lb    x4, 2(x10)        # x4 = 0xffffffe7: lb copies bit 7 up
        lbu   x5, 2(x10)        # x5 = 0x000000e7: lbu fills with 0s
        lh    x6, 2(x10)        # x6 = 0x000005e7
        lhu   x7, 0(x10)        # x7 = 0x0000270c
        sb    x1, 5(x10)        # data + 5 = 0c: one byte lane of the word
        sh    x1, 6(x10)        # data + 6..7 = 0c 27: two lanes
        lw    x8, 4(x10)        # x8 = 0x270c0ca4: a4 was there before
        # misaligned: these cross into the next word, two accesses each
        sw    x1, 9(x10)        # data + 9..12 = 0c 27 e7 05
        lw    x9, 9(x10)        # x9 = 0x05e7270c, back whole
        sh    x1, 15(x10)       # data + 15..16 = 0c 27
        lh    x11, 15(x10)      # x11 = 0x0000270c
        lh    x15, 3(x10)       # x15 = 0xffffa405: 05 a4, a4's bit 7 up
        lhu   x16, 3(x10)       # x16 = 0x0000a405
        # the words, as the stores left them
        lw    x12, 8(x10)       # x12 = 0xe7270ca8
        lw    x13, 12(x10)      # x13 = 0x0caead05
        lw    x14, 16(x10)      # x14 = 0xb3b2b127
        jal   x0, _boot         # again

        .balign 4
data:   .word 0xa3a2a1a0, 0xa7a6a5a4, 0xabaaa9a8, 0xafaeadac, 0xb3b2b1b0
