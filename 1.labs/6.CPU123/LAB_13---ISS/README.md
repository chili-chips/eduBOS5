[Back to **eduBOS5**](../../../README.md)

# CPU123 lab 13: the ISS (planned)

An instruction set simulator: the RISC-V CPU as a C program. No gates, no clocks, just "what each instruction does". Millions of instructions a second on a PC.

- **What it is:** fetch, decode, execute, in a loop, on an array of registers and a model of memory; the specification you can run;
- **why a CPU designer wants one:**
  - run the firmware before the hardware exists;
  - a golden reference: run the same program on the ISS and on the RTL, compare every retired instruction (the RVFI trace); the first difference is the bug;
  - debug with gdb, at full speed;
- **its limits:** no timing (unless a timing model is added), no peripherals but the ones you model.

**Try it:** run a program of lab 12 on the ISS and on eduBOS5's RTL, compare the traces; plant a bug in the ALU and see the first mismatch.

**Ours:** the rv32 ISS of [wyvernSemi](https://github.com/wyvernSemi/riscV), with our improvements, as wireguard-fpga uses it.

-----------
#### End-of-Document
