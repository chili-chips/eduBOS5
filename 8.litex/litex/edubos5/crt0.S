// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// eduBOS5's start-up for the LiteX BIOS. No traps and no interrupts:
// the BIOS polls. No CSR instruction either, as eduBOS5 halts on one
// without PLUS_RTOS.

	.section .text, "ax", @progbits
	.global _start
_start:
	la sp, _fstack

	// .data: copy its image from ROM
	la t0, _fdata
	la t1, _edata
	la t2, _fdata_rom
1:	beq t0, t1, 2f
	lw t3, 0(t2)
	sw t3, 0(t0)
	addi t0, t0, 4
	addi t2, t2, 4
	j 1b
2:
	// .bss: clear it
	la t0, _fbss
	la t1, _ebss
3:	beq t0, t1, 4f
	sw zero, 0(t0)
	addi t0, t0, 4
	j 3b
4:
	call litex_startup_init
	call main
5:	j 5b
