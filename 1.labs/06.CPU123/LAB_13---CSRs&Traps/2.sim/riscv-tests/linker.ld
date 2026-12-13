/* SPDX-FileCopyrightText: 2026 Chili.CHIPS
 *
 * SPDX-License-Identifier: BSD-3-Clause
 *
 * CPU123 lab 13: one riscv-tests test in the chip's 8 KB memory: its
 * code from address 0 (_start, at the front of .text.init, where the CPU
 * starts), its data after it.
 */

MEMORY
{
  RAM (rwx) : ORIGIN = 0, LENGTH = 8K
}

ENTRY(_start)

SECTIONS
{
  .text : { *(.text.init) *(.text .text.*) } > RAM
  .data : { *(.data .data.* .sdata .sdata.* .rodata .rodata.*) } > RAM
  .bss : { *(.bss .bss.* .sbss .sbss.*) } > RAM
}
