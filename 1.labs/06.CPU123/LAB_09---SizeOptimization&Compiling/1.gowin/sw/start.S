# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# CPU123 lab 9: the start-up code, before main(). First the registers to
# 0: after S1 they hold what the program left there, and C saves some (s0,
# s1, ...) before it ever writes them. Then C needs two things: a stack (sp,
# at the end of the memory: it grows down), and its zeroed variables (.bss)
# at 0.
# Initialized variables (.data) get their values once, when the FPGA loads
# its configuration, not again at the S1 reset: a program that changes one
# starts with the changed value after S1. Keep them const (in .rodata).

        .section .text.start
        .globl _start
_start:
        .irp  r, 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
        li    x\r, 0            # x1 to x31 to 0
        .endr
        la    sp, __stack_top
        la    t0, __bss_start
        la    t1, __bss_end
1:      bgeu  t0, t1, 2f        # .bss to 0, a word at a time
        sw    zero, 0(t0)
        addi  t0, t0, 4
        j     1b
2:      call  main
3:      j     3b                # main() returned: stay here
