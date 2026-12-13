# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# CPU123 lab 13: the start-up code, and the trap handler's entry.
#
# _start, as in lab 9: the registers to 0, the stack pointer, .bss to 0,
# then main(). One more step: mtvec = trap_entry, so every trap comes here.
#
# trap_entry: the CPU jumps here on a trap, with mepc, mcause and mtval
# set. The code that trapped must never notice: every register it had
# goes onto the stack (a frame of 32 words: frame[n] holds xn; frame[0]
# is free, frame[2] holds sp as it was), then the C handler,
# trap_handler(frame), which may change the frame (a system call's return
# value) and mepc (where to go back); then every register back, and mret.

        .section .text.start
        .globl _start
_start:
        .irp  r, 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
        li    x\r, 0            # x1 to x31 to 0
        .endr
        la    sp, __stack_top
        la    t0, trap_entry    # every trap: to trap_entry
        csrw  mtvec, t0
        la    t0, __bss_start
        la    t1, __bss_end
1:      bgeu  t0, t1, 2f        # .bss to 0, a word at a time
        sw    zero, 0(t0)
        addi  t0, t0, 4
        j     1b
2:      call  main
3:      j     3b                # main() returned: stay here

        .text
        .balign 4               # mtvec: a multiple of 4
        .globl trap_entry
trap_entry:
        addi  sp, sp, -128      # the frame: 32 words
        sw    x1, 4(sp)
        .irp  r, 3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
        sw    x\r, (\r * 4)(sp)
        .endr
        addi  t0, sp, 128       # sp as it was
        sw    t0, 8(sp)
        mv    a0, sp
        call  trap_handler      # trap_handler(frame)
        lw    x1, 4(sp)
        .irp  r, 3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
        lw    x\r, (\r * 4)(sp)
        .endr
        addi  sp, sp, 128
        mret                    # back to mepc
