/*
 * SPDX-FileCopyrightText: 2026 Chili.CHIPS
 *
 * SPDX-License-Identifier: BSD-3-Clause
 */

/*==========================================================================
 * Linker script of the eduSOC firmware. 6.build/Makefile runs it through
 * the C preprocessor with IMEM_BYTES and DMEM_BYTES from soc_pkg.sv.
 *
 *   IMEM (0x0000_0000): the start-up code first, then the code, the
 *                       constants, and the initial values of .data
 *   DMEM (0x1000_0000): .data, .bss, and the stack at the top
 *==========================================================================*/

OUTPUT_FORMAT("elf32-littleriscv")
OUTPUT_ARCH("riscv")
ENTRY(_start)

/* main's stack: 1 KB, or what the program sets (--defsym STACK_SIZE=...) */
PROVIDE(STACK_SIZE = 0x400);

MEMORY {
  IMEM (rx) : ORIGIN = 0x00000000, LENGTH = IMEM_BYTES
  DMEM (rw) : ORIGIN = 0x10000000, LENGTH = DMEM_BYTES
}

SECTIONS {
  .text : {
    KEEP(*(.text.boot))
    *(.text .text.*)
    *(.rodata .rodata.*)
    *(.srodata .srodata.*)
    . = ALIGN(4);
  } > IMEM

  _idata_start = LOADADDR(.data);

  .data : {
    _data_start = .;
    *(.data .data.*)
    . = ALIGN(8);
    PROVIDE(__global_pointer$ = . + 0x800);
    *(.sdata .sdata.*)
    . = ALIGN(4);
    _data_end = .;
  } > DMEM AT > IMEM

  .bss (NOLOAD) : {
    _bss_start = .;
    *(.sbss .sbss.*)
    *(.bss .bss.*)
    *(COMMON)
    . = ALIGN(4);
    _bss_end = .;
  } > DMEM

  _stack_top = ORIGIN(DMEM) + LENGTH(DMEM);
  /* FreeRTOS: main's stack, the interrupts' once the scheduler runs */
  PROVIDE(__freertos_irq_stack_top = _stack_top);
  ASSERT(_bss_end + STACK_SIZE <= _stack_top, "DMEM is too small for .data, .bss and the stack")

  /DISCARD/ : {
    *(.eh_frame .eh_frame.* .eh_frame_hdr .comment .riscv.attributes)
  }
}

/* -----------------------------------------------------------------------------
 * Project:     eduSOC
 * Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
 * ---------------------------------------------------------------------------*/
