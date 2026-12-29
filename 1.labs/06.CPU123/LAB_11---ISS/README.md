[< Prev: CPU123 lab 10: verification with riscv-tests](../LAB_10---Verification/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: CPU123 lab 12: VProc >](../LAB_12---VProc/README.md)<!-- nav -->

# CPU123 lab 11: the ISS

Before a chip is made, its software already runs, on the CPU written as a C program. Spike, the RISC-V reference simulator, is one; QEMU, which boots whole operating systems, is a fast cousin.

An instruction set simulator (ISS) is the RISC-V CPU as a C program. No gates, no clocks, just "what each instruction does". It runs millions of instructions a second on a PC.

**What you'll build:** no new hardware. Lab 10's programs run twice: on an ISS and on lab 9's RTL. Each run writes a trace, one line per instruction, and a script compares the two traces line by line. Then you plant a bug in the ALU and watch the first line that differs point at it.

<div align="center">
  <img alt="Lab 11's flow: a riscv-tests program (NAME.hex, built as in lab 10) runs on the ISS (wyvernSemi's rv32i_cpu, a C++ model: fetch, decode, execute in a loop, on an array of 32 registers; driven by our iss-trace.cpp) and on the RTL (lab 9's chip in JanusHDL or Verilator, every clock; tb_cpu123_lab11.sv writes the same lines). Each gives NAME.trace, one line per instruction. A compare, line by line, finds the first line that differs: the same means the RTL ran it right, a difference at line N means the bug is in that instruction. A trace line: 00000014 0020c733 x14=f00ff00f, the PC, the instruction, what it wrote. The planted bug, XOR doing OR: xor and xori differ at their first XOR, 36 of 39 stay the same. One known difference: ma_data, where the ISS traps on a misaligned load and lab 9 does it in hardware" width="100%" src="0.doc/lab11-flow.png">
</div>

**Where it lives:** every CPU team runs its RTL against a "golden" model, often an ISS, and compares the instructions as they retire. RISC-V cores do it with Spike or Sail, and the RISC-V Formal Interface (RVFI) is a standard trace port for it. Software teams use an ISS to run firmware before the board exists.

## How it works

| File | Its job |
|---|---|
| [`2.iss/iss-trace.cpp`](2.iss/iss-trace.cpp) | our driver for the ISS: loads a program, runs it, writes `NAME.trace` |
| [wyvernSemi `rv32`](../../../5.sim/0.models/wyvernsemi/rv32) | the ISS itself, with our fixes ([`rv32-fixes.patch`](../../../5.sim/0.models/wyvernsemi/rv32-fixes.patch)) |
| [`3.sim/tb_cpu123_lab11.sv`](3.sim/tb_cpu123_lab11.sv) | lab 9's chip, each program in turn; writes the RTL's trace |
| [`3.sim/run-sim.sh`](3.sim/run-sim.sh) | builds the ISS, the programs (lab 10's) and the bench, runs both, compares |

### What an ISS is

An ISS is a loop: fetch the word at the PC, decode it, execute it, and write the result into an array of 32 registers or a model of memory. That is the RISC-V specification in a form you can run. Ours is the rv32 ISS of [wyvernSemi](https://github.com/wyvernSemi/riscV), the one eduSOC and wireguard-fpga use. It is a C++ class, so a driver of 150 lines can load a program, step it and see every register and memory write.

### A trace, and a compare

Both runs write the same kind of line for each instruction:

```
00000014 0020c733 x14=f00ff00f
```

That line holds the PC, the instruction, and what it wrote: a register (`x14=...`) or memory (`m00001ffc=...`, its bytes). A store to TOHOST ends a program, as in lab 10. Then `run-sim.sh` compares the two files and prints the first line that differs, for each program. The bench in lab 10 checks the RTL against a model inside the simulation. Here the two CPUs never meet: each one only writes a file. That is how a team compares RTL with a model written by someone else, in another language.

### The bug you plant

`run-sim.sh` makes a copy of lab 9's core in which XOR does OR, and runs all the programs again:

```
xor: first difference, instruction 6
  ISS: 00000014 0020c733 x14=f00ff00f
  RTL: 00000014 0020c733 x14=ff0fff0f
```

Only `xor` and `xori` change, each at its first XOR. The other programs never use it.

### The one expected difference

`ma_data` reads a word from an address that is not a multiple of 4. RISC-V allows two answers: do it (lab 8 does, in hardware) or trap. wyvernSemi's ISS traps, so its trace differs at instruction 5: `trap` where the RTL loaded the value. The ISS then loops through its trap address until `iss-trace` stops it at 20,000 instructions. `run-sim.sh` knows this and checks that it is exactly that: a load the ISS traps on.

## The real-life concept

- **Golden model:** a slow, simple, trusted description of what must happen. The fast, complex design is checked against it.
- **Trace compare:** two runs, one line per retired instruction, compared. The first mismatch is where to look.
- **Fault injection:** plant a bug on purpose to prove that the check can catch it.
- **ISS speed:** about 2 million instructions a second inside `iss-trace`, and no timing. The RTL simulation of the same programs takes longer, but it knows every clock.

## Run it

Simulation (WSL; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 as the backup; g++ for the ISS; a RISC-V GCC: xPack `riscv-none-elf-gcc` or Ubuntu's `gcc-riscv64-unknown-elf`):

```sh
bash 3.sim/run-sim.sh                          # both runs: clean, then the planted bug
SIMS=verilator bash 3.sim/run-sim.sh           # the backup: the same in Verilator
PARTS=clean TESTS="add xor" bash 3.sim/run-sim.sh   # only these
WAVES=1 PARTS=clean bash 3.sim/run-sim.sh      # also 3.sim/tb_cpu123_lab11.fst, for 3.sim/tb_cpu123_lab11.wavecrux
```

The traces are in `3.sim/output/iss` and `3.sim/output/rtl.PART.SIM`. The exit code is 0 only when each part comes out as it must.

### The ISS in eduSOC

In eduSOC the same ISS takes eduBOS5's place inside VProc ([lab 12](../LAB_12---VProc/README.md)), and runs the same firmware image on the same RTL peripherals:

```sh
cd 5.sim
make soc-iss                         # every program, checked as on the RTL
make soc-iss APPS="main rtc"         # some
```

The ISS's options (timing model, `-r` to disassemble as it runs, `-g` for gdb) are set in [`5.sim/4.soc-vproc/vusermain.cfg`](../../../5.sim/4.soc-vproc/vusermain.cfg). The full list is the `-h` text in [`iss/vuserutils.cpp`](../../../5.sim/4.soc-vproc/iss/vuserutils.cpp). How it works: [`5.sim/4.soc-vproc`](../../../5.sim/4.soc-vproc/README.md).

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.41.0, xPack riscv-none-elf-gcc 15.2.0, g++ 15.2:

| Check | Result |
|---|---|
| 39 programs on the ISS | 30,456 instructions (20,000 of them `ma_data` looping on its trap), about 2 million a second |
| the same on lab 9's RTL, JanusHDL and Verilator | 38 of 39 traces the same; `ma_data` differs as expected |
| the planted XOR bug | `xor` and `xori` differ at their first XOR; 36 of 39 the same |

**Status:** simulated. No board build: nothing new in the hardware.

## Try it yourself

1. Plant another bug: make SRA shift in 0s, as in lab 10. Which programs differ, and at which instruction?
2. Run `run-sim.sh` with `TESTS=ma_data` and read both traces around instruction 5. What did each CPU do?
3. Time both runs for all 39 programs. How many times faster is the ISS?
4. **Bold:** add the cycle count to each RTL trace line. Which instruction takes the longest on lab 9's CPU?

## Go further

- [Spike](https://github.com/riscv-software-src/riscv-isa-sim), the RISC-V ISA simulator: the golden model many RISC-V cores are checked against.
- [Instruction set simulator](https://en.wikipedia.org/wiki/Instruction_set_simulator) and [QEMU](https://en.wikipedia.org/wiki/QEMU).

[Next: CPU123 lab 12: VProc >](../LAB_12---VProc/README.md)<!-- nav -->

-----------
#### End-of-Document
