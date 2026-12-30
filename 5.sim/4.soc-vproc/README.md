[Back to **README**](../../README.md)

# 5.sim/4.soc-vproc

eduSOC with a virtual CPU: [VProc](https://github.com/wyvernSemi/vproc) (wyvernSemi) in place of eduBOS5. The rest of the SoC is the RTL, and the bench is the same [`tb_soc.sv`](../2.soc-rtl/tb_soc.sv) with the same checks.

```sh
CPU=native bash ../2.soc-rtl/run-soc.sh        # or: make soc-native (in 5.sim)
CPU=iss    bash ../2.soc-rtl/run-soc.sh        # or: make soc-iss
CPU=iss APPS="main rtc" bash ../2.soc-rtl/run-soc.sh
```

| `CPU=` | What runs the firmware | Lab |
|---|---|---|
| `rtl` (default) | eduBOS5, the RTL | |
| `native` | the C firmware itself, compiled for the PC | [lab 12](../../1.labs/06.CPU123/LAB_12---VProc/README.md) |
| `iss` | the rv32 ISS, running the RV32IM firmware that IMEM holds | [lab 11](../../1.labs/06.CPU123/LAB_11---ISS/README.md) |

## How

`run-soc.sh` swaps one file of the RTL list: [`soc_cpu.VPROC.sv`](soc_cpu.VPROC.sv) for `2.rtl/3.eduSOC/soc_cpu.EDUBOS5.sv`. Same module, same ports. Inside, VProc node 0 turns each load and store of the program into a bus cycle: IMEM (port B), DMEM, or the fabric, by address, as eduBOS5 does. Page `0xF` is the model's own: the cycle counter (`rdcycle` on eduBOS5).

- **Native:** [`cosim-build.sh`](cosim-build.sh) compiles `4.sw` for the PC as C++, with `VPROC` defined. [`edusoc.h`](../../4.sw/edusoc.h) then turns `CSR()`, `SDRAM[]`, `SDRAM8[]`, `VCELL[]`, `VGLYPH[]` and `cycles()` into calls to [`native/cosim_hal.cpp`](native/cosim_hal.cpp): one bus cycle each. Same headers, same `csr.h`, same driver code as on the chip. All programs are linked in; `+APP` picks one.
- **ISS:** the [rv32 ISS](https://github.com/wyvernSemi/rv32) runs the firmware binary. At each release of the CPU reset, `soc_cpu.VPROC.sv` copies IMEM into the ISS's memory, so it runs what eduBOS5 would (the bench's program, a UART load). Fetches and IMEM constants come from that copy; DMEM, CSR, video and SDRAM are bus cycles ([`vusermain.cfg`](vusermain.cfg): `-x`, `-X`). The ISS counts clocks with eduBOS5's timing model and keeps the simulation in step. Options: `iss/vuserutils.cpp`; gdb: `-g`, then `target remote :49152`.
- **The CPU reset** (the SoC's, or the UART loader's `IMWR`): the ISS starts again at 0; native code starts `main()` again. Native static variables keep their values.

- **Simulators:** Verilator links the C side into the bench (`verilator.args`); JanusHDL loads it as a shared library, `libcosim.so`, through DPI-C (`jhdl.args`: `--sv-lib`). `cosim-build.sh` builds both; `SIMS=janushdl` picks JanusHDL.

Write firmware for both: registers through `CSR()`, memories by index (`SDRAM[i]`, `SDRAM8[i]`), never through a pointer of your own. End a program with `idle_forever()`, not an empty `for (;;)`: native code runs on the simulator's thread, so a loop without a HAL call stops the simulation's time.

## The models

| Folder | What | Licence |
|---|---|---|
| [`0.models/wyvernsemi`](../0.models/wyvernsemi) | VProc `ae80e5b5` (1.13.4), mem_model `c7b9c62` (its C model only), rv32 `774d84fa` (1.3.3), as upstream (LF line ends), and our patches: `vproc-coroutine.patch` (the program runs as a coroutine on the simulator's thread), `vproc-hdl.patch` (no `` `timescale ``, no `#0`), `rv32-fixes.patch` (a store's clocks, the timer check, no disassembly after a reset). `cosim-build.sh` applies them to a copy | GPL-3.0-or-later |
| `iss/` | the ISS on VProc: from wireguard-fpga and openPCIE (newer: openPCIE's eduBOS5 filter, RV32IM and the counters, its measured 3-state timing; wireguard's `soc_if` wrapper). Their UART, cache and software interrupt models are left out | BSD-3-Clause |
| `native/`, `cosim_dpi.cpp`, `soc_cpu.VPROC.sv` | ours | BSD-3-Clause |

## Numbers

Measured on 13 of `run-soc.sh`'s programs, each CPU (Verilator 5.055, three benches side by side on a busy 16-core PC; wall time of the runs, without the builds):

| CPU | Runs passing | Wall time |
|---|---|---|
| `rtl` | 13 of 13 | 1378 s |
| `native` | 13 of 13 | 700 s |
| `iss` | 13 of 13 | 717 s |

The SoC's RTL (SDRAM, video, peripherals) costs most of the time, so the virtual CPU only halves it. The RTC check shows the timing: from the set to the first read, 148 ns (RTL), 64 ns (native), 138 ns (ISS); the cycle counter against the RTC over 20 us, 630, 230 and 490 ns ahead.

-----------
#### End-of-Document
