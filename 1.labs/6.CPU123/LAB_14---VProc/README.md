[Back to **eduBOS5**](../../../README.md)

# CPU123 lab 14: VProc (planned)

A virtual processor: C code running on your PC that drives a bus inside the RTL simulation, as if a CPU were there.

- **What it is:** [VProc](https://github.com/wyvernSemi/vproc) (wyvernSemi) links a C/C++ program to the simulator (Verilator here). Each memory read or write of the program becomes a bus transaction on the RTL's ports;
- **why:**
  - test a peripheral (UART, frame buffer, RTC) with a C driver before the CPU can run it;
  - the same driver code later runs on eduBOS5 unchanged: write it once;
  - fast: no CPU to simulate, only the bus;
- **VProc + the ISS (lab 13):** the ISS runs real RISC-V code, VProc puts its loads and stores on the bus: the firmware binary against the real peripherals, without the CPU's RTL.

**Try it:** drive the frame buffer of [3.fake-frame-buffer](../../3.fake-frame-buffer) from C through VProc: the CPU's job in [8.TetriSaraj-Bare](../../8.TetriSaraj-Bare), before there is a CPU.

**Ours:** as in wireguard-fpga's co-simulation: one HAL for the hardware, the firmware and the bench.

-----------
#### End-of-Document
