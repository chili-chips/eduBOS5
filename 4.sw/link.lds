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

 *
 * SDRAM_CODE (CPU123 lab 18, PLUS_ICACHE): the code runs from the SDRAM,
 * through the instruction cache. IMEM keeps the start-up code, the trap
 * handlers and .text.hot, the constants and the image; boot.s copies the
 * rest of the code from the image to the SDRAM's last MB (0x4070_0000)
 *
 * ICACHE_BYTES (6.build/Makefile: ICACHE=1 or SDRAM_CODE=1): the cache's
 * lines live in IMEM's top ICACHE_BYTES (icache.sv); the firmware keeps out
 *==========================================================================*/

OUTPUT_FORMAT("elf32-littleriscv")
OUTPUT_ARCH("riscv")
ENTRY(_start)

/* main's stack: 1 KB, or what the program sets (--defsym STACK_SIZE=...) */
PROVIDE(STACK_SIZE = 0x400);

MEMORY {
  IMEM (rx) : ORIGIN = 0x00000000, LENGTH = IMEM_BYTES
  DMEM (rw) : ORIGIN = 0x10000000, LENGTH = DMEM_BYTES
#if SDRAM_CODE
  SDRAM (rx) : ORIGIN = 0x40700000, LENGTH = 0x100000
#endif
}

SECTIONS {
  .text : {
    KEEP(*(.text.boot))
#if SDRAM_CODE
    *(.text.hot .text.hot.*)
    *(.text.*_handler)  /* the trap handlers: FreeRTOS's, irq.c's */
#else
    *(.text .text.*)
#endif
    *(.rodata .rodata.*)
    *(.srodata .srodata.*)
    . = ALIGN(4);
  } > IMEM

#if SDRAM_CODE
  .text.sdram : {
    _sdram_code_start = .;
    *(.text .text.*)
    . = ALIGN(4);
    _sdram_code_end = .;
  } > SDRAM AT > IMEM
  _sdram_code_load = LOADADDR(.text.sdram);
#endif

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
  /* the image's end in IMEM: the code, the constants, .data's initial values */
  _imem_end = LOADADDR(.data) + SIZEOF(.data);
  ASSERT(_imem_end <= ORIGIN(IMEM) + IMEM_BYTES - ICACHE_BYTES,
         "IMEM is too small: the image runs into its top KB, the instruction cache's lines (PLUS_ICACHE)")

  /DISCARD/ : {
    *(.eh_frame .eh_frame.* .eh_frame_hdr .comment .riscv.attributes)
  }
}

/* -----------------------------------------------------------------------------
 * Project:     eduSOC
 * Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
 * ---------------------------------------------------------------------------*/
