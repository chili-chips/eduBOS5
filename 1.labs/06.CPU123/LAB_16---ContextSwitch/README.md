[< Prev: CPU123 lab 15: the timer](../LAB_15---Timer/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: CPU123 lab 17: compressed instructions >](../LAB_17---Compressed/README.md)<!-- nav -->

# CPU123 lab 16: a context switch

Your phone runs dozens of programs on a few cores. The trick behind it fits in a page of code.

This is the last step before an RTOS: three programs share one CPU, and the timer switches between them.

**What you'll build:** no new hardware: lab 15's chip, as it is, with a new program. Three tasks, each with its own stack. On every tick, the trap handler saves all registers of the running task on its stack, picks the next task, and `mret`s into it. A task can also give the CPU away early with `ecall` (yield). Tasks A and B are register tests: they fill every register with a known value and check them, again and again. If the switch ever lost a register, they would see it. Task C is the console.

<div align="center">
  <img alt="Lab 16: three tasks, three stacks, one CPU. Task A runs regtest(0x11110000, stats_a), task B regtest(0x22220000, stats_b), task C console_task(). Each has a 512-byte stack (stacks[0..2]) with what its C code pushed, growing down; a stopped task has its frame on top, 128 bytes: [0] mepc, [1] x1, [3] x3 to [31] x31, and task_sp[n] points at it; the running task A has no frame, its registers are in the CPU. The tick: 1. the timer interrupt, mepc = A's next instruction; 2. trap_entry saves A's 31 registers and mepc onto A's stack, its frame; 3. trap_handler(frame) sets the new alarm, task_sp[A] = frame, the next task is B; 4. it returns task_sp[B], sp = B's frame; 5. B's registers and mepc come from its frame, mret, B goes on where it stopped. A yield: C calls ecall with a7 = 1; the handler adds 4 to the frame's mepc and picks the next task. A new task gets a made-up frame: mepc its first instruction, a0 and a1 its arguments" width="100%" src="0.doc/lab16-switch.png">
</div>

**Where it lives:** this is what FreeRTOS does on every tick, so its port ([09.TetriSaraj-RTOS](../../09.TetriSaraj-RTOS)) holds no surprises. Linux does the same, with more state to save. During the Apollo 11 Moon landing, a radar flooded the guidance computer with extra work. Its scheduler dropped the low-priority jobs and kept the landing going: the famous 1202 alarm.

## How it works

| File | Its job |
|---|---|
| [`1.gowin/sw/start.S`](1.gowin/sw/start.S) | `trap_entry`: saves a task's registers on its own stack, calls the scheduler, loads the next task's; `task_start` |
| [`1.gowin/sw/main.c`](1.gowin/sw/main.c) | the scheduler (`trap_handler`), `yield()`, `task_create()`, task C, `main()` |
| [`1.gowin/sw/regtest.S`](1.gowin/sw/regtest.S) | tasks A and B: the register test |
| [`1.gowin/cpu123_lab16.gprj`](1.gowin/cpu123_lab16.gprj) | lab 15's chip ([`LAB_15---Timer/1.gowin/src`](../LAB_15---Timer/1.gowin/src)) with this program, [`src/prog_pkg.sv`](1.gowin/src/prog_pkg.sv) |
| [`2.sim/tb_cpu123_lab16.sv`](2.sim/tb_cpu123_lab16.sv) | the bench: every instruction, the order of the tasks, every register of every task |

| On the board | What it does |
|---|---|
| **S1** | reset: the program starts again |
| **S2** | task C prints a line: A's and B's rounds and errors |
| LED0, LED1, LED2 | the task that runs: A, B, C. All three look lit: each gets 1 ms at a time |
| console | Tera Term, 115200 baud, 8N1: a line on each press and once a second |

### The trick: one `sp` per task

`trap_entry` is lab 13's, with one change. It saves the registers on the stack of the task that was stopped, and passes the frame's address to C. The handler returns a frame address too: the same one, or another task's. `trap_entry` loads `sp` from it and restores the registers from there. If it is another task's frame, `mret` returns into that other task. Nothing else changes.

The scheduler is round robin, a few lines of C:

```c
task_sp[cur] = frame;                     // where the stopped task's registers are
cur          = (cur + 1u == N_TASKS) ? 0u : cur + 1u;
return task_sp[cur];                      // whose registers to load
```

### Starting a task

A new task has never been stopped, so `task_create()` makes a frame for it at the top of its stack, as if it had been: `mepc` is its first instruction, `a0` and `a1` its arguments, the other registers 0. `main()` sets `mstatus.MPIE`, so each `mret` turns interrupts on, and calls `task_start(task_sp[0])`: task A "returns" into its first instruction. `main()` never comes back.

### Yield

Task C has nothing to do most of the time. Instead of spinning until the tick takes the CPU, it calls `yield()`: an `ecall` with `a7` = 1. The same `trap_entry` runs. The handler adds 4 to the frame's `mepc` (else C would come back to the `ecall` and yield for ever) and switches. The next task gets only the rest of that tick: the alarm keeps its own beat.

<div align="center">
  <img alt="Who has the CPU, the first 12 switches in the bench: A, tick, B, tick, C, yield (C ran only briefly), A for the rest of that tick, tick, B, tick, C, yield, A, tick, B, tick, C for a whole tick (printing a line), tick, A, tick, B, tick, C for a whole tick, tick, A. Round robin: always A, B, C, A" width="100%" src="0.doc/lab16-timeline.png">
</div>

### What the hardware must guarantee

A context switch works only if a trap is **precise**: the stopped instruction did nothing, every one before it is done, and `mepc` points exactly at the next one to run. Labs 13 and 14 built that. A single register written late, or a store half done, and a task would come back to a different world.

### How big a stack?

Each task's stack must hold the 128-byte frame, plus what its own C code pushes, plus what the handler's C code pushes while it runs on that stack. Here 512 bytes are plenty. Too small, and the frame lands in the next task's stack: that task comes back with someone else's registers.

## The real-life concept

- **Context:** everything a program needs to go on: its registers, its PC, its stack.
- **Preemptive multitasking:** the timer takes the CPU away; no task can keep it.
- **Cooperative multitasking:** a task gives the CPU away itself (yield).
- **Round robin:** each task in turn; real schedulers add priorities.
- **Register tests:** FreeRTOS's own test suite runs RegTest tasks exactly like A and B.

## Run it

Simulation (WSL; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 as the backup; a RISC-V GCC is optional):

```sh
bash 2.sim/run-sim.sh                     # builds the program if a GCC is there, runs the bench
SIMS=verilator bash 2.sim/run-sim.sh      # the backup: the same in Verilator
SEED=5 bash 2.sim/run-sim.sh              # the presses at other random clocks
WAVES=1 bash 2.sim/run-sim.sh             # also 2.sim/tb_cpu123_lab16.fst, for 2.sim/tb_cpu123_lab16.wavecrux
bash 1.gowin/sw/build.sh                  # rebuild 1.gowin/src/prog_pkg.sv after a change to the program
```

The chip is lab 15's; its lint and the riscv-tests on it are in [lab 15](../LAB_15---Timer/README.md). The bench, [`tb_cpu123_lab16.sv`](2.sim/tb_cpu123_lab16.sv), runs `mtime` every clock (a tick every 1000 clocks) and presses S2 three times. It checks every instruction and interrupt against the reference, and the switch from outside the software:

- **the order:** the scheduler writes the next task to the LEDs; each switch must go to the next task, A, B, C, A;
- **every register comes back:** when a task stops, the bench keeps its 31 registers and where it must go on. When an `mret` goes back into it, the reference's registers must be the kept ones, and the PC the kept one;
- switches both by the tick and by yield, and every task ran;
- the console: a line per press, A's and B's rounds growing, and 0 errors.

**WaveCrux:** open `2.sim/tb_cpu123_lab16.wavecrux` (*File > Open*) after a `WAVES=1` run; `cur` shows the task that runs, and its RISC-V decoder lists the instructions.

The console (Tera Term), as the bench reads it:

```
CPU123 lab 16: tasks A, B, C
A: 0x00000004 rounds, 0x00000000 errors; B: 0x00000013 rounds, 0x00000000 errors
A: 0x0000001d rounds, 0x00000000 errors; B: 0x0000002d rounds, 0x00000000 errors
A: 0x00000036 rounds, 0x00000000 errors; B: 0x00000047 rounds, 0x00000000 errors
```

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                      # -> impl/pnr/cpu123_lab16.fs
openFPGALoader -b tangnano20k impl/pnr/cpu123_lab16.fs   # or the Gowin Programmer
```

Open tools, in WSL: `bash 3.apicula/run-apicula.sh` builds the same project with Yosys, nextpnr and Apicula, into `3.apicula/build/cpu123_lab15.fs`.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.41.0, xPack riscv-none-elf-gcc 15.2.0, Gowin EDA 1.9.12.04:

| Check | Result |
|---|---|
| `tb_cpu123_lab16`, Verilator: 27,602 instructions, 83 switches (80 by the tick, 4 by yield); a task came back 84 times, all 31 registers and its PC as it left them | ✅ |
| the same, JanusHDL `--strict --xprop merge`: 26,981 instructions, 80 switches (78, 3), 81 returns (the presses fall at other random clocks) | ✅ |
| the register tests' own count | 0 errors in A and B |
| mutation: `trap_entry` does not restore x31; a yield returns to the `ecall` | both caught by the bench |
| Gowin, timing (lab 15's chip) | met: 54 MHz, Fmax 54.1 MHz |
| Gowin, resources (lab 15's chip) | 2242 logic (1957 LUT, 285 ALU), 592 registers, 6 BSRAM, 1 PLL |

**Status:** simulated; board test pending.

## Try it yourself

1. Add a fourth task that blinks LED5 with `delay`-free code: it counts its own ticks. What must change in `N_TASKS`, `stacks` and the LED code?
2. Make the stacks 160 bytes. What breaks first, and does the bench say where?
3. Remove `yield()` from task C. How much less often do A and B run, and why?
4. **Bold:** give task C a priority: it runs on every tick when it has a line to print, otherwise the round robin goes on. This is the start of a real scheduler.

## Go further

- [Context switch](https://en.wikipedia.org/wiki/Context_switch).
- [Apollo Guidance Computer](https://en.wikipedia.org/wiki/Apollo_Guidance_Computer): its scheduler, and the 1202 alarm of the first Moon landing.

[Next: CPU123 lab 17: compressed instructions >](../LAB_17---Compressed/README.md)<!-- nav -->

-----------
#### End-of-Document
