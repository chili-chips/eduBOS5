<!--
SPDX-FileCopyrightText: 2026 Chili.CHIPS

SPDX-License-Identifier: BSD-3-Clause
-->

# FreeRTOS kernel, vendored

The [FreeRTOS kernel](https://github.com/FreeRTOS/FreeRTOS-Kernel) for eduSOC with `PLUS_RTOS`, MIT ([`kernel/LICENSE.md`](kernel/LICENSE.md), [`LICENSES/MIT.txt`](../../LICENSES/MIT.txt)).

- **Version:** tag `V11.3.3` (the latest release), commit `89592801dd8b` (2026-10-30).
- **Files:** in [`kernel/`](kernel), as upstream lays them out, unmodified, and only those the programs build:
  - the minimal kernel ([`freertos.c`](../examples/freertos.c)): `tasks.c`, `list.c`, the headers they include, and the RISC-V port, `portable/GCC/RISC-V/` (`port.c`, `portASM.S`, `portContext.h`, `portmacro.h`) with `chip_specific_extensions/RISCV_MTIME_CLINT_no_extensions` (no registers beyond RV32's);
  - the same set for [`tetris_rtos.c`](../examples/tetris_rtos.c), the game of lab 8 as three tasks;
  - for [`freertos_full.c`](../examples/freertos_full.c), which measures the options: `queue.c`, `timers.c`, `portable/MemMang/heap_4.c`, `queue.h`, `semphr.h`, `timers.h`.
- **Ours:** [`FreeRTOSConfig.h`](FreeRTOSConfig.h): the tick from eduSOC's machine timer (`csr.mtimer`, 1 MHz), static allocation only, no queues, timers or mutexes; `RTOS_FULL=1` switches those on. Why, and what each option costs: [lab 9](../../1.labs/09.TetriSaraj-RTOS/README.md). [`edusoc_rtos.h`](edusoc_rtos.h): `rtos_start()` (`mtvec` to the kernel's trap handler) and `irq_stack_used()`, the interrupts' stack measured.
- **Used by:** the examples in `RTOS_APPS` of [`6.build/Makefile`](../../6.build/Makefile), built with the kernel. The interrupts' stack is main's (`__freertos_irq_stack_top`, [`link.lds`](../link.lds)): 1 KB, `tetris_rtos` less (`RTOS_STACK`).
- **Update:** copy the same files from a newer tag, then `make -C 6.build app APP=freertos` (and `freertos_full`, `tetris_rtos`) and `bash 1.labs/09.TetriSaraj-RTOS/2.sim/run-sim.sh`.

-----------
#### End-of-Document
