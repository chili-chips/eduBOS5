[< Prev: CPU123 lab 11: the ISS](../LAB_11---ISS/README.md) · [Back to **eduBOS5**](../../../README.md)<!-- nav -->

# CPU123 lab 12: VProc (planned)

Test a driver before there is a CPU to run it.

A virtual processor: C code running on your PC that drives a bus inside the RTL simulation, as if a CPU were there.

- **What it is:** [VProc](https://github.com/wyvernSemi/vproc) (wyvernSemi) links a C/C++ program to the simulator (Verilator here). Each memory read or write of the program becomes a bus transaction on the RTL's ports;
- **why:**
  - test a peripheral (UART, frame buffer, RTC) with a C driver before the CPU can run it;
  - the same driver code later runs on eduBOS5 unchanged: write it once;
  - fast: no CPU to simulate, only the bus;
- **VProc + the ISS (lab 11):** the ISS runs real RISC-V code, VProc puts its loads and stores on the bus: the firmware binary against the real peripherals, without the CPU's RTL.

**Try it:** drive the frame buffer of [03.fake-frame-buffer](../../03.fake-frame-buffer) from C through VProc: the CPU's job in [08.TetriSaraj-Bare](../../08.TetriSaraj-Bare), before there is a CPU.

**Ours:** as in wireguard-fpga's co-simulation: one HAL for the hardware, the firmware and the bench. In eduSOC the firmware of `4.sw` runs on the PC, compiled with `VPROC`: [`edusoc.h`](../../../4.sw/edusoc.h) makes each `CSR()` access a VProc bus cycle, with the same `csr.h` and driver code as on eduBOS5:

```sh
cd 5.sim
make soc-native                      # every program, checked as on the RTL
make soc-native APPS="main video"    # some
```

How it works: [`5.sim/4.soc-vproc`](../../../5.sim/4.soc-vproc/README.md).

[Next: CPU123 lab 13: CSRs and traps >](../LAB_13---CSRs&Traps/README.md)<!-- nav -->

-----------
#### End-of-Document
