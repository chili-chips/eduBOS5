// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// The BIOS jumps to a booted image here: its address is in a3 (x13).

	.section .text, "ax", @progbits
	.global boot_helper
boot_helper:
	jr x13
