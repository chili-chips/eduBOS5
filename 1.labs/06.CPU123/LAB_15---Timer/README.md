[< Prev: CPU123 lab 14: interrupts](../LAB_14---Interrupts/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: CPU123 lab 16: a context switch >](../LAB_16---ContextSwitch/README.md)<!-- nav -->

# CPU123 lab 15: the timer

Every RTOS has a heartbeat. Here you give the lab CPU one.

A tick is an interrupt at a steady rate: the heartbeat a scheduler counts time by.

**What you'll build:** RISC-V's machine timer on lab 14's chip. `mtime` is a 64-bit counter of microseconds. `mtimecmp` is a 64-bit alarm. When `mtime` reaches `mtimecmp`, the timer interrupt is pending, until software moves the alarm on. The program moves it 1 ms each time: a 1 ms tick. On it, LED0 blinks at exactly 1 Hz, the console prints the uptime, and `delay_ms()` sleeps on the tick instead of busy-waiting. S2 (lab 14) still interrupts too.

<div align="center">
  <img alt="Lab 15's timer: the 54 MHz clock into mt_cnt, which counts MTIME_CLKS = 54 clocks, 1 µs, and adds 1 to mtime: 64 bits, at 0x8000_0020 (low) and 0x8000_0024 (high). mtimecmp, the alarm, 64 bits at 0x8000_0028 and 0x8000_002C. A compare, mtime ≥ mtimecmp, into the flop mtip, into the core as irq_timer, enabled by MTIE (mie bit 7), mcause 0x80000007. mtip stays 1 until software moves the alarm on. Moving the alarm the safe way: 1. mtimecmp low = 0xFFFF_FFFF (the alarm is now later, never earlier), 2. mtimecmp high = new high (still later than mtime), 3. mtimecmp low = new low. Reading mtime: do { hi = MTIME_HI; lo = MTIME_LO; } while (hi != MTIME_HI); if the high half changed, the low half wrapped in between: read again" width="100%" src="0.doc/lab15-timer.png">
</div>

**Where it lives:** every operating system has a timer tick. FreeRTOS's RISC-V port needs exactly `mtime` and `mtimecmp` ([09.TetriSaraj-RTOS](../../09.TetriSaraj-RTOS)); Linux on RISC-V reaches them through the SBI. The PC's timer chip, the Intel 8253, did the same job in 1981.

## How it works

| Block | Its job |
|---|---|
| [`cpu123_lab15`](1.gowin/src/cpu123_lab15.sv) | the chip: lab 14's, plus `mtime`, `mtimecmp` and `mtip` at `0x8000_0020` to `0x8000_002C` |
| [`cpu123_core`](1.gowin/src/cpu123_core.sv) | lab 14's core, plus `irq_timer` and `mie.MTIE`; the external interrupt first when both are due |
| [`main.c`](1.gowin/sw/main.c) | the 1 ms tick, `delay_ms()`, LED0 at 1 Hz, the uptime, S2 |

| On the board | What it does |
|---|---|
| **S1** | reset: the program starts again |
| **S2** | a line on the console: at which tick it came |
| LED0 | blinks at 1 Hz: on 500 ticks, off 500 ticks |
| LED5 to LED1 | the number of S2 presses |
| console | Tera Term, 115200 baud, 8N1: `uptime 0x... s` every second |

### mtime, mtimecmp, mtip

`mtime` adds 1 every `MTIME_CLKS` clocks: every 54 clocks of 54 MHz, 1 µs. A 64-bit counter of microseconds wraps after 584,000 years: no software ever has to care.

`mtip` = `mtime` ≥ `mtimecmp`, in a flop. It is the timer's pending bit (`mip.MTIP`, bit 7), and there is no flag to clear: the handler writes a new `mtimecmp`, and `mtip` falls. The core takes it like lab 14's interrupt, with `mcause` = 0x80000007 (7: machine timer).

### A tick without drift

```c
next_cmp += TICK_US;          // from the last alarm, not from now
mtimecmp_write(next_cmp);
```

The handler runs a few microseconds after the alarm. If it set the next alarm from `mtime`, each tick would be late by that much, and the late bits would add up. Counting from the last alarm keeps the beat exact.

### The 64-bit problem, twice

A 32-bit CPU reads and writes 64 bits in two halves. Something can happen in between.

**Reading `mtime`:** read the high half, the low half, the high half again. If the two highs differ, the low half wrapped in between: read again. The same lesson as the [RTC lab](../../01.poor-student-RTC).

**Writing `mtimecmp`:** say it is 0x0000_0001_FFFF_FF00 and the new alarm is 0x0000_0002_0000_0100. Write the low half first, and for a moment the alarm is 0x0000_0001_0000_0100: long gone, a false interrupt at once. Write the high half first, and it is 0x0000_0002_FFFF_FF00: fine here, but wrong the other way round. The safe order works always: low = all 1s (the alarm can only move later), then high, then low.

### Two at once

When S2 and the timer are pending in the same clock, the core takes the external one first, as RISC-V's priority says (MEI before MTI). The timer stays pending and comes right after the handler's `mret`.

## The real-life concept

- **The system tick:** the unit of time in a scheduler; 1 ms in FreeRTOS's usual setup.
- **Absolute deadlines:** schedule from the last deadline, not from now, and the error never adds up.
- **Torn reads and writes:** a value wider than the bus can change between its halves.
- **Interrupt priority:** which of two pending interrupts goes first.

## Run it

Simulation (WSL; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup; a RISC-V GCC for the riscv-tests):

```sh
bash 2.sim/run-sim.sh                     # the program, then the riscv-tests; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh      # the backup: the same in Verilator
PARTS=fw bash 2.sim/run-sim.sh            # only the program
WAVES=1 PARTS=fw bash 2.sim/run-sim.sh    # also 2.sim/tb_cpu123_lab15.fst, for 2.sim/tb_cpu123_lab15.wavecrux
PICS=1 PARTS=fw bash 2.sim/run-sim.sh     # also draw 0.doc/lab15-wave.png
bash 1.gowin/sw/build.sh                  # rebuild 1.gowin/src/prog_pkg.sv after a change to the program
```

The bench, [`tb_cpu123_lab15.sv`](2.sim/tb_cpu123_lab15.sv), counts `mtime` every clock and starts it at 0xFFFF_F000, so the low half wraps after four ticks. It checks every instruction and every interrupt against the reference, and:

- the tick rate: tick k comes when `mtimecmp` = the first + 1000 × k, so there is no drift;
- `mtime` − `mtimecmp` when the core takes the tick: 2 when it sleeps in `wfi`, 1 to 5 when it runs;
- every write of `mtimecmp` is the safe one: low all 1s, high, low;
- S2 pressed so that its pending flag and `mtip` rise in the same clock: the external interrupt must go first;
- the console line for the press, and the LEDs.

<div align="center">
  <img alt="Timing diagram from the bench: mtime counts 0x9a2, 0x9a3... while mtimecmp is 0x9b1; the CPU sleeps in EXECUTE on wfi at 0x4d0; mtime reaches 0x9b1, mtip rises the clock after; WFI retires, FETCH_INSTR at 0x4d4 takes the interrupt (intr), mepc 0x4d4, mcause 0x80000007, mstatus.MIE goes to 0; the handler starts at 0xbc: addi x2,x2,-128, sw x1,4(x2)" width="100%" src="0.doc/lab15-wave.png">
</div>

**WaveCrux:** open `2.sim/tb_cpu123_lab15.wavecrux` (*File > Open*) after a `WAVES=1` run; its RISC-V decoder lists the instructions.

The console (Tera Term), as the bench reads it (the bench stops after 13 ticks, before the first second):

```
CPU123 lab 15: a 1 ms tick; press S2
S2: press 0x00000001 at tick 0x00000005
```

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                      # -> impl/pnr/cpu123_lab15.fs
openFPGALoader -b tangnano20k impl/pnr/cpu123_lab15.fs   # or the Gowin Programmer
```

Open tools, in WSL: `bash 3.apicula/run-apicula.sh` builds the same project with Yosys, nextpnr and Apicula, into `3.apicula/build/cpu123_lab15.fs`.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, xPack riscv-none-elf-gcc 15.2.0, Gowin EDA 1.9.12.04:

| Check | Result |
|---|---|
| Verilator lint of `cpu123_lab15` | clean |
| `tb_cpu123_lab15`, JanusHDL `--strict --xprop merge` and Verilator: 3100 instructions, 13 ticks 1000 counts apart, `mtime` across 2^32 | ✅ |
| `mtime` − `mtimecmp` at the tick | 2 in `wfi` (8 ticks); 1 to 3 running (4 ticks) |
| S2 and the tick in the same clock | the external interrupt first, then the tick |
| riscv-tests: lab 13's 51 (`rv32ui` + `rv32mi`), interrupt lines low | 51 of 51 PASS |
| mutation: `mtip` on `>` instead of `≥`; the firmware writes `mtimecmp` unsafely | both caught by the bench |
| Gowin, timing | met: 54 MHz, Fmax 54.1 MHz |
| Gowin, resources | 2242 logic (1957 LUT, 285 ALU), 592 registers, 6 BSRAM, 1 PLL |

The two 64-bit registers and the compare cost about 250 logic (150 LUT, 96 ALU) and 133 registers, against lab 14. Timing is met with almost no margin (Fmax 54.07 MHz): the 64-bit compare is long. Registering `mtip` keeps it off the CPU's paths.

**Status:** simulated; board test pending.

## Try it yourself

1. Make LED1 blink at 2 Hz from the same tick.
2. Change the tick to 100 µs (`TICK_US`). In the bench, count the clocks the CPU spends in the handler per tick: how much CPU time is left?
3. Write `mtimecmp` low half first, without the all-1s step. Which check of the bench fails? Now find values for which it would fail on the board.
4. **Bold:** let the core read `mtime` as the `time` CSR (`rdtime`, Zicntr). What must the core get from the chip, and how is reading it in one instruction better?

## Go further

- [Programmable interval timer](https://en.wikipedia.org/wiki/Programmable_interval_timer): the Intel 8253, the original timer chip of IBM PC compatibles.
- [FreeRTOS: the tick](https://www.freertos.org/Documentation/02-Kernel/05-RTOS-implementation-tutorial/02-Building-blocks/03-The-RTOS-tick): what the tick does in an RTOS.

[Next: CPU123 lab 16: a context switch >](../LAB_16---ContextSwitch/README.md)<!-- nav -->

-----------
#### End-of-Document
