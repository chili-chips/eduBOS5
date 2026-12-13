[![Stars](https://badgen.net/github/stars/chili-chips/eduBOS5?label=Stars)](https://github.com/chili-chips/eduBOS5/stargazers)
[![GitLab:Mirror](https://badgen.net/badge/GitLab/Mirror/08C)](https://gitlab.com/chili-chips/eduBOS5)
[![License:BSD-3](https://badgen.net/badge/License/BSD-3/blue)](LICENSES)
[![REUSE:Compliant](https://badgen.net/badge/REUSE/Compliant/green)](REUSE.toml)
[![Lint](https://badgen.net/github/checks/chili-chips/eduBOS5/main/run-lint?label=Lint)](https://github.com/chili-chips/eduBOS5/actions/workflows/lint.yml)
[![Verible](https://badgen.net/github/checks/chili-chips/eduBOS5/main/verible?label=Verible)](https://github.com/chili-chips/eduBOS5/actions/workflows/verible.yml)
[![LintCrux](https://badgen.net/github/checks/chili-chips/eduBOS5/main/lintcrux?label=LintCrux)](https://github.com/chili-chips/eduBOS5/actions/workflows/lintcrux.yml)
[![Sim](https://github.com/chili-chips/eduBOS5/actions/workflows/sim.yml/badge.svg)](https://github.com/chili-chips/eduBOS5/actions/workflows/sim.yml)
[![Formal](https://badgen.net/github/checks/chili-chips/eduBOS5/main/mcp?label=Formal)](https://github.com/chili-chips/eduBOS5/actions/workflows/formal.yml)
[![riscv-formal:Pass](https://badgen.net/badge/riscv-formal/Pass/green)](2.rtl/2.eduBOS5/README.md#riscv-formal-every-instruction-against-the-isa)
[![JanusHDL:Primary](https://badgen.net/badge/JanusHDL/Primary/green)](#simulation)
[![Verilator:Backup](https://badgen.net/badge/Verilator/Backup/green)](#simulation)
[![Icarus:Learning](https://badgen.net/badge/Icarus/Learning/green)](#simulation)
[![WaveCrux:Primary](https://badgen.net/badge/WaveCrux/Primary/green)](#waveforms)
[![Verible:YES](https://badgen.net/badge/Verible/YES/green)](https://github.com/chipsalliance/verible)
[![fCAPZ:Planned](https://badgen.net/badge/fCAPZ/Planned/orange)](https://github.com/lcapossio/fpgacapZero)
[![Apicula:Planned](https://badgen.net/badge/Apicula/Planned/orange)](https://github.com/YosysHQ/apicula)

# eduBOS5

<div align="center">
  <img alt="eduBOS5 logo" width="20%" src="0.doc/artwork/eduBOS5.logo.png">
  <img alt="eduSOC logo" width="17%" src="0.doc/artwork/eduSOC.logo.png">
  <img alt="ETFPGA logo" width="22%" src="0.doc/artwork/ETFPGA.logo.png">
</div>

**eduBOS5 is a small RISC-V CPU (RV32I, optional M and Zicntr) in plain SystemVerilog, made for teaching and for FPGA SoCs.** It runs on any FPGA: no vendor primitive is needed. It is the default CPU of [openPCIE](https://github.com/chili-chips/openPCIE) and [wireguard-fpga](https://github.com/chili-chips/wireguard-fpga), and runs in [openCologne-PCIE](https://github.com/chili-chips/openCologne-PCIE).

- **Two pipelines:** 2-stage (2 clocks per instruction) or 3-stage, built for Fmax, with a multicycle constraint proven formally.
- **Options by parameter:** RV32M in a fixed clock count, Zicntr counters, register file in LUT RAM or block RAM, stores that wait for the bus, halt/halted for a debugger, x0 by RAM init (FPGA) or mux (ASIC).
- **Checked against the ISA:** riscv-formal passes every instruction and the consistency checks, on both pipelines.
- **eduSOC:** eduBOS5 with memories, CSR and peripherals, on the [Sipeed Tang Nano 20K](https://wiki.sipeed.com/hardware/en/tang/tang-nano-20k/nano-20k.html) (Gowin GW2AR-18) at 108 MHz. CPU, IMEM, DMEM, SDRAM, UART (console, program loader, bus master for a PC), LEDs and buttons, RTC, and the peripherals of the board: I2C (the monitor's EDID), SPI flash, microSD (SPI mode or the 4-bit SD bus), WS2812, I2S audio, DS2 gamepad, the BL616 link, and video on HDMI 1280x720p60 or the 5" 800x480 RGB LCD. Each has a driver and an example program; the [TetriSaraj game](1.labs/08.TetriSaraj-Bare/README.md) plays on it, bare metal. Simulated with device models, linted, built with Gowin EDA (both video outputs meet 108 MHz). Not yet tried on the board.
- **[Labs](#labs):** 23 of them, from LED blinkers and HDMI games to a CPU built step by step, its peripherals, sound synthesis, sprites and the TetriSaraj game, on the Sipeed Tang Nano 9K and 20K, with Gowin EDA, JanusHDL and Verilator.

<table align="center"><tr>
<td width="67%"><img width="100%" alt="The ray-chasing game on an HDMI monitor: rings in yellow, two cyan bars" src="0.doc/images/HDMI-teaser.jpg"><br><a href="5.sim/0.models/README.md"><img width="100%" alt="TetriSaraj in simulation, decoded at the HDMI pins: the whole 1650x750 raster, porches black, H sync blue, V sync magenta, markers X Y Z W at the measured timing" src="0.doc/images/TetriSaraj.sim-hdmi-raster.png"></a></td>
<td width="33%"><video width="100%" controls muted src="https://github.com/user-attachments/assets/c8092e20-7229-4c54-b219-0ddff0bdf0af"></video></td>
</tr></table>

<div align="center">
  <i>Top left and right: the ray-chasing game of the <a href="1.labs/02.HDMI123/README.md">HDMI labs</a>, straight from the FPGA to the monitor, without eduBOS5, just to warm up. Bottom left: <a href="1.labs/08.TetriSaraj-Bare/README.md">TetriSaraj</a> on eduSOC in simulation, the whole raster as decoded at the HDMI pins, with its timing marked (<a href="5.sim/0.models/README.md">the models</a>).</i>
</div>

### Ecosystem

eduBOS5 is the CPU of these open-source projects:

<div align="center">
  <a href="https://github.com/chili-chips/openPCIE"><img width="13%" alt="openPCIE Root Complex project logo" src="0.doc/artwork/pcie2rootc.hex.png"></a>
  <a href="https://github.com/chili-chips/wireguard-fpga"><img width="16%" alt="wireguard-fpga project logo" src="0.doc/artwork/wireguard-fpga.logo.png"></a>
  <a href="https://github.com/chili-chips/openCologne-PCIE"><img width="16%" alt="openCologne-PCIE project logo" src="0.doc/artwork/openCologne-PCIE.hex.png"></a>
</div>

| Project | FPGA | eduBOS5 there |
|---|---|---|
| [openPCIE](https://github.com/chili-chips/openPCIE) | AMD Artix-7 | default CPU of the PCIE Root Complex SoC: 2-stage, 3-stage at x4 Gen2 |
| [openCologne-PCIE](https://github.com/chili-chips/openCologne-PCIE) | Cologne Chip GateMate | SoC CPU; the 3-stage with its register file in block RAM (`RF_SYNC_READ`) |
| [wireguard-fpga](https://github.com/chili-chips/wireguard-fpga) | AMD Artix-7 | default CPU of the WireGuard control plane, RV32IM |

### How is it made?!

**The core.** eduBOS5 fetches from IMEM and loads and stores through DMEM, on two separate buses (Harvard). Decode, the register file and the ALU fill a 2- or a 3-stage pipeline; the options (RV32M, counters, the register file's RAM, halt) are parameters, so the same code serves a classroom and an SoC.

<div align="center">
  <img alt="eduBOS5 block diagram" width="100%" src="0.doc/images/eduBOS5.block-diagram.png">
</div>

The core in depth (options, cycles per instruction, halt, RV32M, multicycle paths, formal proving as a worked example): [eduBOS5 README](2.rtl/2.eduBOS5/README.md). RTL rules: [CONTRIBUTING.md](CONTRIBUTING.md#rtl-coding-rules).

### File Structure

| Path | What |
|---|---|
| [`0.doc/`](0.doc) | diagrams (`images/`, draw.io sources and PNGs) and logos (`artwork/`) |
| [`1.labs/`](1.labs) | the labs: Gowin projects, constraints, RTL, self-checking benches, lab notes (.docx) |
| [`2.rtl/`](2.rtl/README.md) | `2.eduBOS5` (the CPU), `3.eduSOC` (the SoC), `1.lib` (its peripherals and vendor wrappers) |
| [`3.formal/`](3.formal) | multicycle proof (`run-mcp-formal.sh`) and riscv-formal (`run-riscv-formal.sh`) |
| [`4.sw/`](4.sw) | the eduSOC firmware: start-up, linker script, drivers, `main.c`, examples, music (MIDI); built in `6.build` |
| [`5.sim/`](5.sim) | `1.core`: the core benches; `2.soc-rtl`: the eduSOC bench; `4.soc-vproc`: VProc and the ISS as its CPU; `0.models`: its models, the screen and speaker monitors, wyvernSemi's VProc and ISS; `5.wavecrux`: the RVFI and RTC views, session generators, pictures; `make sanity`, `make regression` |
| [`6.build/`](6.build/README.md) | eduSOC: CSR (PeakRDL), the firmware build (`sw_build`), Gowin bitstream; `hw_build.lint`: lint, format, LEQ; `lintcrux_build`: LintCrux |
| [`7.test/`](7.test/README.md) | eduSOC on the board: the console, UART scripts |
| `.github/workflows/` | CI: lint, Verible, LintCrux, sim, formal, the GitLab mirror |

### eduSOC

**The SoC.** eduSOC puts eduBOS5 on the Tang Nano 20K with its memories and the board's peripherals. The CPU's data bus reaches DMEM, the SDRAM, the video frame buffer and the CSR registers (generated from SystemRDL with PeakRDL), so a driver is a few register reads and writes. The system runs on one 108 MHz clock; the video has its own pixel clock.

<div align="center">
  <img alt="eduSOC block diagram" width="100%" src="0.doc/images/eduSOC.block-diagram.png">
</div>

The SoC in depth: [`2.rtl`](2.rtl/README.md), the firmware and its drivers: [`6.build`](6.build/README.md).

**The board.** The Sipeed Tang Nano 20K: a GW2AR-18 FPGA with 8 MB SDRAM inside, HDMI, an RGB LCD connector, microSD, a speaker amplifier, six LEDs and two buttons. A BL616 on the board loads the FPGA and gives it a UART over USB-C. First a tour, then every header pin and what eduSOC does with it (pin data: Sipeed; eduSOC's pins: [`6.build/eduSOC.cst`](6.build/eduSOC.cst)).

<div align="center">
  <img alt="The Tang Nano 20K, top and back, with numbered parts: USB-C, buttons S1 and S2, the GW2AR-18 FPGA, six LEDs, the BL616, the flash, the RGB LCD connector, HDMI, the WS2812 LED and the speaker pads; on the back the microSD slot, the 27 MHz oscillator, the MS5351 clock generator, DC-DC converters and LDOs" width="100%" src="0.doc/images/tang-nano-20k.board.png">
</div>

<div align="center">
  <img alt="The Tang Nano 20K pinout, top view, USB-C up: for each of the 40 header pins its FPGA pin number, I/O name and bank, what the board wires to it, and the eduSOC signal on it; below, the eduSOC pins that are not on the headers" width="100%" src="0.doc/images/tang-nano-20k.pinout.png">
</div>

### Labs

The labs, in order ([`1.labs`](1.labs)):

<div align="center">
<table>
<tr><th>#</th><th>Lab</th><th>Status</th><th>Topic</th></tr>
<tr><td align="right">0</td><td><a href="1.labs/00.GPIO-LED-PushButton/README.md">GPIO-LED-PushButton</a></td><td>simulated</td><td>LED patterns from shift registers and FSMs; synchronizing and debouncing buttons</td></tr>
<tr><td align="right">1</td><td><a href="1.labs/01.poor-student-RTC/README.md">poor-student-RTC</a></td><td>simulated</td><td>the real-time clock: counters, carry, registers wider than the bus</td></tr>
<tr><td align="right">2</td><td><a href="1.labs/02.HDMI123/README.md">HDMI123</a></td><td>simulated</td><td>video on HDMI: test pattern, video modes, a small game in six steps</td></tr>
<tr><td align="right">3</td><td><a href="1.labs/03.fake-frame-buffer/README.md">fake-frame-buffer</a></td><td>simulated</td><td>a light frame buffer: 40x30 tiles, 16 characters, RAM latency</td></tr>
<tr><td align="right">4</td><td><a href="1.labs/04.wall-clock/README.md">wall-clock</a></td><td>simulated</td><td>a big HH:MM:SS clock from the RTC: long division, no-tearing updates, a clock crossing</td></tr>
<tr><td align="right">5</td><td><a href="1.labs/05.debug-bringup/README.md">debug-bringup</a></td><td>simulated</td><td>inside the running chip: fCAPZ logic analyzer, virtual I/O, bring-up order</td></tr>
<tr><td align="right">6</td><td><a href="#cpu123">CPU123</a></td><td>1-10 simulated</td><td>the CPU, step by step (below)</td></tr>
<tr><td align="right">7</td><td><a href="1.labs/07.UART/README.md">UART</a></td><td>simulated</td><td>a UART of your own: baud divider, mid-bit sampling, a FIFO; an echo with no CPU</td></tr>
<tr><td align="right">8</td><td><a href="1.labs/08.TetriSaraj-Bare/README.md">TetriSaraj-Bare</a></td><td>simulated</td><td>the game on bare metal: superloop, screen cells, gamepad, I2S beeps</td></tr>
<tr><td align="right">9</td><td><a href="1.labs/09.TetriSaraj-RTOS/README.md">TetriSaraj-RTOS</a></td><td>planned</td><td>the same game on FreeRTOS</td></tr>
<tr><td align="right">10</td><td><a href="1.labs/10.SPI_master/README.md">SPI_master</a></td><td>planned</td><td>SPI, to the flash that holds the bitstream</td></tr>
<tr><td align="right">11</td><td><a href="1.labs/11.I2C_master/README.md">I2C_master</a></td><td>planned</td><td>I2C: the monitor's EDID over the HDMI DDC lines</td></tr>
<tr><td align="right">12</td><td><a href="1.labs/12.SDRAM/README.md">SDRAM</a></td><td>planned</td><td>64 Mbit SDRAM: rows, banks, latency, refresh; the memory hierarchy</td></tr>
<tr><td align="right">13</td><td><a href="1.labs/13.solid-storage/README.md">solid-storage</a></td><td>planned</td><td>the on-board SPI flash, then files from a microSD card</td></tr>
<tr><td align="right">14</td><td><a href="1.labs/14.I2S_master/README.md">I2S_master</a></td><td>planned</td><td>I2S audio to the on-board amplifier</td></tr>
<tr><td align="right">15</td><td><a href="1.labs/15.soundbeeps/README.md">soundbeeps</a></td><td>planned</td><td>oscillator, waveforms, envelope, mixer: a first DSP synth</td></tr>
<tr><td align="right">16</td><td><a href="1.labs/16.soundmath-minus/README.md">soundmath-minus</a></td><td>planned</td><td>filters, noise, ring modulation: subtractive synthesis, SID style</td></tr>
<tr><td align="right">17</td><td><a href="1.labs/17.soundmath-plus/README.md">soundmath-plus</a></td><td>planned</td><td>additive synthesis: sounds built from sines, drawbars</td></tr>
<tr><td align="right">18</td><td><a href="1.labs/18.soundsprites/README.md">soundsprites</a></td><td>planned</td><td>wave tables in SDRAM: recordings at any pitch, a MOD player</td></tr>
<tr><td align="right">19</td><td><a href="1.labs/19.soundblaster/README.md">soundblaster</a></td><td>planned</td><td>OPL3 FM music plus sampled sound, checked against Nuked-OPL3</td></tr>
<tr><td align="right">20</td><td><a href="1.labs/20.videosprites/README.md">videosprites</a></td><td>planned</td><td>sprites like the C64's VIC-II, only more and bigger</td></tr>
<tr><td align="right">21</td><td><a href="1.labs/21.TetriSaraj-Full/README.md">TetriSaraj-Full</a></td><td>planned</td><td>all of it together: tiles, sprites, FM music and effects</td></tr>
<tr><td align="right">22</td><td><a href="1.labs/22.soundmind/README.md">soundmind</a></td><td>planned</td><td>machine learning: new tunes in the songs' style, real-instrument timbres; then a MAC array in RTL</td></tr>
</table>
</div>

**One soundtrack, richer lab by lab.** TetriSaraj plays three sevdalinkas, traditional love songs of Bosnia and Herzegovina, from Franjo Kuhač's 1878 collection. In [lab 8](1.labs/08.TetriSaraj-Bare/README.md#the-sound) they are as simple as sound gets: the CPU computes every sample, one square wave with a decaying pluck ([listen](1.labs/08.TetriSaraj-Bare/TetriSaraj-song-3-ja-posetah-sefteli-sokakom.wav)). Each sound lab after it plays the same three songs, with its new technique in hardware: oscillators and envelopes (15), filters (16), sums of sines (17), wave tables (18), FM (19), all together in the full game (21), and at last tunes and timbres learned by a small neural network (22). Play one song lab after lab and hear the sound grow.

**How retro games stored their music.**

| Format | Stores | Pros | Cons |
|---|---|---|---|
| Chip music (SID, NSF, SPC) | the game's own player code and note data | the smallest: 1 to 10 KB a song | tied to one chip; plays only on that chip or its emulator |
| Register logs (VGM, IMF) | every write to the sound chip, timed | exact: the chip plays what the game played | tied to one chip (OPL, YM2612, ...); 10 to 100 KB |
| Tracker modules (MOD, XM, IT) | note patterns and the instruments' recordings | rich: real instruments, effects; the same sound everywhere | 20 to 500 KB, mostly the recordings; needs a sample player |
| MIDI (`.mid`) | notes: which, when, how loud, on which instrument | small (2 to 30 KB); any synth plays it, from a square wave to FM to recordings | sounds only as good as the synth that plays it |

**Ours: MIDI, in every lab.** MIDI is the score, not the sound, so the same `.mid` file plays on each lab's synth: the CPU's square wave (8), the hardware oscillators and envelopes (15), filters (16), sines (17), recordings (18) and FM (19). One format, learned once, and the change you hear is the synth's alone. It also has the largest library: tens of thousands of game themes ([VGMusic](https://www.vgmusic.com)) and much of the classical repertoire ([Mutopia](https://www.mutopiaproject.org)) are free to download and play on your own eduSOC.

<div align="center">
  <img alt="One score, every synth: song.mid, a score of notes, feeds six sound labs, each drawn with its own waveform: lab 8 the CPU's decaying square wave, 15 oscillators and envelopes, 16 filters, 17 sums of sines, 18 wave tables of recordings, 19 FM; the score stays, the sound grows" width="100%" src="0.doc/images/MIDI.one-score.png">
</div>

> [!TIP]
> **Sample rates.** The chips of the '80s made sound at their own clock, not at a sample rate: the SID (C64) and the NES at about 1 MHz. Sampled sound came later and lower: MOD files at 8 to 29 kHz (the Amiga), Sound Blaster games at 11 or 22 kHz, the SNES at 32 kHz. The OPL FM chips of the AdLib and the Sound Blaster ran at 49,716 Hz. eduSOC plays 24,107 Hz (108 MHz / (2 x 70 x 32)), half the 48 kHz standard, near the Sound Blaster's 22 kHz. Why: the sound labs start with the CPU computing every sample, and half the rate is twice the CPU's time for each: about 4,480 clocks. The highest tone it can play is 12 kHz, plenty for the board's small speaker. The MAX98357A takes 8 to 96 kHz; 24 kHz is still to be tried on the board. (`BCLK_HALF = 35` in [`i2s_audio.sv`](2.rtl/1.lib/i2s_audio.sv) gives 48,214 Hz.)

#### CPU123

The tools setup and the first blinkers (labs 0 to 2) are now part of [0. GPIO-LED-PushButton](1.labs/00.GPIO-LED-PushButton/README.md).

| Lab | Topic |
|---|---|
| [1](1.labs/06.CPU123/LAB_01---MemoryPreloadedPatterns/README.md) | memory with preloaded patterns; a PLL and a clock divider from the IP Core Generator. Simulated |
| [2](1.labs/06.CPU123/LAB_02---InstructionDecoder/README.md) | the instruction decoder: RV32I formats, opcodes, immediates. Simulated |
| [3](1.labs/06.CPU123/LAB_03---RegBank&Pipeline/README.md) | the register file, and a 3-state machine: fetch, read registers, execute. Simulated |
| [4](1.labs/06.CPU123/LAB_04---ALU/README.md) | the ALU: the RV32I arithmetic, logic and shifts. Simulated |
| [5](1.labs/06.CPU123/LAB_05---JUMP&BRANCH/README.md) | jumps and branches: JAL, JALR, the six branches. Simulated |
| [6](1.labs/06.CPU123/LAB_06---LUI&AUIPC&TimingAnalysis/README.md) | LUI, AUIPC, and Gowin's timing report: the path that sets Fmax. Simulated |
| [7](1.labs/06.CPU123/LAB_07---SOC&Memory/README.md) | a system on chip: the core, and the program in an 8 KB block RAM. Simulated |
| [8](1.labs/06.CPU123/LAB_08---LOAD&STOREunaligned/README.md) | loads and stores: byte lanes, misaligned accesses in hardware. Simulated |
| [9](1.labs/06.CPU123/LAB_09---SizeOptimization&Compiling/README.md) | a smaller core (shared adder and shifter), memory-mapped I/O, and C built with GCC. Simulated |
| [10](1.labs/06.CPU123/LAB_10---Verification/README.md) | verification: the 39 riscv-tests (rv32ui) on lab 9's CPU, in step with a reference model: 39 pass. Simulated |
| [11](1.labs/06.CPU123/LAB_11---ISS/README.md) | the ISS: lab 10's programs on wyvernSemi's rv32 ISS and on lab 9's RTL, the traces compared; a planted ALU bug found. Simulated |
| [12](1.labs/06.CPU123/LAB_12---VProc/README.md) | VProc: a C driver writes to the fake frame buffer through VProc, no CPU; every pixel checked. Simulated |
| [13](1.labs/06.CPU123/LAB_13---CSRs&Traps/README.md) | CSRs and traps: Zicsr, `mtvec`, `mepc`, `mcause`, `mret`; `ecall` as a system call; a UART console; 51 riscv-tests pass. Simulated |
| [14](1.labs/06.CPU123/LAB_14---Interrupts/README.md) | interrupts: `mstatus`, `mie`, `mip`, WFI; button S2, debounced; the latency measured. Simulated |
| [15](1.labs/06.CPU123/LAB_15---Timer/README.md) | the timer: `mtime`, `mtimecmp`, a 1 ms tick without drift, the safe 64-bit write. Simulated |
| [16](1.labs/06.CPU123/LAB_16---ContextSwitch/README.md) | a context switch: three tasks on lab 15's chip, round robin by the tick, yield by `ecall`. Simulated |

Each lab: `README.md`, `0.doc` (the drawings and pictures; the old `.docx` notes, not kept up to date), `1.gowin` (Gowin EDA project, constraints, RTL, `run-gowin.tcl` for a batch build), `2.sim` (a self-checking bench: `run-sim.sh` prints PASS or FAIL; `WAVES=1` writes an FST and a WaveCrux session). Labs 1 to 9 and 13 to 16 build for the Tang Nano 20K, and the benches of labs 1 to 16 pass in CI; the board test is still to come. Labs 10 to 12 have no board build: lab 10's `2.sw` holds the riscv-tests, and `3.sim/run-sim.sh` builds and runs them on lab 9's CPU; lab 11 runs them on the ISS too (`2.iss`, `3.sim`); lab 12 has only C (`2.sw`) and a bench. Lab 16 is a program for lab 15's chip.

## Simulation

JanusHDL is the primary simulator: 4-state, X propagation, the default of every bench but one, and the gating CI job. Verilator is the backup: the same benches by a switch (`SIMS=verilator`), also in CI, and the default of the eduSOC bench, where JanusHDL takes about 100 times as long. Icarus Verilog is in the stack for learning and completeness.

<div align="center">
  <img alt="One bench: swap the CPU, keep the SoC. The CPU socket of the eduSOC bench takes eduBOS5's RTL, the rv32 ISS or native C through VProc (wyvernSemi); the SoC runs on JanusHDL (primary) or Verilator (backup); out come waves in WaveCrux with its RISC-V decoder, the HDMI screen as PNG and the speaker as .wav" width="100%" src="0.doc/images/simulation.one-bench.png">
</div>

`SIMS` picks the simulators of a bench script, the same way everywhere: `SIMS=janushdl` (default), `SIMS=verilator`, or both, `SIMS="janushdl verilator"`. A simulator listed but not installed fails the run (Icarus is skipped).

Three benches of the core ([`5.sim/1.core`](5.sim/1.core)), each over both pipelines and the core's options:

| Bench | What | JanusHDL (primary) | Verilator (backup) | Icarus (for learning) |
|---|---|---|---|---|
| `run-halt.sh` | random RV32IM programs, the core halted at random, against a core that never is | yes, 10 programs a configuration; no SVA: no `$past` at run time (0.36) | yes, 400 programs, with SVA | no: no queue of structs (Icarus), no queues (sv2v) |
| `run-muldiv.sh` | the 8 M instructions on corner and random operands, fixed clock counts | yes, 200 random vectors | yes, 20000 | yes, after sv2v; also the DSP48E1 model, given Vivado |
| `run-power-up.sh` | the core before reset acts, 2-state and 4-state | yes | yes | yes, after sv2v |

The eduSOC bench ([`5.sim/2.soc-rtl`](5.sim/2.soc-rtl/README.md), Verilator by default; JanusHDL runs it too, with `SIMS=janushdl`, but takes an hour or more a program): the whole SoC runs its firmware and each example program against device models (EDID monitor, SPI flash, microSD card, WS2812, I2S amplifier, DS2 pad, BL616); the bench checks what reaches each device and the console. The RTC has a block bench of its own ([`5.sim/3.blocks`](5.sim/3.blocks), all three simulators); lab 1 runs it, with its waves ([`1.labs/01.poor-student-RTC/2.sim`](1.labs/01.poor-student-RTC/2.sim)).

The same bench runs with a virtual CPU in eduBOS5's place ([`5.sim/4.soc-vproc`](5.sim/4.soc-vproc/README.md)): VProc running the firmware compiled for the PC, or the rv32 ISS running its RISC-V binary. And it shows what the board would: the HDMI screen as PNG files, decoded at the TMDS pins, and the speaker as a `.wav` file ([See the screen, hear the speaker](5.sim/2.soc-rtl/README.md#see-the-screen-hear-the-speaker)).

```sh
cd 5.sim
make sims                   # the three benches, JanusHDL (and Icarus)
make soc                    # the eduSOC bench
make soc-native             # the same, the firmware on VProc; soc-iss: on the rv32 ISS
make soc-video              # the HDMI screen to PNG files; soc-sound: the melody to a .wav file
make halt SEED=1234         # one bench; SEED: the registers' random start values and the stimulus
make halt SIMS=verilator    # the backup, Verilator
make sanity                 # after every change: benches (short), eduSOC, RTC, multicycle proof, lint, format; ~50 min
make regression             # before a push: everything, SEED=off and 2 random seeds, riscv-formal; a few hours
```

Your own design can use the same models (screen, speaker, devices) and VProc: [Use the models in your own project](5.sim/0.models/README.md).

JanusHDL runs 4-state with `--xprop merge`: an `if` or `case` on X runs every branch and merges the results; and with `--strict`: code IEEE 1800 forbids is an error (`5.sim/jhdl-flags.sh`). Verilator starts the registers at random values (`SEED`, printed; `SEED=off`: 0), so a missing reset shows there too. Logs and work folders are printed at the end of each run. `WAVES=1` writes the FST from the first simulator of `SIMS`: JanusHDL's holds only a bench's `$dumpon` windows, Verilator's the whole run ([verilator#9589](https://github.com/verilator/verilator/issues/9589), tracked in [#8](https://github.com/chili-chips/eduBOS5/issues/8)).

The eduSOC bench takes three CPUs, swapped by one file ([`soc_cpu.VPROC.sv`](5.sim/4.soc-vproc/soc_cpu.VPROC.sv) for the RTL's `soc_cpu.sv`); the SoC around it stays RTL, and every check stays the same:

| `CPU=` | Runs | Tests | All 13 runs, wall time |
|---|---|---|---|
| `rtl` (default) | eduBOS5's RTL | the CPU and the SoC | 1378 s |
| `iss` | the rv32 ISS, the RISC-V binary | the binary on the real SoC; a reference for eduBOS5 | 717 s |
| `native` | the C firmware, compiled for the PC | the drivers and programs on the real SoC | 700 s |

**Why native is hardly faster than the ISS:** the programs are I/O-bound. Each simulated clock, Verilator evaluates the whole SoC (SDRAM, video, UART, I2C, SD, I2S, RTC), whichever CPU runs; a virtual CPU saves only eduBOS5's share, about half. And the simulated time stays the same: the programs wait for UART bytes, I2C bits, SD commands, video frames and notes, so a faster CPU only reaches its next poll sooner. Next to a clock of the SoC, an instruction costs little in the ISS or in native code alike. Native code pulls ahead on firmware that computes without waiting.

### ISS

The [rv32 ISS](https://github.com/wyvernSemi/rv32) (wyvernSemi), inside [VProc](https://github.com/wyvernSemi/vproc), takes eduBOS5's place and runs the same RISC-V binary IMEM holds: at each release of the CPU reset it copies IMEM in, so it also runs a program loaded over the UART. Its loads and stores to DMEM, the CSR, video and SDRAM are bus cycles on the RTL, and it counts clocks with eduBOS5's timing model, so the SoC sees the same traffic, at about the same times.

- **Use it** to check a program against the ISA when the RTL and the ISS disagree, and to step through firmware with gdb: run with `-g`, then `target remote :49152`.
- `make soc-iss` (in `5.sim`), or `CPU=iss bash 2.soc-rtl/run-soc.sh`. The lab: [CPU123 lab 11](1.labs/06.CPU123/LAB_11---ISS/README.md).

### Native C

No CPU model at all: the firmware itself ([`4.sw`](4.sw)) is compiled for the PC, and VProc turns each register and memory access into a bus cycle on the RTL. Same headers, same `csr.h`, same driver code as on the chip: [`edusoc.h`](4.sw/edusoc.h) maps `CSR()`, `SDRAM[]`, `VCELL[]`, `cycles()` and the rest to calls of [`cosim_hal.cpp`](5.sim/4.soc-vproc/native/cosim_hal.cpp).

- **Use it** to write and debug drivers and programs with the PC's tools (gdb, `printf`) while the peripherals are real RTL.
- **Write firmware for both:** registers through `CSR()`, memories by index (`SDRAM[i]`), never through a pointer of your own; end a program with `idle_forever()`, not an empty `for (;;)`, which would stop the simulation's time. Static variables keep their values across a CPU reset.
- `make soc-native` (in `5.sim`), or `CPU=native bash 2.soc-rtl/run-soc.sh`. The lab: [CPU123 lab 12](1.labs/06.CPU123/LAB_12---VProc/README.md). Details: [`5.sim/4.soc-vproc`](5.sim/4.soc-vproc/README.md).

### Waveforms

`make waves` (in `5.sim`) runs the halt bench in JanusHDL with the RVFI view ([`soc_cpu_view.sv`](5.sim/5.wavecrux/soc_cpu_view.sv)) and writes `5.sim/5.wavecrux/tb_halt.fst` and its [WaveCrux](https://wavecrux.app) session, [`tb_halt.RISCV-ISA.wavecrux`](5.sim/5.wavecrux/tb_halt.RISCV-ISA.wavecrux). Open the session (File > Open): the RISC-V decoder shows each retired instruction, the RVFI Commit Inspector replays and checks the run. Pictures: [Watching the CPU in WaveCrux](2.rtl/2.eduBOS5/README.md#watching-the-cpu-in-wavecrux).

**Video and sound in WaveCrux Pro's Stage.** Two short dumps of the eduSOC bench, with their sessions (File > Open):

- [`tb_soc.hdmi.Stage.wavecrux`](5.sim/5.wavecrux/tb_soc.hdmi.Stage.wavecrux) opens `tb_soc.hdmi.fst`: HDMI 1280x720p60, two frames, `pix_*` (RGB888, syncs active high) bound to the Framebuffer widget.
- [`tb_soc.melody.Stage.wavecrux`](5.sim/5.wavecrux/tb_soc.melody.Stage.wavecrux) opens `tb_soc.melody.fst`: the I2S melody, 0.72 s, bound to the Audio Waveform widget. The widget reads parallel samples, so the file also has `left_sample[15:0]` and `sample_clk`, decoded from `i2s_*` (they equal the speaker model's WAV). Our rate, 24107 Hz, is not in the widget's list: the session uses 22.05 kHz, so pitch and the FFT axis read about 9% low.

![Audio Waveform widget](5.sim/5.wavecrux/wavecrux-stage-audio.png)

## Formal

```sh
bash 3.formal/run-mcp-formal.sh source 1                 # 3-stage multicycle proof, seconds
RISCV_FORMAL=<riscv-formal clone> LEGAL=1 bash 3.formal/run-riscv-formal.sh 0   # 44 checks, 2-stage
RISCV_FORMAL=<riscv-formal clone> MUL=1 LEGAL=1 bash 3.formal/run-riscv-formal.sh 1   # RV32IM, 3-stage
```

All options and results: [riscv-formal](2.rtl/2.eduBOS5/README.md#riscv-formal-every-instruction-against-the-isa), [formal proving, a worked example](2.rtl/2.eduBOS5/README.md#getting-started-with-formal-proving-a-worked-example).

## Lint, format, LEQ

```sh
S=6.build/hw_build.lint
bash $S/run-lint.sh                  # tags, verilator, yosys, reset, ram, iob, checkrtl, slang, verible
VIEW=sim bash $S/run-lint.sh         # the simulation view: RVFI and SVA compiled in
bash $S/run-format.sh --check        # Verible format; without --check it formats
bash $S/run-leq.sh <gold 2.rtl> 2.rtl    # prove a cleanup keeps the logic
bash 6.build/lintcrux_build/run-lintcrux.sh --fail-on-new-violations   # LintCrux
```

Lint runs every top in `LINT_TOPS` ([`sources.sh`](6.build/hw_build.lint/sources.sh)): eduBOS5 in each configuration (2-stage, 3-stage, block-RAM register file, RV32M with each multiplier, counters, waiting stores, ASIC x0) and `eduSOC_top` (as built; with the RGB LCD, the SD bus and I2C at 400 kHz; with on-chip debug, `FCAPZ=1`), whose pins the `iob` phase checks, as for every lab top (`1.labs`). The `ram` phase checks the memory mapping of AMD 7-series, Gowin GW2A and GateMate (eduSOC: Gowin). The `checkrtl` phase checks clock and reset domain crossings, reset synchronizers and registers that can stay X, and each top against its Gowin timing constraints, with plain-RTL [models](6.build/hw_build.lint/checkrtl_models/README.md) of the Gowin primitives that pass a clock on. LEQ runs the eduBOS5 configurations. LintCrux lints eduBOS5 and each lab top, a project each, the labs also against their pin constraints (`.cst`). Waivers, each with its reason: [`run-lint-waivers.txt`](6.build/hw_build.lint/run-lint-waivers.txt). Format only through `run-format.sh`.

## Results

WSL2 Ubuntu 26.04, 2026-12-05 (the eduSOC peripherals: 2026-12-06):

| Check | Result |
|---|---|
| `run-halt.sh`, 12 configurations x 400 programs (Verilator), 12 x 10 (JanusHDL) | PASS, `SEED=off` and random seeds |
| `run-muldiv.sh`, 12 configurations (Verilator), 6 (JanusHDL), 6 (Icarus) | PASS, 0 errors |
| `run-power-up.sh`, 3 configurations x 3 simulators | PASS |
| `run-mcp-formal.sh`: 3-stage, 3-stage with `RF_SYNC_READ`, with RV32M (`MUL=1 MUL33=1`) | proven (k-induction, about 30 s each); the 2-stage fails, as it must |
| riscv-formal, `LEGAL=1`, bound 16 | 44 checks pass, both pipelines, also with `RF_SYNC_READ`; RV32IM (`MUL=1`): 52 |
| riscv-formal, the 8 M `insn` checks, `MUL=1 LEGAL=1 DEPTH=44` (a divide retires within it) | 8 pass, both pipelines |
| `run-lint.sh`, chip and simulation views, 7 configurations, `eduSOC_top` (3 configurations), every lab top | 0 findings |
| eduSOC bench (`run-soc.sh`), Verilator: `main` and 9 examples, 4 builds | PASS, `SEED=off` and random seeds |
| RTC block bench (`run-rtc.sh`), 3 simulators | PASS, about 300k checks |
| eduSOC, Gowin EDA 1.9.12.04, GW2AR-LV18QN88C8/I7 | timing met at 108 MHz, with the 3-stage multicycle paths: [`6.build`](6.build/README.md#bitstream) |
| `run-format.sh --check`, LintCrux | clean |
| `run-leq.sh`, the RTL against itself, 7 configurations | PASS |

---
---
# Free and Opensource Tooling

eduBOS5 is made with, and checked by, free and open-source tools. Thanks to their developers and communities. CI pins the same versions (`.github/workflows`).

<div align="center">
  <a href="https://que.no/janushdl/"><img width="25%" alt="JanusHDL logo" src="0.doc/artwork/JanusHDL.logo.png"></a>
  <a href="https://verilator.org"><img width="25%" alt="Verilator logo" src="0.doc/artwork/Verilator.logo.png"></a>
  <a href="https://github.com/steveicarus/iverilog"><img width="10%" alt="Icarus Verilog logo" src="0.doc/artwork/Icarus-Verilog.logo.png"></a>
</div>

<div align="center">
  <a href="https://github.com/wyvernSemi"><img width="14%" alt="wyvernSemi logo: VProc and the rv32 ISS" src="0.doc/artwork/wyvernSemi-logo-rounded.png"></a>
</div>

<div align="center">
  <a href="https://wavecrux.app"><img width="30%" alt="WaveCrux logo" src="0.doc/artwork/WaveCrux.logo.png"></a>
  <a href="https://lintcrux.app"><img width="10%" alt="LintCrux logo" src="0.doc/artwork/lintcrux.logo.png"></a>
  <a href="https://github.com/lcapossio/fpgacapZero"><img width="12%" alt="fpgacapZero logo" src="0.doc/artwork/fcapz.logo.png"></a>
</div>

<div align="center">
  <a href="https://www.yosyshq.com"><img width="22%" alt="YosysHQ logo" src="0.doc/artwork/YosysHQ.logo.png"></a>
  <a href="https://github.com/MikePopoloski/slang"><img width="20%" alt="slang logo" src="0.doc/artwork/slang.logo.png"></a>
  <a href="https://github.com/openXC7"><img width="25%" alt="openXC7 logo" src="0.doc/artwork/openXC7.logo.png"></a>
  <a href="https://github.com/YosysHQ/apicula"><img width="10%" alt="Apicula logo" src="0.doc/artwork/Apicula.logo.png"></a>
</div>

<div align="center">
  <a href="https://github.com/chipsalliance/verible"><img width="18%" alt="Verible logo" src="0.doc/artwork/Verible.logo.png"></a>
  <a href="https://www.chipsalliance.org/projects"><img width="12%" alt="Chips Alliance SV Tools logo" src="0.doc/artwork/ChipsAlliance-SV-Tools.logo.png"></a>
  <a href="https://peakrdl.readthedocs.io"><img width="12%" alt="PeakRDL logo" src="0.doc/artwork/PeakRDL.logo.png"></a>
  <a href="https://www.drawio.com"><img width="18%" alt="draw.io logo" src="0.doc/artwork/drawio.logo.png"></a>
  <a href="https://riscv.org"><img width="10%" alt="RISC-V logo" src="0.doc/artwork/RISC-V-logo.svg"></a>
</div>

| Tool | Version | For |
|---|---|---|
| [JanusHDL](https://que.no/janushdl/) | 0.36.0 | the primary simulator: every bench but the eduSOC one, 4-state, `--xprop merge`, `--strict`; the C/C++ models and VProc through DPI-C (`--sv-lib`) |
| [Verilator](https://verilator.org) | 5.055 (master `7d00ea0d`) | the backup simulator: every bench (`SIMS=verilator`), the eduSOC bench's default; lint |
| [Icarus Verilog](https://github.com/steveicarus/iverilog) + [sv2v](https://github.com/zachjs/sv2v) | 14.0 devel, v0.0.13 | for learning and completeness: the core benches, 4-state |
| [Yosys](https://github.com/YosysHQ/yosys) + [slang](https://github.com/MikePopoloski/slang) | OSS CAD Suite 2026-12-09 (Yosys 0.71+220) | lint, LEQ, formal |
| [checkrtl](https://github.com/chipsalliance/uhdm2rtlil/tree/main/src/plugins/checkrtl) (Yosys plugin) | `0baf0e2e`, built for the Yosys in use | lint: clock and reset domain crossings, X-prone registers, timing constraints |
| [SymbiYosys](https://github.com/YosysHQ/sby), ABC, Z3, [riscv-formal](https://github.com/YosysHQ/riscv-formal) | OSS CAD Suite 2026-12-09, riscv-formal `c992aa6` | formal |
| [Verible](https://github.com/chipsalliance/verible) | v0.0-4302-gc6b29d62 | style lint, format |
| [LintCrux](https://lintcrux.app) (Ferrite Engineering) + svlint | 1.2.0, v0.9.5 | four linters, one baseline; its Verilator: the OSS CAD Suite's, in CI too |
| [WaveCrux](https://wavecrux.app) (Ferrite Engineering) | Pro 1.2.0 | the primary waveform viewer: RISC-V decoder, RVFI inspector |
| [PeakRDL](https://peakrdl.readthedocs.io) | 1.5.0 | eduSOC's CSR from SystemRDL |
| [xPack RISC-V GCC](https://xpack-dev-tools.github.io/riscv-none-elf-gcc-xpack/) | 15.2.0-1 | eduSOC firmware |
| Gowin EDA | 1.9.12.04 | labs and eduSOC bitstreams |
| [Yosys](https://github.com/YosysHQ/yosys) + [nextpnr](https://github.com/YosysHQ/nextpnr) + [Apicula](https://github.com/YosysHQ/apicula), [openFPGALoader](https://github.com/trabucayre/openFPGALoader) | | open-source Gowin flow and programming: planned for the labs and eduSOC |
| [fpgacapZero](https://github.com/lcapossio/fpgacapZero) (fCAPZ) | | on-chip debug in eduSOC (`FCAPZ=1`): built and simulated; on the board: planned |

# Community Outreach

### IEEE paper

**Spotlight:** [IEEE Xplore paper](https://ieeexplore.ieee.org/document/11183711), "eduBOS5: A Case Study in Structured SystemVerilog and PPA Optimization for Resource-Constrained RISC-V FPGA Cores", T. Ibrahimović, N. Osmić, at [Austrochip 2025, the 33rd Austrian Workshop on Microelectronics](https://iic.jku.at/austrochip/), Linz, September 24-25, 2025, pp. 57-60

<p align="center">
  <a href="https://ieeexplore.ieee.org/document/11183711"><img alt="IEEE Xplore: eduBOS5: A Case Study in Structured SystemVerilog and PPA Optimization for Resource-Constrained RISC-V FPGA Cores; Austrochip 2025, 33rd Austrian Workshop on Microelectronics, September 24-25, 2025, Linz, Austria" width="60%" src="0.doc/images/austrochip-2025.ieee-xplore.png"></a>
</p>

The paper is on the eduBOS5 core: how its SystemVerilog is structured, and how it was tuned for PPA (power, performance, area) on small FPGAs. The core in depth: [eduBOS5 README](2.rtl/2.eduBOS5/README.md).

### Maker Faire Sarajevo

We bring FPGAs, RISC-V and these labs to [Maker Faire Sarajevo](https://sarajevo.makerfaire.com): a stand where visitors try the boards, and a talk, *Računar baš po mojoj mjeri* (a computer made just to my measure): RISC-V, FPGA, Verilog, C. Our maker entries: [68](https://sarajevo.makerfaire.com/maker/entry/68/), [143](https://sarajevo.makerfaire.com/maker/entry/143/), [230](https://sarajevo.makerfaire.com/maker/entry/230/).

<div align="center">
  <img width="38%" alt="The Chili.CHIPS stand at Maker Faire Sarajevo" src="0.doc/images/MakerFaire-Sarajevo.2.web.jpg">
  <img width="34%" alt="Tang Nano boards, speakers and flyers on the stand" src="0.doc/images/MakerFaire-Sarajevo.1.png">
</div>

<div align="center">
  <img width="56%" alt="The talk on the main stage of Maker Faire Sarajevo" src="0.doc/images/MakerFaire-Sarajevo.3.png">
  <img width="33%" alt="The eduSOC block diagram on the main stage of Maker Faire Sarajevo" src="0.doc/images/MakerFaire-Sarajevo.4.jpg">
</div>

### On LinkedIn

- [fCAPZ on Gowin, open tools only](https://lnkd.in/p/gZCkcmWd): a Gowin FPGA from RTL to waveform without a single proprietary tool (Yosys, nextpnr, Apicula, fpgacapZero). fCAPZ is the on-chip debugger of [lab 5](1.labs/05.debug-bringup/README.md).
- [A RISC-V CPU from scratch, debugged from a web browser](https://lnkd.in/p/guAPAAXT): a 32-bit RISC-V processor built from scratch, the path the [CPU123 labs](#cpu123) walk.

### ETFPGA Student Club

ETFPGA is the FPGA student club at the [Faculty of Electrical Engineering, University of Sarajevo](https://www.etf.unsa.ba). Its motto: *Sklopi svoj hardver* (put your own hardware together); its banner: open-source, open-hardware, open mind. The members meet in the faculty's lab and build with FPGAs, RISC-V and the eduBOS5 labs.

<div align="center">
  <img width="60%" alt="The ETFPGA student club at UNSA-ETF: the members with the club's banner, and two lab sessions" src="0.doc/images/ETFPGA.jpg">
</div>

### FPGA Ignite Summer School 2024

eduBOS5 as a poster and a talk: *eduBOS5: RISC-V uController Dev Experience. From Combo to Pipelined, optimising PPA metrics for FPGA*: the 2- and 3-stage pipelines, the options, the simulation flows, and the performance and area against PicoRV32 and others.

<div align="center">
  <img width="73%" alt="The eduBOS5 poster presented at the FPGA Ignite Summer School 2024" src="0.doc/images/FPGA-Ignite-Summer-School-2024.jpg">
</div>

### Tool issues we filed

What eduBOS5 and its labs found in the tools, and asked for. Thanks to the maintainers who fixed so many so fast.

| Tool | Issue | What | State |
|---|---|---|---|
| Verilator | [verilator#9589](https://github.com/verilator/verilator/issues/9589) | `$dumpoff`/`$dumpon` ignored: lab wave files hold the whole run ([#8](https://github.com/chili-chips/eduBOS5/issues/8)) | open |
| JanusHDL | [#9](https://github.com/chili-chips/eduBOS5/issues/9) | `%02d` pads with blanks, not zeros (the wall clock printed ` 0: 0: 0`) | closed: JanusHDL follows IEEE 1800 21.2.1.2 (Questa pads with blanks too); the bench prints each digit with `%0d` (cd94aaf); JanusHDL will flag `%0Nd` under `--portability` |
| JanusHDL | [#10](https://github.com/chili-chips/eduBOS5/issues/10) | the long lab benches (HDMI, fake frame buffer, wall clock) run 15 to 30 times slower than on Verilator: 23-26 min against 0.75-1.7 min | open |
| Icarus Verilog | [iverilog#1820](https://github.com/steveicarus/iverilog/issues/1820) | `unique if`, `unique0 if`, `priority if`: syntax error | open |
| EBMC | [hw-cbmc#2341](https://github.com/diffblue/hw-cbmc/issues/2341) | 6.2 rejects a 1-bit enum | fixed |
| EBMC | [hw-cbmc#2662](https://github.com/diffblue/hw-cbmc/issues/2662) | 6.3: a function imported with `import p::*;` is unknown | open |
| Yosys | [yosys#6630](https://github.com/YosysHQ/yosys/issues/6630) | Gowin: `GW_JTAG` has no declaration | open |
| Yosys | [yosys#6565](https://github.com/YosysHQ/yosys/issues/6565) | proposal: a native CDC check pass | closed |
| OSS CAD Suite | [oss-cad-suite-build#228](https://github.com/YosysHQ/oss-cad-suite-build/issues/228) | ship the checkrtl plugin (CDC/RDC checks) | open; PR [#229](https://github.com/YosysHQ/oss-cad-suite-build/pull/229) |
| checkrtl | [uhdm2rtlil#1916](https://github.com/chipsalliance/uhdm2rtlil/issues/1916), [#1923](https://github.com/chipsalliance/uhdm2rtlil/issues/1923) | data flops counted as unreset control | fixed |
| checkrtl | [uhdm2rtlil#1952](https://github.com/chipsalliance/uhdm2rtlil/issues/1952) | check that timing exceptions are valid | done |
| LintCrux | [lintcrux#22](https://github.com/Ferrite-Engineering/lintcrux/issues/22), [#23](https://github.com/Ferrite-Engineering/lintcrux/issues/23) | a parse failure ended "clean"; top-level parameters for every engine | fixed |
| LintCrux | [lintcrux#58](https://github.com/Ferrite-Engineering/lintcrux/issues/58) | a rule for flops with no reset that lock at X | open |
| WaveCrux | [wavecrux#117](https://github.com/Ferrite-Engineering/wavecrux/issues/117) | list the signals still X after reset | done |
| WaveCrux | [wavecrux#124](https://github.com/Ferrite-Engineering/wavecrux/issues/124) | offer: HDMI frames and I2S sound from a simulation | open |
| NetCrux | [netcrux#24](https://github.com/Ferrite-Engineering/netcrux/issues/24), [#25](https://github.com/Ferrite-Engineering/netcrux/issues/25), [#26](https://github.com/Ferrite-Engineering/netcrux/issues/26) | package imports, layout of the core, headless PNG/SVG | fixed |
| SimCrux | [simcrux#17](https://github.com/Ferrite-Engineering/simcrux/issues/17), [#19](https://github.com/Ferrite-Engineering/simcrux/issues/19) | lost counterexamples; riscv-formal results | fixed |

### In the news and on LinkedIn

- [Prvi bosanski RISC-V procesor](https://www.chili-chips.xyz/news/prvi-bosanski-risc-v-procesor/) (the first Bosnian RISC-V processor)

Posts, newest first:

| Date | Topics |
|---|---|
| 2025-02-22 | [open source, FPGA](https://lnkd.in/p/gfA-PDVW) |
| 2024-10-16 | [TetriSaraj, GateMate, open source](https://lnkd.in/p/gmPtFQf4) |
| 2024-08-06 | [FPGA, RISC-V, eduBOS5](https://lnkd.in/p/gYxCatup) |
| 2024-08-01 | [a student's post: RISC-V, FPGA, algorithms](https://lnkd.in/p/g_XGWTQ5) |
| 2023-08-17 | [education, FPGA, SoC](https://lnkd.in/p/gBxTCCTF) |
| 2023-08-05 | [FPGA, HLS, RTL](https://lnkd.in/p/g3Kwhz_F) |
| 2023-06-19 | [FPGA, ASIC, open source](https://lnkd.in/p/ggidk2MG) |
| 2023-06-05 | [education, FPGA, RISC-V](https://lnkd.in/p/gVuj64wF) |
| 2023-06-03 | [FPGA, RISC-V, SoC](https://lnkd.in/p/gAiyZ8m2) |
| 2023-05-31 | [FPGA, FOSS, Yosys](https://lnkd.in/p/gX-Pbq5B) |
| 2023-04-19 | [education, FPGA, Tang Nano 9K](https://lnkd.in/p/gTjUXcsy) |
| 2023-01-02 | [RISC-V, FPGA, ASIC](https://lnkd.in/p/gENgfg4w) |
| 2022-12-30 | [education, Gowin, FPGA](https://lnkd.in/p/gc7tgarn) |
| 2022-12-16 | [RISC-V, FPGA, Gowin](https://lnkd.in/p/g3sw5CUr) |
| 2022-12-09 | [Gowin, education, FPGA](https://lnkd.in/p/g5iFcR5Z) |
| 2022-10-11 | [FPGA, HDMI, video](https://lnkd.in/p/g-xvkvHP) |
| 2022-09-02 | [FPGA, education, RISC-V](https://lnkd.in/p/g6AsyuDA) |
| 2022-07-26 | [chip, FPGA, embedded](https://lnkd.in/p/g-sBBAZE) |
| 2022-05-29 | [maker, FPGA, BiH](https://lnkd.in/p/gjfXcSUK) |
| 2022-05-16 | [Sarajevo Maker Faire](https://lnkd.in/p/gMVGy3T3) |

## Acknowledgments

<div align="center">
  <img width="95%" alt="Thank you! Hvala! To everyone who helped eduBOS5 and its labs come to life: those who teach with them, learn with them and try them out, the communities that gave them a stage, the makers of the chips and boards they run on, and the developers of every open-source tool they are made with." src="0.doc/images/acknowledgments.banner.png">
</div>

<div align="center">
  <a href="https://www.etf.unsa.ba"><img width="22%" alt="UNSA-ETF logo" src="0.doc/artwork/UNSA-ETF.logo.png"></a>
  <a href="https://sarajevo.makerfaire.com"><img width="40%" alt="Maker Faire Sarajevo logo" src="0.doc/artwork/MakerFaire-Sarajevo.logo.png"></a>
</div>

<div align="center">
  <a href="https://www.gowinsemi.com"><img width="16%" alt="Gowin logo" src="0.doc/artwork/GoWin.logo.png"></a>
  <a href="https://sipeed.com"><img width="18%" alt="Sipeed logo" src="0.doc/artwork/Sipeed.logo.png"></a>
  <a href="https://www.seeedstudio.com"><img width="18%" alt="Seeed Studio logo" src="0.doc/artwork/seed-studio.logo.png"></a>
</div>

<div align="center">
  <img width="60%" alt="Sebilj, the wooden fountain on Baščaršija square in Sarajevo, with pigeons" src="0.doc/images/Sarajevo-Sebilj.png">
</div>

-----------

## References

- [Sipeed Tang Nano 20K wiki](https://wiki.sipeed.com/hardware/en/tang/tang-nano-20k/nano-20k.html): the eduSOC target board (GW2AR-18, 8 MB SDRAM in package, HDMI, 40-pin RGB LCD, microSD, WS2812, I2S amp, BL616 USB-UART/JTAG), with its schematic and pinout. Our board and pinout drawings take their pin data from Sipeed
- [TangNano-20K-example](https://github.com/sipeed/TangNano-20K-example), Sipeed: example designs for the board: LEDs, UART, HDMI, RGB LCD, WS2812, audio, NESTang, Linux on LiteX
- [The FPGA Chronicles: Exploring the Tang Nano 20K](https://hackaday.com/2026/09/28/the-fpga-chronicles-exploring-the-tang-nano-20k/), Hackaday: a friendly first look at the board and its FPGA, with a first design and its pin constraints
- [nand2mario's projects](https://nand2mario.github.io/projects): open-source retro cores for the Tang boards (NESTang, SNESTang, TangCore) and a simple SDRAM controller for the Tang Nano 20K
- [RISC-V ISA specifications](https://riscv.org/technical/specifications/): RV32I, M, Zicntr
- [riscv-formal](https://github.com/YosysHQ/riscv-formal), YosysHQ: the formal checks of RISC-V cores through RVFI
- [riscv-tests](https://github.com/riscv-software-src/riscv-tests): the ISA tests of CPU123 lab 10
- [NandTier](https://www.nandtier.com) ([GitHub](https://github.com/NandTier/nandtier)): "Gates to Games", a course from one logic gate to an RV32IM SoC with HDMI, SD card and games on the Tang Nano 9K
- [Nandland](https://nandland.com): beginner FPGA tutorials in Verilog and VHDL, the Go Board, and the book *Getting Started with FPGAs*
- [CS2300: Foundations of Computer Systems Design](https://cse.iitm.ac.in/~ayon/courses/CS2300/CS2300.html), IIT Madras: a course on how a computer is built, with its TARA16 lab
- [HaDes-V](https://github.com/tscheipel/HaDes-V), TU Graz: an open course (MIT) in which students build a pipelined RV32 processor in SystemVerilog, stage by stage against golden models, on a Basys3
- [openPCIE](https://github.com/chili-chips/openPCIE): where eduBOS5 grew up; its SoC, co-simulation and ISS timing model of the core
- [openXC7-TetriSaraj](https://github.com/chili-chips/openXC7-TetriSaraj): our Tetris on a RISC-V SoC with HDMI; eduSOC runs it ([lab 8](1.labs/08.TetriSaraj-Bare/README.md))
- [openeye-CamSI](https://github.com/chili-chips/openeye-CamSI): our open-source camera-to-HDMI video pipeline (MIPI CSI-2 sensors in 720p/1080p on Artix-7)
- [WaveCrux](https://wavecrux.app) and [LintCrux](https://lintcrux.app), Ferrite Engineering: waveforms with the RISC-V decoder and RVFI inspector; four linters with one baseline

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). For AI agents: [AGENTS.md](AGENTS.md).

## License

BSD-3-Clause ([LICENSE](LICENSE), [LICENSES](LICENSES), [REUSE.toml](REUSE.toml); `reuse lint` passes). Third-party files keep their own license, named in their SPDX headers: wyvernSemi's VProc, rv32 ISS and memory model in [`5.sim/0.models/wyvernsemi`](5.sim/0.models/wyvernsemi) (GPL-3.0-or-later, Simon Southwell), fCAPZ in [`2.rtl/1.lib/fpgacapZero`](2.rtl/1.lib/fpgacapZero) (Apache-2.0, bard0 design and BrisbaneSilicon), the SDRAM controller [`sdram_ctrl.sv`](2.rtl/1.lib/sdram/sdram_ctrl.sv) (Apache-2.0, from nand2mario's sdram-tang-nano-20k), the I2C master core (MIT, Alex Forencich), the u-vga16 font of the screen monitor ([`video_png_font.h`](5.sim/0.models/video_png_font.h), Dmitry Bolkhovityanov), riscv-tests in CPU123 lab 10 (BSD-3-Clause, the Regents of the University of California), Gowin-generated IP in the labs (Gowin Semiconductor), the tool logos (their owners).

---
## GenAI

Our repo may contain elements of work facilitated by modern GenAI tools <img alt="Claude" height="16" src="https://cdn.simpleicons.org/claude/D97757">, used under the guidance and supervision of the blood-and-flesh developers.

In the end, it is us, the human devs, who are fully responsible for any shortfalls you may uncover while tapping into repo resources.

--------------------
#### End of Document
