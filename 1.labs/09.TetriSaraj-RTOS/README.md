[< Prev: 8. TetriSaraj on bare metal](../08.TetriSaraj-Bare/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# TetriSaraj on an RTOS (WIP)

In 1997 Mars Pathfinder kept resetting itself on Mars. The cause was a classic real-time bug, priority inversion, and the fix was uploaded from Earth. This lab is where you meet that kind of bug, on a much smaller planet.

**What you'll build:** the game of [08.TetriSaraj-Bare](../08.TetriSaraj-Bare), ported to [FreeRTOS](https://www.freertos.org). Same hardware, same game. What changes is how you think about the program.

**Where it lives:** an RTOS runs inside car engine controllers, drones, smartwatches and spacecraft: anywhere an answer that comes late is a wrong answer. Pathfinder ran VxWorks; FreeRTOS is the free one you can read line by line.

**Status:** FreeRTOS runs on eduSOC: [`freertos.c`](../../4.sw/examples/freertos.c), two tasks, and the game as three tasks, [`tetris_rtos.c`](../../4.sw/examples/tetris_rtos.c), which passes lab 8's checks, unchanged. Both run in the bench on Verilator and JanusHDL; not yet on the board.

## From bare metal to an RTOS

| | Bare metal (lab 8) | RTOS (this lab) |
|---|---|---|
| structure | one `for (;;)` loop does everything, in turn | tasks, each with one job and its own loop |
| who decides what runs | your loop's order | the scheduler, by priority |
| waiting | busy-wait: `delay_us()`, polling a flag | block: `vTaskDelay()`, wait on a notification; the CPU runs something else |
| timing | "fast enough" if the loop is short | a period per task, its worst case you can analyse |
| sharing data | global variables | notifications, queues; a mutex where data must be shared |
| an event | checked when the loop gets there | wakes the task waiting for it |
| memory | one stack | a stack per task: size each one |
| new bugs | a long branch slows everything | race conditions, priority inversion, a stack too small, deadlock |

The mindset: stop asking "what does my loop do next?" and ask "who waits for what, and how soon must they answer?"

## How FreeRTOS runs on eduBOS5

FreeRTOS [V11.3.3](../../4.sw/freertos/README.md), its RISC-V port, unmodified. eduBOS5's [`PLUS_RTOS`](../../2.rtl/2.eduBOS5/README.md#plus_rtos-what-freertos-needs) gives the port what it needs, and eduSOC adds the [machine timer](../../6.build/README.md#interrupts-plus_rtos):

| The port needs | eduBOS5 / eduSOC gives |
|---|---|
| one place for every trap | `mtvec` = `freertos_risc_v_trap_handler` (`portASM.S`) |
| a task gives up the CPU | `ecall`: `mcause` 11 |
| the tick | `mtime >= mtimecmp`: the timer interrupt, `mcause` `0x8000_0007`; `mtime` counts microseconds |
| back into a task | `mret`: to `mepc`, interrupts as `MPIE` kept them |
| interrupts off in the kernel | `mstatus.MIE`, cleared on a trap entry |
| a device's interrupt | the UART's byte: `mcause` `0x8000_000B`, to `freertos_risc_v_application_interrupt_handler` |

**The trap handler.** Every trap lands in `freertos_risc_v_trap_handler`. It pushes the task's 31 words onto the task's own stack (`x1`, `x5`-`x31`, `mstatus`, `mepc`, the critical-section count), saves that stack pointer in the task's control block (TCB), and moves to the interrupts' stack (main's, at the top of DMEM). Then it looks at `mcause`.

**The tick.** For `0x8000_0007` it moves `mtimecmp` one tick on (`hi` all ones, `lo`, then `hi`: never below the old value in between), then calls `xTaskIncrementTick()`. If that woke a task of higher priority, or another task of the same priority is ready (time slicing), it calls `vTaskSwitchContext()`. 1 tick = 1 ms: `configCPU_CLOCK_HZ` is `mtime`'s 1 MHz, not the CPU's 108 MHz.

**A context switch.** `vTaskSwitchContext()` only changes `pxCurrentTCB`, the pointer to the running task. On the way out the handler loads the stack pointer from the new TCB, pops that task's 31 words, writes `mepc` and returns with `mret`. The CPU is now in the other task, where it was when that task last stopped. `taskYIELD()` does the same through `ecall`.

**Memory: static only.** Every task's stack and TCB is an array in [`freertos.c`](../../4.sw/examples/freertos.c), so the linker counts them, and a program that does not fit fails to build. No heap, no `malloc`.

The settings: [`FreeRTOSConfig.h`](../../4.sw/freertos/FreeRTOSConfig.h).

## The demo: two tasks

[`freertos.c`](../../4.sw/examples/freertos.c): `blink` turns LED0 on or off every 2 ticks (2 ms). `print` prints each change. A line takes the UART over 2 ms, so the tick takes the CPU from `print` in the middle of a line, runs `blink` on time and gives the CPU back. The LED keeps its 2 ms while the text comes out. A byte from the PC goes the same way: its interrupt notes it and wakes `print`.

The two tasks share no queue: a task notification counts the events (`xTaskNotifyGive()`, `ulTaskNotifyTake()`), and each event's data waits in a variable with one writer. A queue would carry the data too, but costs 2.5 KB of code ([below](#the-options)).

```
freertos: FreeRTOS V11.3.3, two tasks
freertos: send a byte
freertos: got 52
freertos: tick 3: LED0 on
freertos: tick 5: LED0 off
...
freertos: costs: tick 602 cycles, a yield switch 501, a tick switch 759
freertos: stacks used, in words: blink 57, print 57 of 72; idle 33 of 48; interrupts and main 25 of 256
freertos: pass
```

## Memory

`freertos.c` and the minimal kernel, against eduSOC's 16 KB IMEM and 4 KB DMEM (the link map, bytes):

| | IMEM | DMEM |
|---|---|---|
| the kernel: `tasks.c`, `list.c`, the port (with the trap handler's 256-byte alignment) | 4792 | 484 (the idle task's TCB and 192-byte stack in it) |
| the demo: two tasks, the cost measurements, the console | 2157 | 780: 2 stacks of 72 words (288 bytes), 2 TCBs of 72 bytes |
| start-up, `string.c`, `.data`'s first values | 159 | |
| the interrupts' stack (main's) | | 1024 reserved ([`link.lds`](../../4.sw/link.lds)); 100 used |
| **total** | **7108 of 16384** | **2288 of 4096** |

**Static or heap?** Static. A heap (`heap_4.c`) costs 1080 bytes of IMEM, and its DMEM is a block sized by hand (`configTOTAL_HEAP_SIZE`) that holds the same stacks and TCBs plus 8 bytes each. Static arrays cost no code, the linker checks that they fit, and nothing can run out at run time.

**Stacks.** Sized from the high-water mark the bench measures (`uxTaskGetStackHighWaterMark()`): each task uses 57 words of its 72, the idle task 33 of its 48 (`configMINIMAL_STACK_SIZE`). The 31-word context a switch pushes is in every stack. The margin, 15 words, is one more call level of the deepest function; the bench fails above 64 used. `configCHECK_FOR_STACK_OVERFLOW` is 0: in the bench the high-water mark finds a stack too small, at no cost on the chip. Method 1 (64 bytes) or 2 (112) are the first thing to switch on when a task misbehaves on the board.

## The costs

Measured by the firmware with `cycles()` in the bench (Verilator), at 108 MHz:

| Event | Clocks | Time | Share of the CPU |
|---|---|---|---|
| the tick, no task changes | 602 | 5.6 us | 0.56% at 1 kHz (`configTICK_RATE_HZ` 1000), 0.056% at 100 Hz |
| a switch by `taskYIELD()` (`ecall`) | 501 | 4.6 us | per switch |
| a switch by the tick (time slicing) | 759 | 7.0 us | 0.70% at 1 kHz with two busy tasks of one priority, 0.070% at 100 Hz |

How to read it: the time an event takes × how many come a second = the share of the CPU. The tick at 1 kHz: 602 × 1000 / 108 000 000 = 0.56%.

## The options

The minimal kernel leaves out what the programs do not need. Each option, switched on in [`FreeRTOSConfig.h`](../../4.sw/freertos/FreeRTOSConfig.h), costs:

| Option | What it gives you | IMEM | DMEM | CPU time, at 108 MHz |
|---|---|---|---|---|
| queues (`queue.c`) | copy data from task to task, or from an interrupt; a task waits on an empty queue | +2516 | +96 a queue of 4 words | send 496, receive 386 clocks; a send that wakes a waiting task, to it running: 1570. 1000 messages/s: 0.8% |
| mutexes, priority inheritance (`configUSE_MUTEXES`) | share data safely; the holder of a mutex runs at its waiter's priority (the Pathfinder fix) | +936 over queues | +80 a mutex | take and give, nobody waiting: 695 clocks |
| software timers (`timers.c` + queues, a timer task) | call a function later or every N ticks, without a task of your own | +4415 (with queues) | +648: the timer task's 384-byte stack, its TCB, its queue | from the tick to the callback: 1875 clocks (the tick's 602 included). 100 callbacks/s: 0.17% |
| event groups (`event_groups.c`) | a task waits for several events at once, as bits | +1116 | +24 a group | about a queue's send (est., from its code) |
| stream and message buffers (`stream_buffer.c`) | bytes or messages from one task, or an interrupt, to one other | +2780 | +73 a 32-byte buffer | about a queue's send and receive, plus a copy (est.) |
| a heap: `heap_1` | `malloc` only, never `free`: create everything at the start | +400 | the heap, sized by hand (`configTOTAL_HEAP_SIZE`) | about 150 clocks a `malloc` (est.: some 40 instructions × 3-4 clocks) |
| `heap_2` | `free` too, blocks not merged: fragments | +740 | the heap | between `heap_1` and `heap_4` (est.) |
| `heap_4` | `free` merges neighbours: the usual choice | +1080 | the heap | `malloc` 563, `free` 505 clocks (32 bytes) |
| stack overflow check, method 1 | a stack pointer past its stack's end, seen at each switch | +64 | 0 | about 15 clocks a switch (est.: 4 instructions) |
| method 2 | also the last 16 bytes of the stack still the fill pattern | +112 | 0 | +106 clocks a switch (a yield: 607, not 501; mutexes on too) |
| trace facility | task numbers for a debugger or tracer | +4 | +12 a TCB | none |
| run-time statistics | each task's CPU time, from `cycles()` | +64 | +8 a TCB | about 30 clocks a switch (est.: 8 instructions) |
| tickless idle | no ticks while every task waits: power | the RISC-V port has none: you write `portSUPPRESS_TICKS_AND_SLEEP` (about 300 bytes, est.) | 0 | saves the tick's 0.56% (1 kHz) while idle |
| the FPU context | saves the float registers at a switch | not on eduBOS5: RV32IM, no F | | |
| cooperative (`configUSE_PREEMPTION` 0) | a task runs until it yields or waits: no races from preemption, but one long task holds up all | −204 | 0 | no switch at the tick; a task late to yield delays every other |
| no time slicing (`configUSE_TIME_SLICING` 0) | tasks of one priority switch only when one waits | −36 | 0 | no tick switch (759) between them |
| no `configASSERT` | the kernel's checks out | −296 | 0 | a few clocks a call |
| `configUSE_PORT_OPTIMISED_TASK_SELECTION` 1 | the next task by "count leading zeros" | +488: libgcc's table, eduBOS5 has no `clz` | 0 | faster only with many priorities |
| `configTICK_RATE_HZ` 100 (not 1000) | a 10 ms tick | 0 | 0 | the tick 0.056% of the CPU, not 0.56%; delays in steps of 10 ms |

Sizes: scratch builds of `freertos.c`, each with one option on and a few calls that use it, against `freertos.c` (7089 bytes of code and constants, 1264 of data, without the trap handler's alignment). Clocks: measured by [`freertos_full.c`](../../4.sw/examples/freertos_full.c) in the bench (queues, mutexes, timers, `heap_4` and the stack check 2 on together: 14332 bytes of IMEM, 2612 of DMEM and the 1 KB stack), the smallest of 4 to 8 runs; "est." from the instructions in the disassembly × 3 to 4 clocks each (eduSOC's 3-stage eduBOS5). The share of the CPU: the clocks of one event × events a second / 108 000 000.

## TetriSaraj as tasks

[`tetris_rtos.c`](../../4.sw/examples/tetris_rtos.c) runs lab 8's game, the same code ([`tetris_game.h`](../../4.sw/examples/tetris_game.h), shared with lab 8's [`tetris.c`](../../4.sw/examples/tetris.c)), as three tasks instead of the superloop:

| Task | Priority | Job | Wakes on |
|---|---|---|---|
| game | 3 | at a new frame: draw what changed, then the game's step; each action, at once | an action, or a new frame |
| input | 2 | the console, the buttons, the gamepad: each action to the game | a byte (the UART's interrupt), or the next tick (1 ms) |
| sound | 1 | samples into the I2S FIFO while it has room; a new frame to the game | runs whenever the other two wait |

- **The game draws too.** Four tasks were the plan: game, video, input, sound. Game and video are one: the drawing reads the field the game writes, and lab 8's order (draw in the blanking, then step) needs no lock when one task does both.
- **The game has the highest priority.** Its drawing must end in the vertical blank; a gamepad poll (0.45 ms) must not delay it.
- **No queue.** Data goes from task to task in small rings with one writer each (the console's bytes, the actions); a task notification wakes the reader.
- **The same game.** `input()` is the only change in the game's code: lab 8 acts at once, lab 9 hands the action to the game task. The bench runs lab 8's checks on it, unchanged.

### Fitting it into 4 KB of DMEM

The first count did not fit: lab 8's data, the kernel, four tasks and the interrupts' 1 KB stack came to 5440 bytes, 1344 over. Three changes, the smallest first, until it fit (bytes):

| Step | DMEM | Of 4096 | What it costs |
|---|---|---|---|
| lab 8's game as 4 tasks, a byte a block, the interrupts' stack 1 KB | 5440 | 1344 over | |
| 1. the well in 4-bit blocks, two a byte (`field` and `shown`: 1920 → 960) | 4480 | 384 over | a shift and a mask an access: a read 59 clocks, not 44; a write 77, not 41 (with the call). Render's compare takes two blocks at once: the whole well unchanged in 14288 clocks, not 28211 (0.13 ms, not 0.26). IMEM: +596 (lab 8's `tetris`: 9588 → 10184 bytes of code) |
| 2. three tasks: the video in the game (a TCB of 68, a stack of 72 words, est.) | 4124 | 28 over | no clocks: one task does what lab 8's loop did, in the same order |
| 3. the interrupts' stack 1024 → 320 (`RTOS_STACK`, [`6.build/Makefile`](../../6.build/Makefile)) | **3420** | **676 spare** | no clocks; 24 words of margin, and nothing checks this stack at run time |

The clocks: measured with `cycles()` in the bench (Verilator), 960 accesses each, the loop's own time taken off. Both kinds are measured as a call, `get()` and `put()` as the game has them (not inlined: smaller code).

The measure is the high-water mark: each stack is filled with a pattern at the start, and the bench reads how much was used (`uxTaskGetStackHighWaterMark()`, `irq_stack_used()` in [`edusoc_rtos.h`](../../4.sw/freertos/edusoc_rtos.h)). In the whole scripted game (to the first column cleared), in words:

| Stack | Used | Size: used + 24, rounded up to 8 |
|---|---|---|
| game | 88 | 112 |
| input | 68 | 96 |
| sound | 44 | 72 |
| idle | 34 | 48 (`configMINIMAL_STACK_SIZE`) |
| the interrupts' (main's: `tetris_init()` before the scheduler starts) | 49 | 80 |

`tetris_rtos`, from the link map (bytes):

| | IMEM | DMEM |
|---|---|---|
| the kernel (`tasks.c`, `list.c`, the port, with the trap handler's alignment), the idle task | 4790 | 484 |
| the game and the drivers it calls; its data: the well (960), the rest (328) | 11014 | 1288 |
| three tasks: TCBs (3 × 68) and stacks (280 words) | | 1324 |
| start-up and `.data`'s first values | 124 | 4 |
| the interrupts' stack | | 320 |
| **total** | **15928 of 16384** | **3420 of 4096** |

IMEM is now the tight one: 456 bytes spare. A next feature would need `configASSERT` out (−296), or the game's code made smaller.

## Simulate it

```sh
cd ../../6.build && make app APP=freertos && make app APP=tetris_rtos   # the firmware: sw_build/<name>/imem.hex
cd ../1.labs/09.TetriSaraj-RTOS && bash 2.sim/run-sim.sh                 # JanusHDL: freertos, the game's start
SIMS=verilator bash 2.sim/run-sim.sh                                     # Verilator: freertos, the whole game
cd ../../5.sim && APPS=freertos_full bash 2.soc-rtl/run-soc.sh           # the options' costs
```

The bench (`check_freertos` in [`tb_soc.sv`](../../5.sim/2.soc-rtl/tb_soc.sv)) watches LED0 at its pin: 6 changes, each 2 ms (±10 us) after the one before. It sends a byte and checks the firmware got it, then reads the costs and the stacks from the console. For the game it runs lab 8's script and checks ([lab 8, Simulate it](../08.TetriSaraj-Bare/README.md)) on `tetris_rtos`: the same pieces, screens, score and sound.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.36.0 and 0.37.0, 2026-12-14. The bench only: not yet on the board.

| Check | Result |
|---|---|
| `freertos`, Verilator: LED0 6 changes, each 2 ms; the UART's byte by its interrupt; the costs; the stacks | ✅ 9 min |
| `freertos`, JanusHDL 0.36.0 `--strict --xprop merge`: the same | ✅ 42 min |
| `freertos_full`, Verilator: each option's cost measured, each under 65536 clocks | ✅ 7 min |
| `tetris_rtos`, Verilator, lab 8's checks unchanged: HDMI to piece 1; the LCD the whole game (16 pieces, the column cleared, score 55, the sound) | ✅ 83 min |
| `tetris_rtos`, JanusHDL 0.37.0, lab 8's short game (to the title) | ✅ 28 min (0.36.0 too, with the first stack sizes: ✅ 29 min) |
| lab 8's `tetris` after the 4-bit well: Verilator, the whole game; `CPU=native`, LCD and HDMI | ✅ |
| a planted bug: LED0 every 3 ticks, not 2 (`freertos.c`), Verilator | ❌ as it must: "LED0 changed 6 times, every 2 ms (once after 3000 us)" |
| `make sanity` (the soc bench runs `freertos` and `freertos_full`) | ✅ 14 of 14 (the soc bench 28 min) |
| `run-format.sh --check`, `run-lintcrux.sh --fail-on-new-violations`, `reuse lint` | ✅ 0 findings, 0 new violations, compliant |

## Try it yourself

1. Give `blink` priority 2. Does the LED change? Does `print` still get the CPU?
2. Make one task's stack 40 words. How does it fail, and how would you find out on the board?
3. In `tetris_rtos.c`, give `input` priority 3, above the game. When can a gamepad poll (0.45 ms) now delay the drawing past the blanking?
4. Bold: cause a priority inversion on purpose (three tasks, one mutex), then fix it with priority inheritance (`configUSE_MUTEXES`).

## Go further

- [Priority inversion](https://en.wikipedia.org/wiki/Priority_inversion) and the [Mars Pathfinder](https://en.wikipedia.org/wiki/Mars_Pathfinder) story.
- [Real-time operating system](https://en.wikipedia.org/wiki/Real-time_operating_system).

## References

- [Analysis of Performance and Verification of RTOS on RISC-V](https://github.com/delaidam/Thesis-RTOS-Analysis): a bachelor's thesis, FreeRTOS on RISC-V (QEMU, PicoRV32, Tang Nano 9K); latency, WCET and jitter measured, scripts to analyse them.
- [FreeRTOS RISC-V port](https://github.com/FreeRTOS/FreeRTOS-Kernel/tree/main/portable/GCC/RISC-V): the kernel's port, its trap handler and tick.
- [openXC7-TetriSaraj](https://github.com/chili-chips/openXC7-TetriSaraj): the original game.

[Next: 10. SPI master >](../10.SPI_master/README.md)<!-- nav -->

-----------
#### End-of-Document
