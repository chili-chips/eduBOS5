// See LICENSE for license details.
//
// CPU123 lab 10: the test environment of riscv-tests (its env/p, the
// macros every test calls), for lab 9's CPU: RV32I, no CSRs, no traps, one
// 8 KB memory from address 0.
//  - the test starts at address 0, where the CPU starts after reset
//  - TESTNUM is gp (x3), as in riscv-tests: the number of the test case
//    being run
//  - the end: a word to TOHOST, 0x8000_0008 in lab 9's I/O region (the
//    chip ignores it; the bench watches for it): 1 passed; a failure
//    writes TESTNUM * 2 + 1, the case that failed. Then the CPU waits in a
//    loop. riscv-tests' own env writes the same values to its tohost
//    variable, and a host polls it.

#ifndef CPU123_RISCV_TEST_H
#define CPU123_RISCV_TEST_H

#define TOHOST 0x80000008

#define RVTEST_RV32U .option norvc;
#define RVTEST_RV64U RVTEST_RV32U

#define TESTNUM gp

#define RVTEST_CODE_BEGIN \
        .text;            \
        .globl _start;    \
_start:

#define RVTEST_CODE_END

#define RVTEST_PASS        \
        li   a0, TOHOST;   \
        li   a1, 1;        \
        sw   a1, 0(a0);    \
1:      j    1b;

#define RVTEST_FAIL              \
1:      beqz TESTNUM, 1b;        \
        slli a1, TESTNUM, 1;     \
        ori  a1, a1, 1;          \
        li   a0, TOHOST;         \
        sw   a1, 0(a0);          \
1:      j    1b;

#define RVTEST_DATA_BEGIN .balign 4;
#define RVTEST_DATA_END

#endif
