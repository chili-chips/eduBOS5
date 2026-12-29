[< Prev: CPU123 lab 13: CSRs and traps](../LAB_13---CSRs&Traps/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: CPU123 lab 15: the timer >](../LAB_15---Timer/README.md)<!-- nav -->

# CPU123 lab 14: interrupts

Stop asking "anything yet?" a million times a second. Let the hardware tap the CPU on the shoulder.

So far the CPU asks: it polls a flag until something happens. With an interrupt, the hardware tells it, and the CPU can sleep until then.

**What you'll build:** lab 13's core with an interrupt input, and button S2 wired to it through a synchronizer, a debounce and a pending flag. The program turns the interrupt on and sleeps in `wfi`. Each press wakes it: the handler counts the press and notes where the CPU was, and `main()` prints a line on the console.

<div align="center">
  <img alt="Lab 14: S2 (pin 87) through s2_sync (2 flops) and a debounce (the same level for DEBOUNCE_CLKS, 5 ms on the board) sets btn_pend, the new pending flag, on a press; it drives irq_ext into cpu123_core. In the core, the gate: irq = MIE (mstatus) and MEIE (mie bit 11) and irq_ext, in FETCH_INSTR. Taking it: mepc = pc (not run yet), mcause = 0x8000000B, MPIE = MIE, MIE = 0, fetch from mtvec. WFI waits in EXECUTE until irq_ext and MEIE, then goes on; with MIE = 0 it only wakes. The I/O register BUTTON at 0x8000_0010: read bit 0 pending, bit 1 S2 now; write 1 to bit 0 to clear the press. The handler clears it first, or the interrupt comes again at once after mret" width="100%" src="0.doc/lab14-blocks.png">
</div>

**Where it lives:** everywhere. A key on your keyboard, a network packet, a full audio buffer: each raises an interrupt, and the CPU sleeps in between. That is why a phone's battery lasts a day. FreeRTOS's port uses the same three CSRs ([09.TetriSaraj-RTOS](../../09.TetriSaraj-RTOS)).

## How it works

| Block | Its job |
|---|---|
| [`cpu123_lab14`](1.gowin/src/cpu123_lab14.sv) | the chip: lab 13's, plus S2's synchronizer, debounce and pending flag, the BUTTON register |
| [`cpu123_core`](1.gowin/src/cpu123_core.sv) | lab 13's core, plus `irq_ext`, `mie`, `mip`, taking an interrupt, a real WFI |
| [`edubos5_pkg`](1.gowin/src/edubos5_pkg.sv) | plus `mie` (0x304), `mip` (0x344), the interrupt's cause |
| [`start.S`](1.gowin/sw/start.S) | as lab 13: `trap_entry` saves the registers, calls C, restores, `mret` |
| [`main.c`](1.gowin/sw/main.c) | turns the interrupt on, sleeps in `wfi`, prints each press |

| On the board | What it does |
|---|---|
| **S1** | reset: the program starts again |
| **S2** | an interrupt: one per press, however it bounces |
| LED5 to LED0 | the number of presses |
| console | Tera Term, 115200 baud, 8N1: a line per press |

### Three switches

An interrupt reaches the CPU only when all three are on:

| CSR bit | Meaning | Who sets it |
|---|---|---|
| `mip.MEIP` (bit 11) | the external interrupt is pending | the hardware: `irq_ext`, read only |
| `mie.MEIE` (bit 11) | this interrupt may interrupt | software: `csrs mie, ...` |
| `mstatus.MIE` (bit 3) | interrupts are on at all | software; the hardware clears it when it takes a trap or an interrupt |

Taking an interrupt copies `MIE` into `MPIE` and clears `MIE`, so a second press cannot interrupt the handler. `mret` copies `MPIE` back.

### Between two instructions

The core looks at the interrupt only in FETCH_INSTR: the last instruction is done and the next has not started. Nothing is half done. It sets `mepc` to the instruction it was about to fetch, `mcause` to 0x8000000B (bit 31: an interrupt; 11: external), and fetches from `mtvec` instead. After `mret`, the program goes on there and never notices it was stopped.

A trap (lab 13) comes from the instruction, so `mepc` is the instruction itself and the handler adds 4. An interrupt comes between instructions, so `mepc` is already the right one: the handler must not add 4.

### Clear it, or it comes back

`btn_pend` stays 1 until software writes 1 to BUTTON bit 0. The handler does that first. If it forgot, `irq_ext` would still be 1 at `mret`, and the CPU would take the same interrupt again at once, for ever.

### WFI: sleep

`wfi` now waits in EXECUTE until an enabled interrupt is pending, then ends. The next FETCH_INSTR takes the interrupt. On a real chip, the clock of the core stops while it waits, which saves power.

### Bounce

A button's contacts bounce for a few milliseconds: one press, many edges. The debounce takes S2's level only when it has stayed the same for `DEBOUNCE_CLKS` clocks (270,000: 5 ms). Without it, one press would be many interrupts.

### Latency

<div align="center">
  <img alt="Interrupt latency in clocks, from S2's pin to the handler: the pin rises; 2 flops plus DEBOUNCE_CLKS later the press is real and btn_pend is set; the next FETCH_INSTR takes it, 1 clock later in WFI, 0 to 4 when the CPU runs; then mtvec, the handler starts. Measured with DEBOUNCE_CLKS = 8: pin to pending 10 clocks every press; pending to the interrupt 1 clock in WFI, 0 to 4 running. On the board the debounce is 5 ms; the CPU part is about 0.1 µs at 54 MHz; then the handler saves 30 registers, about 100 clocks before the first line of C" width="100%" src="0.doc/lab14-latency.png">
</div>

## The real-life concept

- **Polling vs interrupts:** polling wastes time when nothing happens; an interrupt costs time only when something does.
- **Interrupt latency:** from the event to the first useful instruction of the handler. Hard real-time systems promise a worst case.
- **Precise interrupts:** taken between instructions, so the interrupted code goes on as if nothing happened.
- **Level, not edge:** the pending flag holds the event until software takes it; nothing is lost while interrupts are off.

## Run it

Simulation (WSL; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup; a RISC-V GCC for the riscv-tests):

```sh
bash 2.sim/run-sim.sh                     # the program, then the riscv-tests; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh      # the backup: the same in Verilator
PARTS=fw SEED=7 bash 2.sim/run-sim.sh     # only the program; the third press at another random clock
WAVES=1 PARTS=fw bash 2.sim/run-sim.sh    # also 2.sim/tb_cpu123_lab14.fst, for 2.sim/tb_cpu123_lab14.wavecrux
PICS=1 PARTS=fw bash 2.sim/run-sim.sh     # also draw 0.doc/lab14-wave.png
bash 1.gowin/sw/build.sh                  # rebuild 1.gowin/src/prog_pkg.sv after a change to the program
```

The bench, [`tb_cpu123_lab14.sv`](2.sim/tb_cpu123_lab14.sv), sets `DEBOUNCE_CLKS` to 8. It makes a glitch shorter than that (no press), then three presses with bounces: two while the CPU sleeps, one while it prints. In every FETCH_INSTR it asks the reference whether an interrupt is due, and the core must take it in exactly that clock. It measures both latencies and checks the console and the LEDs.

<div align="center">
  <img alt="Timing diagram from the bench: irq_btn bounces, then stays high; 10 clocks after it settles, s2_level and pend rise; the CPU was in EXECUTE on wfi at 0x36c; WFI ends, FETCH_INSTR at 0x370 takes the interrupt (intr), mepc becomes 0x370, mcause 0x8000000b, mie (mstatus.MIE) goes to 0; the handler's first instructions at 0xbc: addi x2,x2,-128, then sw x1, sw x3, sw x4..." width="100%" src="0.doc/lab14-wave.png">
</div>

**WaveCrux:** open `2.sim/tb_cpu123_lab14.wavecrux` (*File > Open*) after a `WAVES=1` run; its RISC-V decoder lists the instructions.

The console (Tera Term), as the bench reads it:

```
CPU123 lab 14: press S2
S2: press 0x00000001, the interrupt came at mepc 0x00000370
S2: press 0x00000002, the interrupt came at mepc 0x00000370
S2: press 0x00000003, the interrupt came at mepc 0x000001d8
```

The first two presses found the CPU asleep in `wfi` (0x36c), so `mepc` is the instruction after it. The third came while `main()` was printing.

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                      # -> impl/pnr/cpu123_lab14.fs
openFPGALoader -b tangnano20k impl/pnr/cpu123_lab14.fs   # or the Gowin Programmer
```

Open tools, in WSL: `bash 3.apicula/run-apicula.sh` builds the same project with Yosys, nextpnr and Apicula, into `3.apicula/build/cpu123_lab14.fs`.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.41.0, xPack riscv-none-elf-gcc 15.2.0, Gowin EDA 1.9.12.04:

| Check | Result |
|---|---|
| Verilator lint of `cpu123_lab14` | clean |
| `tb_cpu123_lab14`, Verilator and JanusHDL `--strict --xprop merge`: 3990 instructions (JanusHDL 3993: press 3 falls at another random clock), 3 interrupts, each in the clock the reference says; the glitch: no press | ✅ |
| latency, pin to pending / pending to interrupt | 10 / 1 (in WFI), 10 / 1 (in WFI); running: 10 / 0 (Verilator), 10 / 1 (JanusHDL) |
| riscv-tests: lab 13's 51 (`rv32ui` + `rv32mi`), interrupt line low | 51 of 51 PASS |
| mutation: the interrupt ignores `mstatus.MIE`; WFI never wakes | both caught by the bench |
| Gowin, timing | met: 54 MHz, Fmax 54.8 MHz |
| Gowin, resources | 1995 logic (1806 LUT, 189 ALU), 459 registers, 6 BSRAM, 1 PLL |

**Status:** simulated; board test pending.

## Try it yourself

1. Remove `BUTTON = 1` from the handler. What does the bench say, and what would the board do?
2. Make the handler print the line itself, instead of `main()`. Press S2 twice quickly: what happens to the second press while the first prints?
3. A critical section: in `main()`, turn `mstatus.MIE` off around the read of `presses` and on again (`csrc`, `csrs`). Why is it not needed here, and when would it be?
4. **Bold:** measure, in the bench, the clocks from the pin to the first instruction of the C handler. Then write a handler in assembly that saves only what it uses. How many clocks does that save?

## Go further

- [Interrupt](https://en.wikipedia.org/wiki/Interrupt).
- [Switch debouncing](https://en.wikipedia.org/wiki/Switch#Contact_bounce): why a button needs it.

[Next: CPU123 lab 15: the timer >](../LAB_15---Timer/README.md)<!-- nav -->

-----------
#### End-of-Document
