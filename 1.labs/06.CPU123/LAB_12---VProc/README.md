[< Prev: CPU123 lab 11: the ISS](../LAB_11---ISS/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: CPU123 lab 13: CSRs and traps >](../LAB_13---CSRs&Traps/README.md)<!-- nav -->

# CPU123 lab 12: VProc

Test a driver before there is a CPU to run it.

A virtual processor is C code that runs on your PC and drives a bus inside the RTL simulation, as if a CPU were there.

**What you'll build:** a C driver for the fake frame buffer of [03.fake-frame-buffer](../../03.fake-frame-buffer), and a program that writes "HELLO FROM C" on the screen, then changes it to "NO CPU NEEDED" during the blanking time. There is no CPU anywhere: [VProc](https://github.com/wyvernSemi/vproc) turns each of the program's register writes and reads into a bus cycle on the frame buffer's port. The bench checks every pixel of every frame.

<div align="center">
  <img alt="Lab 12: on the PC, a normal gcc program: main.c (the text, the font, the checks) calls ffb.c, the frame buffer's driver, which calls hal.h's reg_wr() and reg_rd(); with VPROC defined these call VProc's VWrite() and VRead(). In the simulator (JanusHDL or Verilator) the VProc module puts each write or read on the bus (addr, wdata, we, rd) of the fake frame buffer (lab 03, as it is: a map of 40 x 30 tiles, a charset of tile pictures), which the video timing (1280 x 720, x and y counters) reads out as pixels; the bench keeps a shadow model and checks every pixel of every frame; DUMP=1 saves PPM pictures. Without VPROC the same ffb.c builds for a RISC-V CPU: each access a load or store through a volatile pointer" width="100%" src="0.doc/lab12-vproc.png">
</div>

**Where it lives:** chip teams test drivers and firmware long before the silicon, and often before the CPU's RTL is ready. They use virtual processors, bus functional models (BFMs) and co-simulation. wireguard-fpga's bench works this way: one hardware abstraction layer (HAL) serves the hardware, the firmware and the bench.

## How it works

| File | Its job |
|---|---|
| [`2.sw/hal.h`](2.sw/hal.h) | the one place that knows how a register is reached: a VProc cycle, or a pointer |
| [`2.sw/ffb.h`](2.sw/ffb.h), [`ffb.c`](2.sw/ffb.c) | the driver: a tile of the map, a row of a tile picture, the vblank flag |
| [`2.sw/main.c`](2.sw/main.c) | the program: a 5x7 font scaled into tiles, the two lines, a read-back check |
| [`2.sw/vproc_main.c`](2.sw/vproc_main.c) | `VUserMain0()`: VProc's entry, where the C starts in the simulation |
| [`2.sim/tb_cpu123_lab12.sv`](2.sim/tb_cpu123_lab12.sv) | the frame buffer, the video timing, the VProc module, the checks |
| [`2.sim/run-sim.sh`](2.sim/run-sim.sh) | builds VProc and the C for the PC, then the bench |

### One driver, two places to run it

`ffb.c` never touches the hardware itself. It calls `reg_wr()` and `reg_rd()` from `hal.h`:

```c
#ifdef VPROC
static inline void reg_wr(uint32_t addr, uint32_t data) {
  VWrite(addr, data, 0, 0);                // a bus cycle in the simulation
}
#else
static inline void reg_wr(uint32_t addr, uint32_t data) {
  *(volatile uint32_t *)addr = data;       // a store on the CPU
}
#endif
```

Built with `-DVPROC` for the PC, each call waits until the simulation has done the bus cycle. Built for a RISC-V CPU, it is a plain store. The driver is the same file in both.

### How VProc works

VProc is a small C library and an HDL module. The simulator calls into the C code (through VPI or DPI) on each clock. The C program runs beside the simulation, as a coroutine on the simulator's own thread (our patch; upstream VProc uses a thread). Each `VWrite()` or `VRead()` hands one bus request to the HDL module, which drives the bus until the bench acknowledges it; then the C goes on. To the frame buffer, it looks like a CPU that only does loads and stores.

### What the bench checks

| Check | How |
|---|---|
| every pixel of every frame | a shadow copy of the map and charset, from the bus writes; the slow, obvious way: tile = x / 32, y / 24 |
| the text row | each frame shows "HELLO FROM C" until one shows "NO CPU NEEDED", and then only that |
| no tearing | from phase 1 on, the program writes only while vblank is 1 |
| the program's own read-back | it reads every word it wrote and reports its errors: 0 |

<div align="center">
  <img alt="The text row of two frames from the bench, one above the other: HELLO FROM C in the first, NO CPU NEEDED in the second, amber letters on dark blue" width="100%" src="0.doc/lab12-frames.png">
</div>

## The real-life concept

- **Hardware/software co-simulation:** real software against real RTL, before the CPU exists.
- **HAL:** one thin layer decides how a register is reached; everything above it is portable.
- **Bus functional model:** a model that does only bus cycles, with no CPU inside.
- **Frame timing:** change the screen in the blanking time, or it tears.

## Run it

Simulation (WSL; [JanusHDL](https://que.no/janushdl) or [Verilator](https://verilator.org) 5; gcc):

```sh
bash 2.sim/run-sim.sh                     # JanusHDL; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh      # the backup: the same in Verilator, much faster here
DUMP=1 bash 2.sim/run-sim.sh              # also the frames as PPM, and 0.doc/lab12-frames.png
WAVES=1 bash 2.sim/run-sim.sh             # also 2.sim/tb_cpu123_lab12.fst, for 2.sim/tb_cpu123_lab12.wavecrux
```

### VProc in eduSOC

In eduSOC, the firmware of `4.sw` runs on the PC the same way, compiled with `VPROC`. [`edusoc.h`](../../../4.sw/edusoc.h) makes each `CSR()` access a VProc bus cycle, with the same `csr.h` and driver code as on eduBOS5:

```sh
cd 5.sim
make soc-native                      # every program, checked as on the RTL
make soc-native APPS="main video"    # some
```

How it works: [`5.sim/4.soc-vproc`](../../../5.sim/4.soc-vproc/README.md). With the ISS of [lab 11](../LAB_11---ISS/README.md) inside VProc (`make soc-iss`), real RISC-V code runs instead: the firmware binary against the real peripherals, without the CPU's RTL.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.38.0, gcc 15.2, 2026-12-12 (the benches: 2026-12-15):

| Check | Result |
|---|---|
| 11,264 bus writes from C; 4 frames, every pixel | ✅ in JanusHDL (114 s) and Verilator (2.4 s) |
| writes only in the blanking, read-back errors | ✅ 0 |

**Status:** simulated. No board build: there is no CPU yet to run the driver; [08.TetriSaraj-Bare](../../08.TetriSaraj-Bare) does it on eduBOS5.

## Try it yourself

1. Change the colours (`BG`, `FG` in `main.c`) and look at the new `lab12-frames.png` (`DUMP=1`).
2. Remove the `ffb_wait_vblank()` before the second line. Which check fails, and why would you see it on a screen?
3. Write a third line, centred on row 16, in the same blanking time. Does it fit before the frame starts?
4. **Bold:** add a `reg_rd()` of every tile after the program ends, and count the bus cycles. How long would a CPU at 54 MHz take for them?

## Go further

- [VProc](https://github.com/wyvernSemi/vproc): the virtual processor, and its documentation.
- [Hardware-software co-simulation](https://en.wikipedia.org/wiki/Co-simulation): co-simulation in general.

[Next: CPU123 lab 13: CSRs and traps >](../LAB_13---CSRs&Traps/README.md)<!-- nav -->

-----------
#### End-of-Document
