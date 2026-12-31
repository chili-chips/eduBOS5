# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause

#==========================================================================
# Start-up code of the eduSOC firmware: a minimal C run time.
#   1. set sp (the top of DMEM) and gp
#   2. copy the initial values of .data from IMEM (after the code and the
#      constants: link.lds) to DMEM
#   3. clear .bss
#   4. SDRAM_CODE (link.lds): copy the code from IMEM to the SDRAM
#   5. call main; if it returns, wait
# eduBOS5 starts at address 0, so this file must be first in IMEM (link.lds
# puts .text.boot first). Its registers are 0 only at power-up: after the
# UART loader's reset they keep their old values, so this code sets each
# one it uses.
#==========================================================================

.section .text.boot
.global  _start

_start:
  # sp and gp first, not relaxed. The linker turns a later la of an
  # address near __global_pointer$ (_bss_start) into an addi from gp,
  # so gp must hold its value by then.
  .option push
  .option norelax
  la    sp, _stack_top
  la    gp, __global_pointer$
  .option pop

  # .data: from its load address in IMEM to DMEM
  la    a0, _idata_start
  la    a1, _data_start
  la    a2, _data_end
  bge   a1, a2, 2f
1:
  lw    a3, 0(a0)
  sw    a3, 0(a1)
  addi  a0, a0, 4
  addi  a1, a1, 4
  blt   a1, a2, 1b
2:
  # .bss: zeros
  la    a0, _bss_start
  la    a1, _bss_end
  bge   a0, a1, 4f
3:
  sw    zero, 0(a0)
  addi  a0, a0, 4
  blt   a0, a1, 3b
4:
.ifdef SDRAM_CODE  # make SDRAM_CODE=1: the assembler's --defsym
  la    a0, _sdram_code_load
  la    a1, _sdram_code_start
  la    a2, _sdram_code_end
  bge   a1, a2, 7f
6:
  lw    a3, 0(a0)
  sw    a3, 0(a1)
  addi  a0, a0, 4
  addi  a1, a1, 4
  blt   a1, a2, 6b
7:
.endif
  call  main
5:
  j     5b

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
