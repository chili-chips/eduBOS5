# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause

#==========================================================================
# fence.i (Zifencei) on the instruction cache (run-icache.sh, CPU123 lab
# 18), in lab 10's test style: the program calls f, then writes new code
# over f, runs fence.i, and calls f again. A cache that keeps f's old line
# returns the old value: the test fails. Test 5 patches the word right after
# a fence.i, in the same line: the sweep must not leave its old copy.
#==========================================================================

#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV32U
RVTEST_CODE_BEGIN

  # 2: f as built returns 1 (and its line is now in the cache)
  li    TESTNUM, 2
  jal   ra, f
  li    t0, 1
  bne   a0, t0, fail

  # 3: f's first instruction becomes "li a0, 2"; fence.i; f returns 2
  li    TESTNUM, 3
  la    t1, f
  li    t2, 0x00200513   # addi a0, x0, 2
  sw    t2, 0(t1)
  fence.i
  jal   ra, f
  li    t0, 2
  bne   a0, t0, fail

  # 4: once more, "li a0, 3": f's new line goes too
  li    TESTNUM, 4
  li    t2, 0x00300513   # addi a0, x0, 3
  sw    t2, 0(t1)
  fence.i
  jal   ra, f
  li    t0, 3
  bne   a0, t0, fail

  # 5: g = "fence.i; li a0, 4; ret", its line cached; patch its li to 5 and call
  # it: the word after fence.i must come from the SDRAM, not the old line
  li    TESTNUM, 5
  jal   ra, g
  li    t0, 4
  bne   a0, t0, fail
  la    t1, g
  li    t2, 0x00500513   # addi a0, x0, 5
  sw    t2, 4(t1)
  jal   ra, g
  li    t0, 5
  bne   a0, t0, fail

  TEST_PASSFAIL

  .balign 16           # f: its own line
  .option push
  .option norvc        # 4-byte instructions: the store replaces one
f:
  li    a0, 1
  ret
  .option pop

  .balign 8
  .option push
  .option norvc
g:
  fence.i
  li    a0, 4
  ret
  .option pop

RVTEST_CODE_END
