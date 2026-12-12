[< Prev: CPU123 lab 10: verification with riscv-tests](../LAB_10---Verification/README.md) · [Back to **eduBOS5**](../../../README.md)<!-- nav -->

# CPU123 lab 11: the ISS (planned)

Before a chip is made, its software already runs, on the CPU written as a C program. Spike, the RISC-V reference simulator, is one; QEMU, which boots whole operating systems, is a fast cousin.

An instruction set simulator: the RISC-V CPU as a C program. No gates, no clocks, just "what each instruction does". Millions of instructions a second on a PC.

- **What it is:** fetch, decode, execute, in a loop, on an array of registers and a model of memory; the specification you can run;
- **why a CPU designer wants one:**
  - run the firmware before the hardware exists;
  - a golden reference: run the same program on the ISS and on the RTL, compare every retired instruction (the RVFI trace); the first difference is the bug;
  - debug with gdb, at full speed;
- **its limits:** no timing (unless a timing model is added), no peripherals but the ones you model.

**Try it:** run a program of lab 10 on the ISS and on eduBOS5's RTL, compare the traces; plant a bug in the ALU and see the first mismatch.

**Ours:** the rv32 ISS of [wyvernSemi](https://github.com/wyvernSemi/riscV), with our improvements, as wireguard-fpga uses it. In eduSOC it takes eduBOS5's place inside VProc ([lab 12](../LAB_12---VProc/README.md)), and runs the same firmware image on the same RTL peripherals:

```sh
cd 5.sim
make soc-iss                         # every program, checked as on the RTL
make soc-iss APPS="main rtc"         # some
```

The ISS's options (timing model, `-r` to disassemble as it runs, `-g` for gdb): set in [`5.sim/4.soc-vproc/vusermain.cfg`](../../../5.sim/4.soc-vproc/vusermain.cfg); the full list is the `-h` text in [`iss/vuserutils.cpp`](../../../5.sim/4.soc-vproc/iss/vuserutils.cpp). How it works: [`5.sim/4.soc-vproc`](../../../5.sim/4.soc-vproc/README.md).

## Go further

- [Spike](https://github.com/riscv-software-src/riscv-isa-sim), the RISC-V ISA simulator: the golden model many RISC-V cores are checked against.
- [Instruction set simulator](https://en.wikipedia.org/wiki/Instruction_set_simulator) and [QEMU](https://en.wikipedia.org/wiki/QEMU).

[Next: CPU123 lab 12: VProc >](../LAB_12---VProc/README.md)<!-- nav -->

-----------
#### End-of-Document
