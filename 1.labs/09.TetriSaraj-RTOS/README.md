[< Prev: 8. TetriSaraj on bare metal](../08.TetriSaraj-Bare/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: 10. SPI master >](../10.SPI_master/README.md)<!-- nav -->

# TetriSaraj on an RTOS (WIP)

In 1997 Mars Pathfinder kept resetting itself on Mars. The cause was a classic real-time bug, priority inversion, and the fix was uploaded from Earth. This lab is where you meet that kind of bug, on a much smaller planet.

**What you'll build:** the game of [08.TetriSaraj-Bare](../08.TetriSaraj-Bare), ported to [FreeRTOS](https://www.freertos.org). Same hardware, same game. What changes is how you think about the program.

**Where it lives:** an RTOS runs inside car engine controllers, drones, smartwatches and spacecraft: anywhere an answer that comes late is a wrong answer. Pathfinder ran VxWorks; FreeRTOS is the free one you can read line by line.

**Status:** FreeRTOS runs on eduSOC: [`freertos.c`](../../4.sw/examples/freertos.c), two tasks, and the game as three tasks, [`tetris_rtos.c`](../../4.sw/examples/tetris_rtos.c), which passes lab 8's checks, unchanged. Both run in the bench on Verilator and JanusHDL; not yet on the board.

## From bare metal to an RTOS

<table>
<tr><th></th><th>🔁 Bare metal (lab 8)</th><th>🗓️ RTOS (this lab)</th></tr>
<tr><td>🧱 <b>Structure</b></td><td>one <code>for (;;)</code> loop does everything, in turn</td><td>tasks, each with one job and its own loop</td></tr>
<tr><td>🎯 <b>Who decides what runs</b></td><td>your loop's order</td><td>the scheduler, by priority</td></tr>
<tr><td>⏳ <b>Waiting</b></td><td>busy-wait: <code>delay_us()</code>, polling a flag</td><td>block: <code>vTaskDelay()</code>, a notification; the CPU runs something else</td></tr>
<tr><td>⏱️ <b>Timing</b></td><td>"fast enough" if the loop is short</td><td>a period per task, its worst case you can analyse</td></tr>
<tr><td>🤝 <b>Sharing data</b></td><td>global variables</td><td>notifications, queues; a mutex where data must be shared</td></tr>
<tr><td>⚡ <b>An event</b></td><td>checked when the loop gets there</td><td>wakes the task waiting for it</td></tr>
<tr><td>📚 <b>Memory</b></td><td>one stack</td><td>a stack per task: size each one</td></tr>
<tr><td>🐞 <b>New bugs</b></td><td>a long branch slows everything</td><td>race conditions, priority inversion, a stack too small, deadlock</td></tr>
</table>

> 💡 **The mindset:** stop asking "what does my loop do next?" and ask "who waits for what, and how soon must they answer?"

<img src="0.doc/lab9-loop-vs-tasks.png" alt="Lab 8's superloop: a new frame, the console, the buttons, the gamepad, the sound FIFO, round and round. Lab 9: a scheduler runs the highest ready task of game, input, sound and idle" width="100%">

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

<img src="0.doc/lab9-switch.png" alt="A task switch in five steps: a trap; A's 31 words pushed on A's stack; A's stack pointer saved in its TCB; the scheduler picks B; B's stack pointer loaded, its 31 words popped, mret" width="100%">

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

## Minimal or full

The minimal kernel is what lab 9 runs; `RTOS_FULL=1` ([`FreeRTOSConfig.h`](../../4.sw/freertos/FreeRTOSConfig.h)) switches the rest on. Against eduSOC's 16 KB IMEM and 4 KB DMEM:

| | Minimal (`freertos`) | Full (`freertos_full`) |
|---|---|---|
| **Gives you** | tasks, delays, task notifications | + queues, mutexes, timers, a heap, a stack check |
| **IMEM** | 6.8 KB | 13.6 KB |
| **DMEM** | 2.3 KB | 3.6 KB |
| **A task switch** | 501 clocks (4.6 us) | 607 clocks (5.6 us) |
| **TetriSaraj fits** | ✅ | ❌ |

- **Static, no heap.** Stacks and task blocks are plain arrays: no code, the linker checks they fit, nothing runs out at run time.
- **Stacks sized by measure.** The bench reads each stack's high-water mark (`uxTaskGetStackHighWaterMark()`) and fails if the margin gets thin.

## The costs

Measured with `cycles()` in the bench, at 108 MHz:

| Event | Clocks | Share of the CPU |
|---|---|---|
| the tick, no switch | 602 | 0.56% at 1 kHz |
| a switch by `taskYIELD()` | 501 | per switch |
| a switch by the tick | 759 | 0.70% at 1 kHz, two busy tasks |

The rule: clocks × events a second ÷ 108 000 000. A 100 Hz tick cuts each share by 10.

## The options

| Option | Gives you | IMEM | CPU |
|---|---|---|---|
| queues | data between tasks and interrupts | +2.5 KB | ~500 clocks a send |
| mutexes | safe sharing, priority inheritance | +0.9 KB | ~700 clocks take + give |
| software timers | a call later, or every N ticks | +4.4 KB | ~1900 clocks a callback |
| a heap (`heap_1`, `heap_4`) | create tasks and queues at run time | +0.4, +1.1 KB | ~150, ~560 clocks a `malloc` |
| stack check (method 1, 2) | an overflow caught at a switch | +64, +112 B | +15, +106 clocks a switch |
| no `configASSERT` | the kernel's checks out | −296 B | a few clocks a call |

Sizes: `freertos.c` built with one option on. Clocks: measured by [`freertos_full.c`](../../4.sw/examples/freertos_full.c), the rest estimated from the disassembly.

## TetriSaraj as tasks

[`tetris_rtos.c`](../../4.sw/examples/tetris_rtos.c) runs lab 8's game, the same code ([`tetris_game.h`](../../4.sw/examples/tetris_game.h), shared with lab 8's [`tetris.c`](../../4.sw/examples/tetris.c)), as three tasks instead of the superloop:

<img src="0.doc/lab9-tasks.png" alt="The three tasks of tetris_rtos: game, input and sound, the hardware that wakes them and the outputs they drive" width="100%">

| Task | Priority | Job | Wakes on |
|---|---|---|---|
| game | 3 | at a new frame: draw what changed, then the game's step; each action, at once | an action, or a new frame |
| input | 2 | the console, the buttons, the gamepad: each action to the game | a byte (the UART's interrupt), or the next tick (1 ms) |
| sound | 1 | samples into the I2S FIFO while it has room; a new frame to the game | runs whenever the other two wait |

- **The game draws too.** Four tasks were the plan: game, video, input, sound. Game and video are one: the drawing reads the field the game writes, and lab 8's order (draw in the blanking, then step) needs no lock when one task does both.
- **The game has the highest priority.** Its drawing must end in the vertical blank; a gamepad poll (0.45 ms) must not delay it.
- **No queue.** Data goes from task to task in small rings with one writer each (the console's bytes, the actions); a task notification wakes the reader.
- **The same game.** `input()` is the only change in the game's code: lab 8 acts at once, lab 9 hands the action to the game task. The bench runs lab 8's checks on it, unchanged.

One frame, as the bench saw it (the task switches, read off the bus), against lab 8's loop:

<img src="0.doc/lab9-timeline.png" alt="One 16 ms frame. Lab 8: draw and step for 3.7 ms, then the loop round and round. Lab 9, measured: game draws 3.7 ms; input runs 13 us each 1 ms tick and 0.47 ms each 5 ms for the gamepad; sound fills the FIFO the rest of the time; idle never runs" width="100%">

### Fitting it into 4 KB of DMEM

The first count did not fit: lab 8's data, the kernel, four tasks and the interrupts' 1 KB stack came to 5440 bytes, 1344 over. Three changes, the smallest first, until it fit (bytes):

| Step | DMEM | Of 4096 | What it costs |
|---|---|---|---|
| lab 8's game as 4 tasks, a byte a block, the interrupts' stack 1 KB | 5440 | 1344 over | |
| 1. the well in 4-bit blocks, two a byte (`field` and `shown`: 1920 → 960) | 4480 | 384 over | a shift and a mask an access: a read 59 clocks, not 44; a write 77, not 41 (with the call). Render's compare takes two blocks at once: the whole well unchanged in 14288 clocks, not 28211 (0.13 ms, not 0.26). IMEM: +596 (lab 8's `tetris`: 9588 → 10184 bytes of code) |
| 2. three tasks: the video in the game (a TCB of 68, a stack of 72 words, est.) | 4124 | 28 over | no clocks: one task does what lab 8's loop did, in the same order |
| 3. the interrupts' stack 1024 → 320 (`RTOS_STACK`, [`6.build/Makefile`](../../6.build/Makefile)) | **3420** | **676 spare** | no clocks; 24 words of margin, and nothing checks this stack at run time |

The clocks: measured with `cycles()` in the bench (Verilator), 960 accesses each, the loop's own time taken off. Both kinds are measured as a call, `get()` and `put()` as the game has them (not inlined: smaller code).

Each stack is sized from two counts, the larger one rounded up to 8 words:

- **Measured:** the high-water mark, plus 24 words. Each stack is filled with a pattern at the start, and the bench reads how much was used (`uxTaskGetStackHighWaterMark()`, `irq_stack_used()` in [`edusoc_rtos.h`](../../4.sw/freertos/edusoc_rtos.h)), in the whole scripted game (to the first column cleared).
- **Worst case:** the deepest call path (`gcc -fcallgraph-info=su`), plus the 31 words an interrupt pushes on the task's stack. The bench never loses a life, so it never runs the game's deepest path: a game over (`lock()`, `spawn()`, `draw_word()`).

| Stack, in words | Measured | Worst case | Size |
|---|---|---|---|
| game | 88 | 84 + 31 = 115 | 120 |
| input | 60 | 40 + 31 = 71 | 96 |
| sound | 44 | 12 + 31 = 43 | 72 |
| idle | 35 | | 48 (`configMINIMAL_STACK_SIZE`) |
| the interrupts' (main's: `tetris_init()` before the scheduler starts) | 49 | | 80 |

`tetris_rtos`, from the link map (bytes):

| | IMEM | DMEM |
|---|---|---|
| the kernel (`tasks.c`, `list.c`, the port, with the trap handler's alignment), the idle task | 4350 | 484 |
| the game and the drivers it calls; its data: the well (960), the rest (348) | 10058 | 1308 |
| three tasks: TCBs (3 × 68) and stacks (288 words) | | 1356 |
| start-up and `.data`'s first values | 116 | 4 |
| the interrupts' stack | | 320 |
| **total** | **14524 of 16384** | **3472 of 4096** |

<img src="0.doc/lab9-memory.png" alt="DMEM 4 KB: kernel 484, the well 960, game data 352, three tasks 1356, interrupts' stack 320, spare 624. IMEM 16 KB: kernel 4350, the game 10174, spare 1860" width="100%">

IMEM has 1860 bytes spare, 788 of them from [gp relaxation](../../4.sw/README.md#the-global-pointer-gp): one instruction, not two, for each global in DMEM. `configASSERT` out would give about 300 more.

## Simulate it

```sh
cd ../../6.build && make app APP=freertos && make app APP=tetris_rtos   # the firmware: sw_build/<name>/imem.hex
cd ../1.labs/09.TetriSaraj-RTOS && bash 2.sim/run-sim.sh                 # JanusHDL: freertos, the game's start
SIMS=verilator bash 2.sim/run-sim.sh                                     # Verilator: freertos, the whole game
cd ../../5.sim && APPS=freertos_full bash 2.soc-rtl/run-soc.sh           # the options' costs
```

The bench (`check_freertos` in [`tb_soc.sv`](../../5.sim/2.soc-rtl/tb_soc.sv)) watches LED0 at its pin: 6 changes, each 2 ms (±10 us) after the one before. It sends a byte and checks the firmware got it, then reads the costs and the stacks from the console. For the game it runs lab 8's script and checks ([lab 8, Simulate it](../08.TetriSaraj-Bare/README.md)) on `tetris_rtos`: the same pieces, screens, score and sound.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.38.0, 2026-12-14 (JanusHDL: 2026-12-15). The bench only: not yet on the board.

<img src="../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail, as it must.

| Check | Result |
|---|---|
| `freertos`, Verilator: LED0 6 changes, each 2 ms; the UART's byte by its interrupt; the costs; the stacks | ✅ 9 min |
| `freertos`, JanusHDL 0.38.0 `--strict --xprop merge`: the same | ✅ 121 min beside 11 other runs (42 min alone on 0.36.0) |
| `freertos_full`, Verilator: each option's cost measured, each under 65536 clocks | ✅ 7 min |
| `tetris_rtos`, Verilator, lab 8's checks unchanged: HDMI to piece 1; the LCD the whole game (16 pieces, the column cleared, score 55, the sound) | ✅ 83 min |
| `tetris_rtos` after the game's named steps, the game stack 120 words and the effects started by the sound task (2026-12-18), against a run of the code before | ✅ 75 min: the same console, checks, field dumps and frames; the stacks as above; the sound now the same as lab 8's, sample for sample (before: the start beep began without the music, the game task having reset the voice under the sound task) |
| `tetris_rtos`, JanusHDL 0.38.0, lab 8's short game (to the title) | ✅ 40 min beside other runs (alone: 28 min on 0.37.0; 29 min on 0.36.0, with the first stack sizes) |
| lab 8's `tetris` after the 4-bit well: Verilator, the whole game; `CPU=native`, LCD and HDMI | ✅ |
| a planted bug: LED0 every 3 ticks, not 2 (`freertos.c`), Verilator | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "LED0 changed 6 times, every 2 ms (once after 3000 us)" |
| `make sanity` (the soc bench runs `freertos` and `freertos_full`) | ✅ 14 of 14 (the soc bench 28 min) |
| `run-format.sh --check`, `run-lintcrux.sh --fail-on-new-violations`, `reuse lint` | ✅ 0 findings, 0 new violations, compliant |

## Try it yourself

1. Give `blink` priority 2. Does the LED change? Does `print` still get the CPU?
2. Make one task's stack 40 words. How does it fail, and how would you find out on the board?
3. In `tetris_rtos.c`, give `input` priority 3, above the game. When can a gamepad poll (0.45 ms) now delay the drawing past the blanking?
4. Bold: cause a priority inversion on purpose (three tasks, one mutex), then fix it with priority inheritance (`configUSE_MUTEXES`).

## Go further

For the in-depth, in a light and hands-on style:

- [Mastering the FreeRTOS Real Time Kernel](https://www.freertos.org/Documentation/02-Kernel/07-Books-and-manual/01-RTOS_book): the official hands-on guide, free; tasks, queues, interrupts, with small examples.
- [Introduction to RTOS](https://www.youtube.com/playlist?list=PLEBQazB0HUyQ4hAPU1cJED6t3DU0h34bz): Digi-Key's short videos, each with an exercise; FreeRTOS on an ESP32.
- [What really happened on Mars](https://www.cs.cornell.edu/courses/cs614/1999sp/papers/pathfinder.html): priority inversion on Pathfinder, and how a mutex fixed it.
- [Measuring stack usage the hard way](https://interrupt.memfault.com/blog/measuring-stack-usage): Memfault's blog on high-water marks, the bench's method.

## References

- [Analysis of Performance and Verification of RTOS on RISC-V](https://github.com/delaidam/Thesis-RTOS-Analysis): a bachelor's thesis, FreeRTOS on RISC-V (QEMU, PicoRV32, Tang Nano 9K); latency, WCET and jitter measured, scripts to analyse them.
- [FreeRTOS RISC-V port](https://github.com/FreeRTOS/FreeRTOS-Kernel/tree/main/portable/GCC/RISC-V): the kernel's port, its trap handler and tick.
- [openXC7-TetriSaraj](https://github.com/chili-chips/openXC7-TetriSaraj): the original game.

[Next: 10. SPI master >](../10.SPI_master/README.md)<!-- nav -->

-----------
#### End-of-Document
