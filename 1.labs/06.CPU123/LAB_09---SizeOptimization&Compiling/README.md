[< Prev: CPU123 lab 8: loads and stores, aligned or not](../LAB_08---LOAD&STOREunaligned/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: CPU123 lab 10: verification with riscv-tests >](../LAB_10---Verification/README.md)<!-- nav -->

# CPU123 lab 9: a smaller core, and C on it

Write `c = a + b` and later `d = e + f`, and the synthesis builds two adders. Lab 8's core adds `rs1 + something` in four places and compares in eight. One adder could do all of it: only one instruction runs at a time. And once the core is small and fast, it is time to stop writing assembly.

**What you'll build:** lab 8's core with each kind of math done once: one adder-subtractor, one shifter, one `pc + imm` adder. The step counter goes: the CPU runs at 54 million steps a second. A program in C, built with GCC, finds the primes below 64 and shows them on the LEDs, timed by a millisecond counter.

<div align="center">
  <img alt="The shared units of lab 9's core: rs1 and op2 (rs2, or the S or I immediate) into one adder-subtractor, which gives ADD, SUB and ADDI, the load/store address, the JALR target, and the compares from its carry, sign and zero (SLT, SLTU, the six branches). One shifter: right by shamt, SRA with the sign, SLL by flipping the bits, shifting right and flipping back. One pc + imm adder for JAL, branches and AUIPC; pc + 4. Gowin's counts for the core alone: lab 8 251 ALU cells and 1164 LUTs, lab 9 112 ALU cells and 1167 LUTs" width="100%" src="0.doc/lab9-blocks.png">
</div>

**Where it lives:** resource sharing is how small cores, such as SERV, PicoRV32 and the cores in microcontrollers, save area. And `start.S` + `linker.ld` + `main.c` is how every bare-metal program, from an Arduino sketch to a boot loader, starts.

## How it works

| Block | Its job |
|---|---|
| [`cpu123_lab9`](1.gowin/src/cpu123_lab9.sv) | the chip: PLL, S1, the core at full speed, the memory, the I/O (LEDs, ticks) |
| [`cpu123_core`](1.gowin/src/cpu123_core.sv) | lab 8's core, its math shared; FENCE runs as a NOP |
| [`cpu123_mem`](1.gowin/src/cpu123_mem.sv) | as in lab 8 |
| [`main.c`](1.gowin/sw/main.c) | the sieve of Eratosthenes, then the primes and a running light on the LEDs |
| [`start.S`](1.gowin/sw/start.S) | registers to 0, the stack pointer, `.bss` to 0, then `main()` |
| [`linker.ld`](1.gowin/sw/linker.ld) | where code, data and stack go in the 8 KB |
| [`build.sh`](1.gowin/sw/build.sh) | GCC, then [`make-mem.sh`](../0.common/make-mem.sh): [`prog_pkg.sv`](1.gowin/src/prog_pkg.sv) |

| On the board | What it does |
|---|---|
| **S1** | reset: the program starts again |
| LED5 to LED0 | what `main.c` writes to `LEDS`: the primes 2 to 61 in binary, half a second each, then a running light |

### One unit, many jobs

| Unit | Lab 8 | Lab 9 |
|---|---|---|
| rs1 + something | 4 adders (ADD/SUB, load/store address, JALR, ...) | 1 adder-subtractor: `sum = rs1 + (op2 ^ {32{sub}}) + sub` |
| compares | one per SLT, SLTU and branch | from the subtraction: equal = zero, unsigned less = no carry, signed less = sign (or rs1's sign if the signs differ) |
| shifts | left and right shifters | one right shifter; SLL flips the bits, shifts right, flips back (only wires and a mux) |
| pc + something | 3 adders (JAL, branch, AUIPC) | 1: one immediate is picked first |

Gowin's synthesis, the core alone:

| Core | ALU cells (adder bits) | LUTs | Registers |
|---|---|---|---|
| lab 8 | 251 | 1164 | 157 |
| lab 9 | **112** | 1167 | 157 |

139 adder bits went. The LUTs stayed: every shared unit needs a multiplexer at its inputs, and multiplexers are LUTs. Sharing the shifter alone saves 31 LUTs (a build with two shifters: 1276). Area results are not additive: sharing one more unit can save nothing in LUTs, or even cost some. Measure each step. Sharing can also cost speed, as the shared unit sits at the end of a longer path; here Fmax is the same (54.7 MHz, lab 8 54.1).

### From C to the chip

<div align="center">
  <img alt="The build: main.c, start.S and linker.ld into riscv-none-elf-gcc (-march=rv32i -mabi=ilp32 -Os -ffreestanding -nostdlib -T linker.ld), giving prog.elf and its listing; make-mem.sh turns it into prog_pkg.sv, the memory's contents, for Gowin's bitstream and for the bench, which builds its own" width="100%" src="0.doc/lab9-build.png">
</div>

There is no C library and no operating system. So `start.S` does what a C program expects before `main()`: every register 0, `sp` at the top of the memory, the zero-initialized globals (`.bss`) zeroed. `-march=rv32i`: this CPU has no multiply or divide, so GCC must not use them (`main.c` needs neither, so no library is needed for them either).

<div align="center">
  <img alt="The address map: bit 31 picks memory (0) or I/O (1). Memory, 8 KB from 0: .text with start.S first, .rodata and .data, .bss, free space, the stack from 0x2000 down; it repeats up to 0x7fff_ffff. I/O: the LED register at 0x8000_0000, the tick counter at 0x8000_0004, TOHOST at 0x8000_0008 for lab 10's bench; other I/O addresses read 0" width="100%" src="0.doc/lab9-memmap.png">
</div>

**I/O is just addresses.** In C, `LEDS` and `TICKS` are `volatile` pointers to 0x8000_0000 and 0x8000_0004. `volatile` makes the compiler do every access: without it, `wait_ms()` would read `TICKS` once and loop for ever.

**S1 resets the CPU, not the memory.** The FPGA loads the program and its data once, at configuration. After S1, `start.S` zeroes `.bss` again, but `.data` keeps what the program left there. Keep such data `const`, or set it in `main()`.

## The real-life concept

- **Resource sharing**: area for multiplexers and, sometimes, speed. A size/speed choice, made by measuring.
- **Bare-metal start-up**: crt0 (`start.S`), a linker script, `main()`; on a microcontroller the start-up also copies `.data` from flash to RAM.
- **Memory-mapped I/O** with `volatile`: how drivers reach hardware.
- **Cross-compiling**: GCC on a PC, code for another CPU.

## Run it

Simulation (WSL; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup; a RISC-V GCC is optional):

```sh
bash 2.sim/run-sim.sh            # builds main.c if a GCC is there, compares, lints, runs the bench
SIMS=verilator bash 2.sim/run-sim.sh # the backup: the same in Verilator
WAVES=1 bash 2.sim/run-sim.sh    # also 2.sim/tb_cpu123_lab9.fst, for its WaveCrux session 2.sim/tb_cpu123_lab9.wavecrux
PICS=1 bash 2.sim/run-sim.sh     # also draw 0.doc/lab9-wave.png (Python 3, matplotlib)
CROSS=riscv64-unknown-elf- bash 2.sim/run-sim.sh  # Ubuntu's GCC (gcc-riscv64-unknown-elf)
bash 1.gowin/sw/build.sh         # rebuild 1.gowin/src/prog_pkg.sv after a change to main.c
```

The bench, [`tb_cpu123_lab9.sv`](2.sim/tb_cpu123_lab9.sv), runs the chip with a tick every 2 clocks and checks every instruction against [`rv32i_ref_pkg`](../0.common/rv32i_ref_pkg.sv), I/O reads included. The LEDs must show the primes 2 to 61, then the running light and the first primes again, 32 values in all, and the ticks must never go back. Whatever GCC built, the bench checks the code it made.

<div align="center">
  <img alt="Timing diagram from the bench, clocks 2729 to 2747: sw x8,0(x18) writes 2 to the LED register at 0x80000000 (dmem_io high, dmem_we 1111), and led becomes 2; then the call to wait_ms(500): addi, auipc, jalr; inside, lui x15,0x80000 and lw x13,4(x15) reads the tick counter at 0x80000004: rf_wdat 0x55a, the ticks value" width="100%" src="0.doc/lab9-wave.png">
</div>

**WaveCrux:** open `2.sim/tb_cpu123_lab9.wavecrux` (*File > Open*) after a `WAVES=1` run; its RISC-V decoder lists the instructions.

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                     # -> impl/pnr/cpu123_lab9.fs
openFPGALoader -b tangnano20k impl/pnr/cpu123_lab9.fs   # or the Gowin Programmer
```

Open tools, in WSL: `bash 3.apicula/run-apicula.sh` builds the same project with Yosys, nextpnr and Apicula, into `3.apicula/build/cpu123_lab9.fs`.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.41.0, xPack riscv-none-elf-gcc 15.2.0, Gowin EDA 1.9.12.04:

| Check | Result |
|---|---|
| `prog_pkg.sv` is `main.c` built now: 106 words (424 bytes) | same |
| Verilator lint of `cpu123_lab9` | clean |
| `tb_cpu123_lab9`, Verilator and JanusHDL `--strict --xprop merge`: 8497 instructions, 2362 tick reads, 32 LED values | ✅ |
| lab 10: the riscv-tests on this CPU | 39 of 39 pass |
| eduBOS5 `run-lint.sh`, all phases; `run-format.sh --check`; LintCrux | 0 findings; clean; clean |
| Gowin, timing | met: 54 MHz, Fmax 54.7 MHz |
| Gowin, resources | 1410 logic (1245 LUT, 165 ALU), 254 registers, 6 BSRAM, 1 PLL |

The chip has more LUTs than lab 8's (1176) though the core has the same: the I/O, the tick counter, and the LEDs driven by the program.

**Status:** simulated; board test pending.

## Try it yourself

1. Change `main.c` to show the primes below 50, or faster. Build, run the bench, then the board.
2. Remove `volatile` from `TICKS`, build, and find `wait_ms` in `1.gowin/sw/output/prog.lst`. What did GCC make of the loop?
3. Show `LEDS = TICKS * n;` instead of `LEDS = n;`. What does the linker say (`__mulsi3`), and why? Then try `n * 3`: why does that one build?
4. **Bold:** share the `pc + imm` adder with the adder-subtractor too. What do you need to multiplex, and does the count go down?

## Go further

- [SERV](https://github.com/olofk/serv): the smallest RISC-V core, one bit at a time.
- [GCC RISC-V options](https://gcc.gnu.org/onlinedocs/gcc/RISC-V-Options.html): `-march`, `-mabi` and the rest.
- [Sieve of Eratosthenes](https://en.wikipedia.org/wiki/Sieve_of_Eratosthenes): the algorithm in `main.c`.

[Next: CPU123 lab 10: verification with riscv-tests >](../LAB_10---Verification/README.md)<!-- nav -->

-----------
#### End-of-Document
