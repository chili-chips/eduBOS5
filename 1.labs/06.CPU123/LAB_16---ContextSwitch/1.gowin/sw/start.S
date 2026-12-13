# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# CPU123 lab 16: the start-up code, and the context switch.
#
# _start: as lab 13 (registers to 0, the stack, .bss to 0, mtvec), then
# main(), which makes the tasks and starts the first one.
#
# trap_entry: a trap or an interrupt stops the running task. All of its
# registers go onto its own stack, a frame of 32 words: frame[0] mepc
# (where it stopped), frame[n] register xn (frame[2], sp, is not stored:
# the frame's address tells it). Then the C handler,
#   uint32_t *trap_handler(uint32_t *frame)
# which returns the frame of the task to run next: the same one, or
# another's. Its registers come back from that frame, mepc too, and mret
# goes on with that task, where it stopped.
#
# task_start(frame): the first task, from the frame main() made for it.

        .section .text.start
        .globl _start
_start:
        .irp  r, 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
        li    x\r, 0
        .endr
        la    sp, __stack_top
        la    t0, trap_entry
        csrw  mtvec, t0
        la    t0, __bss_start
        la    t1, __bss_end
1:      bgeu  t0, t1, 2f
        sw    zero, 0(t0)
        addi  t0, t0, 4
        j     1b
2:      call  main
3:      j     3b

        .text
        .balign 4
        .globl trap_entry
trap_entry:
        addi  sp, sp, -128      # the frame, on the stopped task's stack
        sw    x1, 4(sp)
        .irp  r, 3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
        sw    x\r, (\r * 4)(sp)
        .endr
        csrr  t0, mepc          # (t0 is saved: free to use)
        sw    t0, 0(sp)
        mv    a0, sp
        call  trap_handler      # a0: the frame of the task to run next
        mv    sp, a0
        # fall through

        .globl task_start
task_start:                     # a0: a frame; its task goes on (or starts)
        mv    sp, a0
        lw    t0, 0(sp)
        csrw  mepc, t0
        lw    x1, 4(sp)
        .irp  r, 3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
        lw    x\r, (\r * 4)(sp)
        .endr
        addi  sp, sp, 128       # its sp, as it was
        mret                    # to mepc; MIE = MPIE: interrupts on again
