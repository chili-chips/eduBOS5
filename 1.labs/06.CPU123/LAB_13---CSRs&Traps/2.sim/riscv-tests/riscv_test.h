// See LICENSE for license details.
//
// CPU123 lab 13: the test environment of riscv-tests (env/p/riscv_test.h,
// the macros every test calls), for the lab's CPU: RV32I with Zicsr and
// machine-mode traps, one 8 KB memory from address 0. As env/p, but:
//  - the test starts at address 0 (_start, at the front of .text.init)
//  - the end: as env/p, the test sets TESTNUM (gp) to 1 (pass) or
//    TESTNUM * 2 + 1 (fail) and makes an ECALL; trap_vector then writes it
//    to TOHOST, 0x8000_0008 in the chip's I/O region (the bench watches
//    for it; env/p writes its tohost variable, which a host polls), and
//    waits in a loop
//  - setting up the CPU: the registers to 0, mtvec, mstatus to 0, then
//    MRET into the test, as env/p. Not the PMP, satp, mnstatus, medeleg,
//    mideleg: this CPU has none of them (env/p skips each one that traps)
// trap_vector: an ECALL is the end of the test; another trap goes to the
// test's own mtvec_handler, if it has one; else the test fails with
// TESTNUM | 1337.

#ifndef CPU123_RISCV_TEST_H
#define CPU123_RISCV_TEST_H

#include "encoding.h"

#define TOHOST 0x80000008

#define RVTEST_RV32M .macro init; .endm
#define RVTEST_RV64M RVTEST_RV32M
#define RVTEST_RV32S RVTEST_RV32M
#define RVTEST_RV64S RVTEST_RV32M
#define RVTEST_RV32U RVTEST_RV32M
#define RVTEST_RV64U RVTEST_RV32M

#define TESTNUM gp

#define RVTEST_CODE_BEGIN                                               \
        .section .text.init;                                            \
        .align  6;                                                      \
        .weak mtvec_handler;                                            \
        .globl _start;                                                  \
_start:                                                                 \
        j reset_vector;                                                 \
        .align 2;                                                       \
trap_vector:                                                            \
        /* an ECALL: the test is over (TESTNUM says how) */             \
        csrr t5, mcause;                                                \
        li t6, CAUSE_MACHINE_ECALL;                                     \
        beq t5, t6, write_tohost;                                       \
        /* if the test has an mtvec_handler, jump to it */              \
        la t5, mtvec_handler;                                           \
        beqz t5, other_exception;                                       \
        jr t5;                                                          \
other_exception:                                                        \
        ori TESTNUM, TESTNUM, 1337;                                     \
write_tohost:                                                           \
        li t5, TOHOST;                                                  \
        sw TESTNUM, 0(t5);                                              \
1:      j 1b;                                                           \
reset_vector:                                                           \
        li x1, 0;  li x2, 0;  li x3, 0;  li x4, 0;  li x5, 0;  li x6, 0;  \
        li x7, 0;  li x8, 0;  li x9, 0;  li x10, 0; li x11, 0; li x12, 0; \
        li x13, 0; li x14, 0; li x15, 0; li x16, 0; li x17, 0; li x18, 0; \
        li x19, 0; li x20, 0; li x21, 0; li x22, 0; li x23, 0; li x24, 0; \
        li x25, 0; li x26, 0; li x27, 0; li x28, 0; li x29, 0; li x30, 0; \
        li x31, 0;                                                      \
        la t0, trap_vector;                                             \
        csrw mtvec, t0;                                                 \
        csrwi mstatus, 0;                                               \
        init;                                                           \
        la t0, 1f;                                                      \
        csrw mepc, t0;                                                  \
        csrr a0, mhartid;                                               \
        mret;                                                           \
1:

#define RVTEST_CODE_END unimp

#define RVTEST_PASS                                                     \
        fence;                                                          \
        li TESTNUM, 1;                                                  \
        li a7, 93;                                                      \
        li a0, 0;                                                       \
        ecall

#define RVTEST_FAIL                                                     \
        fence;                                                          \
1:      beqz TESTNUM, 1b;                                               \
        sll TESTNUM, TESTNUM, 1;                                        \
        or TESTNUM, TESTNUM, 1;                                         \
        li a7, 93;                                                      \
        addi a0, TESTNUM, 0;                                            \
        ecall

#define EXTRA_DATA
#define RVTEST_DATA_BEGIN .balign 4;
#define RVTEST_DATA_END

#endif
