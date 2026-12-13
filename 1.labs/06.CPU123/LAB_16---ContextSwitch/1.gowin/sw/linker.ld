/* SPDX-FileCopyrightText: 2026 Chili.CHIPS
 *
 * SPDX-License-Identifier: BSD-3-Clause
 *
 * CPU123 lab 16: where the program goes in the 8 KB memory. The code
 * first (start.S at 0, where the CPU starts), its constants and
 * variables after it, the stack at the top.
 */

MEMORY
{
  RAM (rwx) : ORIGIN = 0, LENGTH = 8K
}

ENTRY(_start)

SECTIONS
{
  .text : {
    *(.text.start)
    *(.text .text.*)
  } > RAM

  .rodata : {
    *(.rodata .rodata.* .srodata .srodata.*)
  } > RAM

  .data : {
    *(.data .data.* .sdata .sdata.*)
  } > RAM

  .bss (NOLOAD) : {
    . = ALIGN(4);
    __bss_start = .;
    *(.bss .bss.* .sbss .sbss.* COMMON)
    . = ALIGN(4);
    __bss_end = .;
  } > RAM

  __stack_top = ORIGIN(RAM) + LENGTH(RAM);
}
