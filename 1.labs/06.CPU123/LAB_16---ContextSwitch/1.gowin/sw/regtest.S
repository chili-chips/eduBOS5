# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# CPU123 lab 16: a register test task, as FreeRTOS's RegTest tasks.
#
#   void regtest(uint32_t seed, volatile uint32_t *stats)
#
# It fills every register it can (all but sp, and gp, tp: its seed and
# stats pointer) with seed + n, then checks them, again and again. The
# timer takes the CPU away at any instruction: if the context switch lost
# or mixed up a register, a check fails. stats[0] counts the rounds,
# stats[1] the errors. It never returns.

        .text
        .balign 4
        .globl regtest
regtest:
        mv    tp, a0            # x4: the seed
        mv    gp, a1            # x3: the stats
fill:
        addi  x1, tp, 1
        .irp  r, 5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
        addi  x\r, tp, \r
        .endr
check:
        addi  x30, tp, 31       # x31 first, x30 the scratch
        bne   x31, x30, error
        addi  x30, tp, 30
        # then each other register against seed + n, x31 the scratch
        .irp  r, 1,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30
        addi  x31, tp, \r
        bne   x\r, x31, error
        .endr
        lw    x31, 0(gp)        # stats[0]++: a round done
        addi  x31, x31, 1
        sw    x31, 0(gp)
        addi  x31, tp, 31       # x31 back to seed + 31
        j     check
error:
        lw    x31, 4(gp)        # stats[1]++: an error
        addi  x31, x31, 1
        sw    x31, 4(gp)
        j     fill              # all registers again
