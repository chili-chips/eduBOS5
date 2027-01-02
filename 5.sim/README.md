[Back to **README**](../README.md)

# 5.sim: simulation

JanusHDL is the primary simulator: 4-state, X propagation, the default of every bench but one, and the gating CI job. Verilator is the backup: the same benches by a switch (`SIMS=verilator`), also in CI, and the default of the eduSOC bench, where JanusHDL takes about 100 times as long. Icarus Verilog is in the stack for learning and completeness.

<div align="center">
  <img alt="One bench: swap the CPU, keep the SoC. The CPU socket of the eduSOC bench takes eduBOS5's RTL, the rv32 ISS or native C through VProc (wyvernSemi); PeakRDL generates the CSR; the SoC runs on JanusHDL (primary) or Verilator (backup); out come waves in WaveCrux with its RISC-V decoder, the HDMI screen as PNG and the speaker as .wav" width="100%" src="../0.doc/images/simulation.one-bench.png">
</div>

| Folder | What |
|---|---|
| [`0.models`](0.models/README.md) | the device models, the screen and speaker monitors, wyvernSemi's VProc and ISS; usable in your own design |
| [`1.core`](1.core) | the five benches of the core |
| [`2.soc-rtl`](2.soc-rtl/README.md) | the eduSOC bench |
| [`3.blocks`](3.blocks) | block benches: the RTC, the machine timer (`run-mtimer.sh`: `mtimer.sv`, PLUS_RTOS), DMEM (`run-soc-ram.sh`: `soc_ram.sv`, both ports and byte writes against a model, the fabric waiting when both name one word), IMEM (`run-imem.sh`: `imem.sv` in words and in halfwords, `PLUS_RVC`: fetches at any 2-byte address, loads, UART writes against a model), the instruction cache (`run-icache.sh`: `icache.sv` with its lines in IMEM's top 4 KB, lab 10's tests and `fence_i.S` traced against the ISS, with the cache in and out, `PLUS_RVC` too; `BUG=1`, `BUG=2` plant a stale tag and a missed `fence.i`), the CSR reads that pop a FIFO or clear a flag (`run-csr-reads.sh`: `uart.sv`, `hspi.sv` through the fabric and the CSR, each byte read once, each loss reported once), the illegal store (`run-illegal-store.sh`: eduSOC's CPU on its fabric; a store with an illegal `funct3` makes no bus cycle, so the next store and load are right); JanusHDL, Icarus, Verilator |
| [`4.soc-vproc`](4.soc-vproc/README.md) | the eduSOC bench with VProc or the ISS as its CPU |
| [`5.wavecrux`](5.wavecrux) | the RVFI and RTC views, session generators, pictures |

## Run

```sh
cd 5.sim
make sims                   # the five core benches, JanusHDL (and Icarus)
make soc                    # the eduSOC bench
make soc-native             # the same, the firmware on VProc; soc-iss: on the rv32 ISS
make soc-video              # the HDMI screen to PNG files; soc-sound: the melody to a .wav file
make halt SEED=1234         # one bench; SEED: the registers' random start values and the stimulus
make halt SIMS=verilator    # the backup, Verilator
make sanity                 # after every change: benches (short), eduSOC (also native C, the ISS, fCAPZ), RTC, mtimer, DMEM, IMEM, the cache, CSR reads, models, lint, format; ~50 min
make regression             # before a push: everything, SEED=off and 2 random seeds, riscv-formal; a few hours
```

`SIMS` picks the simulators of a bench script, the same way everywhere: `SIMS=janushdl` (default), `SIMS=verilator`, or both, `SIMS="janushdl verilator"`. A simulator listed but not installed fails the run (Icarus is skipped).

JanusHDL runs 4-state with `--xprop merge`: an `if` or `case` on X runs every branch and merges the results; and with `--strict`: code IEEE 1800 forbids is an error ([`jhdl-flags.sh`](jhdl-flags.sh)). Verilator starts the registers at random values (`SEED`, printed; `SEED=off`: 0), so a missing reset shows there too. Logs and work folders are printed at the end of each run. `WAVES=1` writes the FST from the first simulator of `SIMS`: JanusHDL's holds only a bench's `$dumpon` windows, Verilator's the whole run ([verilator#9589](https://github.com/verilator/verilator/issues/9589), tracked in [#8](https://github.com/chili-chips/eduBOS5/issues/8)).

## The core benches

Five benches of the core ([`1.core`](1.core)), each over both cores and the core's options (`run-rvc.sh`: the 3-state only):

| Bench | What | JanusHDL (primary) | Verilator (backup) | Icarus (for learning) |
|---|---|---|---|---|
| `run-halt.sh` | random RV32IM programs, the core halted at random, against a core that never is | yes, 10 programs a configuration, without the SVA | yes, 400 programs, with SVA | no: no queue of structs (Icarus), no queues (sv2v) |
| `run-muldiv.sh` | the 8 M instructions on corner and random operands, fixed clock counts | yes, 200 random vectors | yes, 20000 | yes, after sv2v |
| `run-power-up.sh` | the core before reset acts, 2-state and 4-state | yes | yes | yes, after sv2v |
| `run-rtos.sh` | `PLUS_IRQ=1`: every Zicsr form, `ecall`, `mret`, `wfi`, and a loop under random timer and external interrupts, whose sums must match | yes | yes | yes, after sv2v |
| `run-rvc.sh` | `PLUS_RVC=1`: 32-bit instructions across words, jumps onto 2-mod-4 addresses, a trap and `mret` there, two 16-bit ones in a word, a jump to IMEM's last halfword, `c.beqz` and `c.bnez` with x0, `c.jal` and `c.jalr` linking to `pc + 2`; the results and the clocks between retirements | yes | yes | yes, after sv2v |

## The eduSOC bench

The eduSOC bench ([`2.soc-rtl`](2.soc-rtl/README.md), Verilator by default; JanusHDL runs it too, with `SIMS=janushdl`, but takes an hour or more a program): the whole SoC runs its firmware and each example program against device models (EDID monitor, SPI flash, microSD card, WS2812, I2S amplifier, DS2 pad, BL616); the bench checks what reaches each device and the console. It shows what the board would: the HDMI screen as PNG files, decoded at the TMDS pins, and the speaker as a `.wav` file ([See the screen, hear the speaker](2.soc-rtl/README.md#see-the-screen-hear-the-speaker)). The RTC has a block bench of its own ([`3.blocks`](3.blocks), all three simulators); lab 1 runs it, with its waves ([`1.labs/01.poor-student-RTC/2.sim`](../1.labs/01.poor-student-RTC/2.sim)).

Your own design can use the same models (screen, speaker, devices) and VProc: [Use the models in your own project](0.models/README.md).

The bench takes three CPUs, swapped by one file ([`soc_cpu.VPROC.sv`](4.soc-vproc/soc_cpu.VPROC.sv) for the RTL's `soc_cpu.EDUBOS5.sv`); the SoC around it stays RTL, and every check stays the same:

| `CPU=` | Runs | Tests | 13 programs, wall time |
|---|---|---|---|
| `rtl` (default) | eduBOS5's RTL | the CPU and the SoC | 1378 s |
| `iss` | the rv32 ISS, the RISC-V binary | the binary on the real SoC; a reference for eduBOS5 | 717 s |
| `native` | the C firmware, compiled for the PC | the drivers and programs on the real SoC | 700 s |

**Why native is hardly faster than the ISS:** the programs are I/O-bound. Each simulated clock, Verilator evaluates the whole SoC (SDRAM, video, UART, I2C, SD, I2S, RTC), whichever CPU runs; a virtual CPU saves only eduBOS5's share, about half. And the simulated time stays the same: the programs wait for UART bytes, I2C bits, SD commands, video frames and notes, so a faster CPU only reaches its next poll sooner. Next to a clock of the SoC, an instruction costs little in the ISS or in native code alike. Native code pulls ahead on firmware that computes without waiting.

### ISS

The [rv32 ISS](https://github.com/wyvernSemi/rv32) (wyvernSemi), inside [VProc](https://github.com/wyvernSemi/vproc), takes eduBOS5's place and runs the same RISC-V binary IMEM holds: at each release of the CPU reset it copies IMEM in, so it also runs a program loaded over the UART. Its loads and stores to DMEM, the CSR, video and SDRAM are bus cycles on the RTL, and it counts clocks with eduBOS5's timing model, so the SoC sees the same traffic, at about the same times.

- **Use it** to check a program against the ISA when the RTL and the ISS disagree, and to step through firmware with gdb: run with `-g`, then `target remote :49152`.
- `make soc-iss`, or `CPU=iss bash 2.soc-rtl/run-soc.sh`. The lab: [CPU123 lab 11](../1.labs/06.CPU123/LAB_11---ISS/README.md).

### Native C

No CPU model at all: the firmware itself ([`4.sw`](../4.sw)) is compiled for the PC, and VProc turns each register and memory access into a bus cycle on the RTL. Same headers, same `csr.h`, same driver code as on the chip: [`edusoc.h`](../4.sw/edusoc.h) maps `CSR()`, `SDRAM[]`, `VCELL[]`, `cycles()` and the rest to calls of [`cosim_hal.cpp`](4.soc-vproc/native/cosim_hal.cpp).

- **Use it** to write and debug drivers and programs with the PC's tools (gdb, `printf`) while the peripherals are real RTL.
- **Write firmware for both:** registers through `CSR()`, memories by index (`SDRAM[i]`), never through a pointer of your own; end a program with `idle_forever()`, not an empty `for (;;)`, which would stop the simulation's time. Static variables keep their values across a CPU reset.
- `make soc-native`, or `CPU=native bash 2.soc-rtl/run-soc.sh`. The lab: [CPU123 lab 12](../1.labs/06.CPU123/LAB_12---VProc/README.md). Details: [`4.soc-vproc`](4.soc-vproc/README.md).

## Waveforms

`make waves` runs the halt bench in JanusHDL with the RVFI view ([`soc_cpu_view.sv`](5.wavecrux/soc_cpu_view.sv)) and writes `5.wavecrux/tb_halt.fst` and its [WaveCrux](https://wavecrux.app) session, [`tb_halt.RISCV-ISA.wavecrux`](5.wavecrux/tb_halt.RISCV-ISA.wavecrux). Open the session (File > Open): the RISC-V decoder shows each retired instruction, the RVFI Commit Inspector replays and checks the run. Pictures: [Watching the CPU in WaveCrux](../2.rtl/2.eduBOS5/README.md#watching-the-cpu-in-wavecrux).

**Video and sound in WaveCrux Pro's Stage.** Two short dumps of the eduSOC bench, with their sessions (File > Open):

- [`tb_soc.hdmi.Stage.wavecrux`](5.wavecrux/tb_soc.hdmi.Stage.wavecrux) opens `tb_soc.hdmi.fst`: HDMI 1280x720p60, two frames, `pix_*` (RGB888, syncs active high) bound to the Framebuffer widget.
- [`tb_soc.melody.Stage.wavecrux`](5.wavecrux/tb_soc.melody.Stage.wavecrux) opens `tb_soc.melody.fst`: the I2S melody, 0.72 s, bound to the Audio Waveform widget. The widget reads parallel samples, so the file also has `left_sample[15:0]` and `sample_clk`, decoded from `i2s_*` (they equal the speaker model's WAV). Our rate, 24107 Hz, is not in the widget's list: the session uses 22.05 kHz, so pitch and the FFT axis read about 9% low.

![Audio Waveform widget](5.wavecrux/wavecrux-stage-audio.png)
