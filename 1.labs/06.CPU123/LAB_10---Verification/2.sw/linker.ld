/* SPDX-FileCopyrightText: 2026 Chili.CHIPS
 *
 * SPDX-License-Identifier: BSD-3-Clause
 *
 * CPU123 lab 10: one riscv-tests test in lab 9's 8 KB memory: its code
 * from address 0 (_start, where the CPU starts), its data after it.
 */

MEMORY
{
  RAM (rwx) : ORIGIN = 0, LENGTH = 8K
}

ENTRY(_start)

SECTIONS
{
  .text : { *(.text .text.*) } > RAM
  .data : { *(.data .data.* .sdata .sdata.* .rodata .rodata.*) } > RAM
  .bss : { *(.bss .bss.* .sbss .sbss.*) } > RAM
}
