[![Stars](https://badgen.net/github/stars/chili-chips/eduBOS5?label=Stars)](https://github.com/chili-chips/eduBOS5/stargazers)
[![GitLab:Mirror](https://badgen.net/badge/GitLab/Mirror/08C)](https://gitlab.com/chili-chips/eduBOS5)
[![License:BSD-3](https://badgen.net/badge/License/BSD-3/blue)](LICENSES)
[![REUSE:Compliant](https://badgen.net/badge/REUSE/Compliant/green)](REUSE.toml)
[![Lint](https://badgen.net/github/checks/chili-chips/eduBOS5/main/run-lint?label=Lint)](https://github.com/chili-chips/eduBOS5/actions/workflows/lint.yml)
[![Verible](https://badgen.net/github/checks/chili-chips/eduBOS5/main/verible?label=Verible)](https://github.com/chili-chips/eduBOS5/actions/workflows/verible.yml)
[![LintCrux](https://badgen.net/github/checks/chili-chips/eduBOS5/main/lintcrux?label=LintCrux)](https://github.com/chili-chips/eduBOS5/actions/workflows/lintcrux.yml)
[![Sim](https://github.com/chili-chips/eduBOS5/actions/workflows/sim.yml/badge.svg)](https://github.com/chili-chips/eduBOS5/actions/workflows/sim.yml)
[![Formal](https://github.com/chili-chips/eduBOS5/actions/workflows/formal.yml/badge.svg)](https://github.com/chili-chips/eduBOS5/actions/workflows/formal.yml)
[![riscv-formal:Pass](https://badgen.net/badge/riscv-formal/Pass/green)](3.formal/README.md#riscv-formal)
[![JanusHDL:Primary](https://badgen.net/badge/JanusHDL/Primary/green)](#simulation)
[![Verilator:Backup](https://badgen.net/badge/Verilator/Backup/green)](#simulation)
[![Icarus:Learning](https://badgen.net/badge/Icarus/Learning/green)](#simulation)
[![WaveCrux:Primary](https://badgen.net/badge/WaveCrux/Primary/green)](5.sim/README.md#waveforms)
[![Verible:YES](https://badgen.net/badge/Verible/YES/green)](https://github.com/chipsalliance/verible)
[![softfpga:YES](https://badgen.net/badge/softfpga/YES/green)](https://senolgulgonul.github.io/softfpga)
[![fCAPZ:WIP](https://badgen.net/badge/fCAPZ/WIP/orange)](https://github.com/lcapossio/fpgacapZero)
[![Apicula:WIP](https://badgen.net/badge/Apicula/WIP/orange)](https://github.com/YosysHQ/apicula)
[![LiteX:WIP](https://badgen.net/badge/LiteX/WIP/orange)](8.litex/README.md)
[![FreeRTOS:WIP](https://badgen.net/badge/FreeRTOS/WIP/orange)](1.labs/09.TetriSaraj-RTOS/README.md)
[![FemtoRV:Sim only](https://badgen.net/badge/FemtoRV/Sim%20only/orange)](1.labs/08.TetriSaraj-Bare/README.md#bonus-femtorv)
[![PyTorch:WIP](https://badgen.net/badge/PyTorch/WIP/orange)](1.labs/22.soundmind/README.md)
[![emlearn:WIP](https://badgen.net/badge/emlearn/WIP/orange)](1.labs/22.soundmind/README.md#2-emlearn-and-tflite-micro)
[![TFLite Micro:WIP](https://badgen.net/badge/TFLite%20Micro/WIP/orange)](1.labs/22.soundmind/README.md#2-emlearn-and-tflite-micro)

# eduBOS5

<div align="center">
  <img alt="eduBOS5 logo" width="20%" src="0.doc/artwork/eduBOS5.logo.png">
  <img alt="eduSOC logo" width="17%" src="0.doc/artwork/eduSOC.logo.png">
  <img alt="eduML logo" width="17%" src="0.doc/artwork/eduML.logo.drawio.png">
  <img alt="ETFPGA logo" width="22%" src="0.doc/artwork/ETFPGA.logo.png">
</div>

**eduBOS5 is a small RISC-V CPU (RV32I, optional M, C, Zicntr and ICACHE) in plain SystemVerilog, made for teaching and for FPGA SoCs.** It runs on any FPGA: no vendor primitive is needed. It is the default CPU of [openPCIE](https://github.com/chili-chips/openPCIE) and [wireguard-fpga](https://github.com/chili-chips/wireguard-fpga), and runs in [openCologne-PCIE](https://github.com/chili-chips/openCologne-PCIE).

- **Multicycle, one instruction at a time:** 2 or 3 clocks per instruction (the 2-state or the 3-state core). Fmax > 110 MHz on Gowin Arora (> 250 MHz on Artix-7): every path 1 clock, no multicycle constraint.
- **Options by parameter:** RV32M in a fixed clock count, Zicntr counters, the traps and interrupts FreeRTOS needs (`PLUS_RTOS`), `custom-0` instructions to a unit of your own (`PLUS_CFU`), 16-bit compressed instructions (`PLUS_RVC`), a fetch that waits for a cache (`imem_rdy`, 3-state), register file in LUT RAM or block RAM, halt/halted for a debugger, x0 by RAM init (FPGA) or mux (ASIC).
- **Checked against the ISA:** riscv-formal passes every instruction and the consistency checks, on both cores ([`3.formal`](3.formal/README.md)).
- **eduSOC:** eduBOS5 with memories, CSR and peripherals, on the [Sipeed Tang Nano 20K](https://wiki.sipeed.com/hardware/en/tang/tang-nano-20k/nano-20k.html) (Gowin GW2AR-18) at 108 MHz. CPU, IMEM, DMEM, SDRAM (also for code, through an instruction cache: `PLUS_ICACHE`), UART (console, program loader, bus master for a PC), LEDs and buttons, RTC, and the peripherals of the board: I2C (the monitor's EDID), SPI flash, microSD (SPI mode or the 4-bit SD bus), WS2812, I2S audio, a DS2 gamepad or a 5-way rocker, the BL616 link, and video on HDMI 1280x720p60 or the 5" 800x480 RGB LCD. Each has a driver and an example program; the [TetriSaraj game](1.labs/08.TetriSaraj-Bare/README.md) plays on it, bare metal. Simulated with device models, linted, built with Gowin EDA (both video outputs meet 108 MHz) and, in progress, with the open-source [Apicula](https://github.com/YosysHQ/apicula) flow (Yosys + nextpnr).

<p align="center"><a href="https://chili-chips.github.io/eduBOS5/1.labs/22.soundmind/player/"><img width="420" alt="Prelisten audio that your eduSOC/eduML RTL+FW labs will synthesize. 183 tunes in your browser, on saz, cello, clarinet or two voices, male and female" src="0.doc/artwork/play-button.svg"></a><br><sub>Lab 22's player, also on <a href="https://chili-chips.gitlab.io/eduBOS5/1.labs/22.soundmind/player/">GitLab</a></sub></p>

> ### [23 hands-on labs](#labs)
> From LED blinkers and HDMI games to a CPU built step by step, its peripherals, sound synthesis, sprites, TetriSaraj game and ML-generated sound. On the Sipeed Tang Nano 20K, with Gowin EDA, JanusHDL and Verilator.
>
> **Start here:** [Getting started](GETTING-STARTED.md): the parts to buy, the tools, a first build on the board, fixes for the usual pitfalls. Then pick your labs on the [lab map](1.labs/README.md): level, hours, what comes first, a semester plan. No board yet? Try [softfpga](#simulation) in the browser.

<table align="center"><tr>
<td width="67%"><img width="100%" alt="The ray-chasing game on an HDMI monitor: rings in yellow, two cyan bars" src="0.doc/images/HDMI-teaser.jpg"><br><a href="5.sim/0.models/README.md"><img width="100%" alt="TetriSaraj in simulation, decoded at the HDMI pins: the whole 1650x750 raster, porches black, H sync blue, V sync magenta, markers X Y Z W at the measured timing" src="0.doc/images/TetriSaraj.sim-hdmi-raster.png"></a></td>
<td width="33%"><video width="100%" controls muted src="https://github.com/user-attachments/assets/c8092e20-7229-4c54-b219-0ddff0bdf0af"></video></td>
</tr></table>

<div align="center">
  <i>Top left and right: the ray-chasing game of the <a href="1.labs/02.HDMI123/README.md">HDMI labs</a>, straight from the FPGA to the monitor, without eduBOS5, just to warm up. Bottom left: <a href="1.labs/08.TetriSaraj-Bare/README.md">TetriSaraj</a> on eduSOC in simulation, the whole raster as decoded at the HDMI pins, with its timing marked (<a href="5.sim/0.models/README.md">the models</a>).</i>
</div>

### Ecosystem

eduBOS5 is the CPU of these open-source projects:

<table align="center"><tr>
<td align="center" width="33%"><a href="https://github.com/chili-chips/openPCIE"><img height="96" alt="openPCIE Root Complex project logo" src="0.doc/artwork/pcie2rootc.hex.png"></a><br><b><a href="https://github.com/chili-chips/openPCIE">openPCIE</a></b><br><sub>AMD Artix-7</sub><br>the PCIE Root Complex SoC: 2-state, 3-state at x4 Gen2; eduBOS5 runs at 250 MHz</td>
<td align="center" width="33%"><a href="https://github.com/chili-chips/wireguard-fpga"><img height="96" alt="wireguard-fpga project logo" src="0.doc/artwork/wireguard-fpga.logo.png"></a><br><b><a href="https://github.com/chili-chips/wireguard-fpga">wireguard-fpga</a></b><br><sub>AMD Artix-7</sub><br>the WireGuard control plane, RV32IM</td>
<td align="center" width="33%"><a href="https://github.com/chili-chips/openCologne-PCIE"><img height="96" alt="openCologne-PCIE project logo" src="0.doc/artwork/openCologne-PCIE.hex.png"></a><br><b><a href="https://github.com/chili-chips/openCologne-PCIE">openCologne-PCIE</a></b><br><sub>Cologne Chip GateMate</sub><br>the SoC: 3-state, register file in block RAM (<code>USE_BRAMRF</code>)</td>
</tr></table>

### How is it made?!

**The core.** eduBOS5 fetches from IMEM and loads and stores through DMEM, on two separate buses (Harvard). One state machine runs decode, the register file and the ALU, 2 or 3 states per instruction; the options (RV32M, compressed instructions, counters, the register file's RAM, halt) are parameters, so the same code serves a classroom and an SoC.

<div align="center">
  <img alt="eduBOS5 block diagram" width="100%" src="0.doc/images/eduBOS5.block-diagram.png">
</div>

The core in depth (options, cycles per instruction, halt, RV32M, 3-state timing, formal): [eduBOS5 README](2.rtl/2.eduBOS5/README.md). RTL rules: [CONTRIBUTING.md](CONTRIBUTING.md#rtl-coding-rules).

### File Structure

<table>
<tr>
<td width="33%">📚 <b><a href="0.doc"><code>0.doc</code></a></b><br><sub>diagrams (draw.io and PNG), logos</sub></td>
<td width="33%">🧪 <b><a href="1.labs/README.md"><code>1.labs</code></a></b><br><sub>the labs: projects, RTL, benches, notes; the lab map</sub></td>
<td width="33%">🧠 <b><a href="2.rtl/README.md"><code>2.rtl</code></a></b><br><sub>the CPU, the SoC; the block library: peripherals, audio, NN</sub></td>
</tr>
<tr>
<td>✅ <b><a href="3.formal/README.md"><code>3.formal</code></a></b><br><sub>riscv-formal</sub></td>
<td>💾 <b><a href="4.sw/README.md"><code>4.sw</code></a></b><br><sub>firmware: drivers, examples, music</sub></td>
<td>📈 <b><a href="5.sim/README.md"><code>5.sim</code></a></b><br><sub>benches, device models, VProc and ISS, WaveCrux</sub></td>
</tr>
<tr>
<td>🔨 <b><a href="6.build/README.md"><code>6.build</code></a></b><br><sub>CSR, firmware, bitstream (Gowin EDA, Apicula), lint</sub></td>
<td>🔌 <b><a href="7.test/README.md"><code>7.test</code></a></b><br><sub>on the board: console, UART scripts</sub></td>
<td>🧩 <b><a href="8.litex/README.md"><code>8.litex</code></a></b><br><sub>eduBOS5 in LiteX: BIOS in sim (WIP)</sub></td>
</tr>
<tr>
<td>⚙️ <b><a href=".github/workflows"><code>.github</code></a></b><br><sub>CI: lint, sim, formal, GitLab mirror</sub></td>
<td></td>
<td></td>
</tr>
</table>

### eduSOC

**The SoC.** eduSOC puts eduBOS5 on the Tang Nano 20K with its memories and the board's peripherals. The CPU's data bus reaches DMEM, the SDRAM, the video frame buffer and the CSR registers (generated from SystemRDL with PeakRDL), so a driver is a few register reads and writes. The system runs on one 108 MHz clock; the video has its own pixel clock.

<div align="center">
  <img alt="eduSOC block diagram" width="100%" src="0.doc/images/eduSOC.block-diagram.png">
</div>

The SoC in depth: [`2.rtl`](2.rtl/README.md), the firmware and its drivers: [`4.sw`](4.sw/README.md).

**The board.** The Sipeed Tang Nano 20K: a GW2AR-18 FPGA with 8 MB SDRAM inside, HDMI, an RGB LCD connector, microSD, a speaker amplifier, six LEDs and two buttons. A BL616 on the board loads the FPGA and gives it a UART over USB-C. First a tour, then every header pin and what eduSOC does with it (pin data: Sipeed; eduSOC's pins: [`6.build/eduSOC.cst`](6.build/eduSOC.cst)).

<div align="center">
  <img alt="The Tang Nano 20K, top and back, with numbered parts: USB-C, buttons S1 and S2, the GW2AR-18 FPGA, six LEDs, the BL616, the flash, the RGB LCD connector, HDMI, the WS2812 LED and the speaker pads; on the back the microSD slot, the 27 MHz oscillator, the MS5351 clock generator, DC-DC converters and LDOs" width="100%" src="0.doc/images/tang-nano-20k.board.png">
</div>

<div align="center">
  <img alt="The Tang Nano 20K pinout, top view, USB-C up: for each of the 40 header pins its FPGA pin number, I/O name and bank, what the board wires to it, and the eduSOC signal on it; below, the eduSOC pins that are not on the headers" width="100%" src="0.doc/images/tang-nano-20k.pinout.png">
</div>

### Labs

The labs, in order; each one's level, hours, prerequisites and parts, and a semester plan: [the lab map](1.labs/README.md).

<table>
<tr>
<td width="25%">🔵 <b>0</b> <a href="1.labs/00.GPIO-LED-PushButton/README.md">GPIO-LED-PushButton</a><br><sub><b>suite of 4 labs:</b> LED patterns, FSMs, debounced buttons</sub><table><tr><td><sub><a href="1.labs/00.GPIO-LED-PushButton/LAB_0---IntroToolsSetup/README.md" title="Intro Tools Setup"><code>0</code></a></sub></td><td><sub><a href="1.labs/00.GPIO-LED-PushButton/LAB_1---My1stCrudeVerilogBlinker/README.md" title="My 1st Crude Verilog Blinker"><code>1</code></a></sub></td><td><sub><a href="1.labs/00.GPIO-LED-PushButton/LAB_2---BlinkerBuster/README.md" title="Blinker Buster"><code>2</code></a></sub></td><td><sub><a href="1.labs/00.GPIO-LED-PushButton/LAB_3---PatternsAndButtons/README.md" title="Patterns And Buttons"><code>3</code></a></sub></td></tr></table></td>
<td width="25%">🔵 <b>1</b> <a href="1.labs/01.poor-student-RTC/README.md">poor-student-RTC</a><br><sub>real-time clock: counters, carry, wide registers</sub></td>
<td width="25%">🔵 <b>2</b> <a href="1.labs/02.HDMI123/README.md">HDMI123</a><br><sub><b>suite of 8 labs:</b> HDMI: test pattern, video modes, a small game</sub><table><tr><td><sub><a href="1.labs/02.HDMI123/LAB_0---TestPattern/README.md" title="Test Pattern"><code>0</code></a></sub></td><td><sub><a href="1.labs/02.HDMI123/LAB_1---VideoModes/README.md" title="Video Modes"><code>1</code></a></sub></td><td><sub><a href="1.labs/02.HDMI123/LAB_2---Animation/README.md" title="Animation"><code>2</code></a></sub></td><td><sub><a href="1.labs/02.HDMI123/LAB_3---Jumping/README.md" title="Jumping"><code>3</code></a></sub></td></tr><tr><td><sub><a href="1.labs/02.HDMI123/LAB_4---Obstacles/README.md" title="Obstacles"><code>4</code></a></sub></td><td><sub><a href="1.labs/02.HDMI123/LAB_5---Hitbox/README.md" title="Hitbox"><code>5</code></a></sub></td><td><sub><a href="1.labs/02.HDMI123/LAB_6---ConstantFlight/README.md" title="Constant Flight"><code>6</code></a></sub></td><td><sub><a href="1.labs/02.HDMI123/LAB_7---FlightOnClick/README.md" title="Flight On Click"><code>7</code></a></sub></td></tr></table></td>
<td width="25%">🔵 <b>3</b> <a href="1.labs/03.fake-frame-buffer/README.md">fake-frame-buffer</a><br><sub>a light frame buffer: 40x30 tiles, RAM latency</sub></td>
</tr>
<tr>
<td width="25%">🔵 <b>4</b> <a href="1.labs/04.wall-clock/README.md">wall-clock</a><br><sub>a big HH:MM:SS clock, a clock crossing</sub></td>
<td width="25%">🟡 <b>5</b> <a href="1.labs/05.debug-bringup/README.md">debug-bringup</a><br><sub>inside the chip: fCAPZ, virtual I/O</sub></td>
<td width="25%">🔵 <b>6</b> <a href="#cpu123">CPU123</a><br><sub><b>suite of 18 labs:</b> the CPU, step by step (below)</sub><table><tr><td><sub><a href="1.labs/06.CPU123/LAB_01---MemoryPreloadedPatterns/README.md" title="Memory Preloaded Patterns"><code>1</code></a></sub></td><td><sub><a href="1.labs/06.CPU123/LAB_02---InstructionDecoder/README.md" title="Instruction Decoder"><code>2</code></a></sub></td><td><sub><a href="1.labs/06.CPU123/LAB_03---RegBank%26Pipeline/README.md" title="Reg Bank & Pipeline"><code>3</code></a></sub></td><td><sub><a href="1.labs/06.CPU123/LAB_04---ALU/README.md" title="ALU"><code>4</code></a></sub></td></tr><tr><td><sub><a href="1.labs/06.CPU123/LAB_05---JUMP%26BRANCH/README.md" title="JUMP & BRANCH"><code>5</code></a></sub></td><td><sub><a href="1.labs/06.CPU123/LAB_06---LUI%26AUIPC%26TimingAnalysis/README.md" title="LUI & AUIPC & Timing Analysis"><code>6</code></a></sub></td><td><sub><a href="1.labs/06.CPU123/LAB_07---SOC%26Memory/README.md" title="SOC & Memory"><code>7</code></a></sub></td><td><sub><a href="1.labs/06.CPU123/LAB_08---LOAD%26STOREunaligned/README.md" title="LOAD & STOREunaligned"><code>8</code></a></sub></td></tr><tr><td><sub><a href="1.labs/06.CPU123/LAB_09---SizeOptimization%26Compiling/README.md" title="Size Optimization & Compiling"><code>9</code></a></sub></td><td><sub><a href="1.labs/06.CPU123/LAB_10---Verification/README.md" title="Verification"><code>10</code></a></sub></td><td><sub><a href="1.labs/06.CPU123/LAB_11---ISS/README.md" title="ISS"><code>11</code></a></sub></td><td><sub><a href="1.labs/06.CPU123/LAB_12---VProc/README.md" title="VProc"><code>12</code></a></sub></td></tr><tr><td><sub><a href="1.labs/06.CPU123/LAB_13---CSRs%26Traps/README.md" title="CSRs & Traps"><code>13</code></a></sub></td><td><sub><a href="1.labs/06.CPU123/LAB_14---Interrupts/README.md" title="Interrupts"><code>14</code></a></sub></td><td><sub><a href="1.labs/06.CPU123/LAB_15---Timer/README.md" title="Timer"><code>15</code></a></sub></td><td><sub><a href="1.labs/06.CPU123/LAB_16---ContextSwitch/README.md" title="Context Switch"><code>16</code></a></sub></td></tr><tr><td><sub><a href="1.labs/06.CPU123/LAB_17---Compressed/README.md" title="Compressed instructions"><code>17</code></a></sub></td><td><sub><a href="1.labs/06.CPU123/LAB_18---ICache/README.md" title="Instruction cache"><code>18</code></a></sub></td></tr></table></td>
<td width="25%">🔵 <b>7</b> <a href="1.labs/07.UART/README.md">UART</a><br><sub>baud divider, mid-bit sampling, a FIFO</sub></td>
</tr>
<tr>
<td width="25%">🔵 <b>8</b> <a href="1.labs/08.TetriSaraj-Bare/README.md">TetriSaraj-Bare</a><br><sub>the game on bare metal</sub></td>
<td width="25%">🔵 <b>9</b> <a href="1.labs/09.TetriSaraj-RTOS/README.md">TetriSaraj-RTOS</a><br><sub>the same game on FreeRTOS</sub></td>
<td width="25%">🔵 <b>10</b> <a href="1.labs/10.SPI_master/README.md">SPI_master</a><br><sub>SPI modes, SCK by counting, the flash</sub></td>
<td width="25%">🔵 <b>11</b> <a href="1.labs/11.I2C_master/README.md">I2C_master</a><br><sub>open drain, ACKs: the monitor's EDID</sub></td>
</tr>
<tr>
<td width="25%">🔵 <b>12</b> <a href="1.labs/12.SDRAM/README.md">SDRAM</a><br><sub>rows, banks, latency, refresh</sub></td>
<td width="25%">🔵 <b>13</b> <a href="1.labs/13.solid-storage/README.md">solid-storage</a><br><sub><b>suite of 2 labs:</b> SPI flash, then the microSD card</sub><table><tr><td><sub><a href="1.labs/13.solid-storage/README.md#1-the-on-board-spi-flash" title="The on-board SPI flash"><code>1</code></a></sub></td><td><sub><a href="1.labs/13.solid-storage/README.md#2-the-microsd-card" title="The microSD card"><code>2</code></a></sub></td></tr></table></td>
<td width="25%">🔵 <b>14</b> <a href="1.labs/14.I2S_master/README.md">I2S_master</a><br><sub>a note in tune: BCLK, LRCK, a FIFO, no CPU</sub></td>
<td width="25%">🔵 <b>15</b> <a href="1.labs/15.soundbeeps/README.md">soundbeeps</a><br><sub><b>suite of 7 labs:</b> 4 voices, sine by table and CORDIC, ADSR</sub><table><tr><td><sub><a href="1.labs/15.soundbeeps/LAB_1---DDS/README.md" title="DDS"><code>1</code></a></sub></td><td><sub><a href="1.labs/15.soundbeeps/LAB_2---SineGenerators/README.md" title="Sine Generators"><code>2</code></a></sub></td><td><sub><a href="1.labs/15.soundbeeps/LAB_3---BetterTable/README.md" title="Better Table"><code>3</code></a></sub></td><td><sub><a href="1.labs/15.soundbeeps/LAB_4---CordicFolded/README.md" title="CORDIC, folded"><code>4</code></a></sub></td></tr><tr><td><sub><a href="1.labs/15.soundbeeps/LAB_5---Envelopes/README.md" title="Envelopes"><code>5</code></a></sub></td><td><sub><a href="1.labs/15.soundbeeps/LAB_6---MixerAndChords/README.md" title="Mixer And Chords"><code>6</code></a></sub></td><td><sub><a href="1.labs/15.soundbeeps/LAB_7---EffectsAndTricks/README.md" title="Effects And Tricks"><code>7</code></a></sub></td></tr></table></td>
</tr>
<tr>
<td width="25%">🔵 <b>16</b> <a href="1.labs/16.soundmath-minus/README.md">soundmath-minus</a><br><sub><b>suite of 3 labs:</b> filters, noise: SID-style subtractive</sub><table><tr><td><sub><a href="1.labs/16.soundmath-minus/LAB_1---Filter/README.md" title="Filter"><code>1</code></a></sub></td><td><sub><a href="1.labs/16.soundmath-minus/LAB_2---NoiseRingSync/README.md" title="Noise, Ring, Sync"><code>2</code></a></sub></td><td><sub><a href="1.labs/16.soundmath-minus/LAB_3---WahAndMix/README.md" title="Wah And Mix"><code>3</code></a></sub></td></tr></table></td>
<td width="25%">🔵 <b>17</b> <a href="1.labs/17.soundmath-plus/README.md">soundmath-plus</a><br><sub><b>suite of 4 labs:</b> additive: 32 partials, drawbars, a bell</sub><table><tr><td><sub><a href="1.labs/17.soundmath-plus/LAB_1---Partials/README.md" title="Partials"><code>1</code></a></sub></td><td><sub><a href="1.labs/17.soundmath-plus/LAB_2---Drawbars/README.md" title="Drawbars"><code>2</code></a></sub></td><td><sub><a href="1.labs/17.soundmath-plus/LAB_3---Envelopes/README.md" title="Envelopes"><code>3</code></a></sub></td><td><sub><a href="1.labs/17.soundmath-plus/LAB_4---eduSOC/README.md" title="eduSOC"><code>4</code></a></sub></td></tr></table></td>
<td width="25%">🔵 <b>18</b> <a href="1.labs/18.soundsprites/README.md">soundsprites</a><br><sub><b>suite of 5 labs:</b> wave tables in SDRAM, a MOD player</sub><table><tr><td><sub><a href="1.labs/18.soundsprites/LAB_1---Voice/README.md" title="A voice"><code>1</code></a></sub></td><td><sub><a href="1.labs/18.soundsprites/LAB_2---FetchAhead/README.md" title="Fetch ahead"><code>2</code></a></sub></td><td><sub><a href="1.labs/18.soundsprites/LAB_3---ModPlayer/README.md" title="A MOD player"><code>3</code></a></sub></td></tr><tr><td><sub><a href="1.labs/18.soundsprites/LAB_4---Effects/README.md" title="Effects from memory"><code>4</code></a></sub></td><td><sub><a href="1.labs/18.soundsprites/LAB_5---TableTricks/README.md" title="Table tricks"><code>5</code></a></sub></td></tr></table></td>
<td width="25%">🔵 <b>19</b> <a href="1.labs/19.soundblaster/README.md">soundblaster</a><br><sub><b>suite of 11 labs:</b> OPL3 FM, bit-exact with Nuked-OPL3, down to a small chip at 108 MHz</sub><table><tr><td><sub><a href="1.labs/19.soundblaster/LAB_1---PortAsIs/README.md" title="Port As Is"><code>1</code></a></sub></td><td><sub><a href="1.labs/19.soundblaster/LAB_2---HostRegsTimers/README.md" title="Host Regs Timers"><code>2</code></a></sub></td><td><sub><a href="1.labs/19.soundblaster/LAB_3---PhaseGen/README.md" title="Phase Gen"><code>3</code></a></sub></td><td><sub><a href="1.labs/19.soundblaster/LAB_4---LogSineExp/README.md" title="Log Sine Exp"><code>4</code></a></sub></td></tr><tr><td><sub><a href="1.labs/19.soundblaster/LAB_5---Envelope/README.md" title="Envelope"><code>5</code></a></sub></td><td><sub><a href="1.labs/19.soundblaster/LAB_6---Operator/README.md" title="Operator"><code>6</code></a></sub></td><td><sub><a href="1.labs/19.soundblaster/LAB_7---Mix/README.md" title="Mix"><code>7</code></a></sub></td><td><sub><a href="1.labs/19.soundblaster/LAB_8---eduSOC/README.md" title="eduSOC"><code>8</code></a></sub></td></tr><tr><td><sub><a href="1.labs/19.soundblaster/LAB_9---TetriSaraj/README.md" title="TetriSaraj"><code>9</code></a></sub></td><td><sub><a href="1.labs/19.soundblaster/LAB_10---ExactClock/README.md" title="Exact Clock"><code>10</code></a></sub></td><td><sub><a href="1.labs/19.soundblaster/LAB_11---SmallChip/README.md" title="Small Chip"><code>11</code></a></sub></td></tr></table></td>
</tr>
<tr>
<td width="25%">🔵 <b>20</b> <a href="1.labs/20.videosprites/README.md">videosprites</a><br><sub><b>suite of 6 labs:</b> sprites like the C64's VIC-II, more and bigger</sub><table><tr><td><sub><a href="1.labs/20.videosprites/LAB_1---OneSprite/README.md" title="One Sprite"><code>1</code></a></sub></td><td><sub><a href="1.labs/20.videosprites/LAB_2---LineBuffer/README.md" title="Line Buffer"><code>2</code></a></sub></td><td><sub><a href="1.labs/20.videosprites/LAB_3---StretchMirror/README.md" title="Stretch Mirror"><code>3</code></a></sub></td></tr><tr><td><sub><a href="1.labs/20.videosprites/LAB_4---eduSOC/README.md" title="eduSOC"><code>4</code></a></sub></td><td><sub><a href="1.labs/20.videosprites/LAB_5---Multiplex/README.md" title="Multiplex"><code>5</code></a></sub></td><td><sub><a href="1.labs/20.videosprites/LAB_6---CopperBlitter/README.md" title="Copper Blitter"><code>6</code></a></sub></td></tr></table></td>
<td width="25%">🔵 <b>21</b> <a href="1.labs/21.TetriSaraj-Full/README.md">TetriSaraj-Full</a><br><sub>all of it: tiles, sprites, FM music from a hardware sequencer, high scores</sub></td>
<td width="25%">🟡 <b>22</b> <a href="1.labs/22.soundmind/README.md">soundmind</a><br><sub><b>suite of 11 labs, 3 bonus:</b> machine learning: tunes, timbres, a MAC array, an arranger on 32 voices</sub><table><tr><td><sub><a href="1.labs/22.soundmind/README.md#0a-rules-by-hand" title="Rules, by hand"><code>0a</code></a></sub></td><td><sub><a href="1.labs/22.soundmind/README.md#0b-markov-chain" title="Markov chain"><code>0b</code></a></sub></td><td><sub><a href="1.labs/22.soundmind/README.md#1-our-int8-c" title="Our int8 C"><code>1</code></a></sub></td><td><sub><a href="1.labs/22.soundmind/README.md#2-emlearn-and-tflite-micro" title="emlearn and TFLite Micro"><code>2</code></a></sub></td></tr><tr><td><sub><a href="1.labs/22.soundmind/README.md#3-mac-array-through-the-csr" title="MAC array, through the CSR"><code>3</code></a></sub></td><td><sub><a href="1.labs/22.soundmind/README.md#4-the-same-mac-as-an-instruction" title="The same MAC as an instruction"><code>4</code></a></sub></td><td><sub><a href="1.labs/22.soundmind/README.md#5-tflite-micro-on-our-mac" title="TFLite Micro on our MAC"><code>5</code></a></sub></td><td><sub><a href="1.labs/22.soundmind/README.md#6-the-macs-inputs-as-a-ring" title="The MAC's inputs as a ring"><code>6</code></a></sub></td></tr><tr><td><sub><a href="1.labs/22.soundmind/README.md#7-the-draw-amdahls-law" title="The draw: Amdahl's law"><code>7</code></a></sub></td><td><sub><a href="1.labs/22.soundmind/README.md#8-the-macs-outputs-as-a-ring-planned" title="The MAC's outputs as a ring (planned)"><code>8</code></a></sub></td><td><sub><a href="1.labs/22.soundmind/LAB_9---Arranger/README.md" title="The arranger, on one chip"><code>9</code></a></sub></td><td><sub><a href="1.labs/22.soundmind/BONUS_1---Correlator/README.md" title="Bonus: which instrument? A correlator first"><code>B1</code></a></sub></td></tr><tr><td><sub><a href="1.labs/22.soundmind/BONUS_2---Spectrogram/README.md" title="Bonus: a spectrogram on the MAC"><code>B2</code></a></sub></td><td><sub><a href="1.labs/22.soundmind/BONUS_3---RingCounters/README.md" title="Bonus: ring counters in hardware"><code>B3</code></a></sub></td></tr></table></td>
<td width="25%">⚪ <b>23</b> <a href="1.labs/23.usb/README.md">usb</a><br><sub><b>suite of 2 labs:</b> a USB host for keyboards and gamepads, then our own 480 Mb/s soft PHY</sub><table><tr><td><sub><a href="1.labs/23.usb/README.md#part-1-a-host-for-keyboards-and-gamepads" title="A host for keyboards and gamepads (planned)"><code>1</code></a></sub></td><td><sub><a href="1.labs/23.usb/README.md#part-2-our-own-high-speed-phy" title="Our own high-speed PHY (planned)"><code>2</code></a></sub></td></tr></table></td>
</tr>
<tr>
<td width="25%"><sub>🟢 Rdy2Play: board-tested<br>🔵 simulated, timing met<br>🟡 work in progress<br>⚪ planned</sub></td>
</tr>
</table>

**One soundtrack, richer lab by lab.** TetriSaraj plays three sevdalinkas, traditional love songs of Bosnia and Herzegovina: first on the CPU in [lab 8](1.labs/08.TetriSaraj-Bare/README.md#the-sound) ([listen](1.labs/08.TetriSaraj-Bare/TetriSaraj-song-3-ja-posetah-sefteli-sokakom.wav)), then on the new synth of each sound lab: [15](1.labs/15.soundbeeps/README.md), [16](1.labs/16.soundmath-minus/README.md), [17](1.labs/17.soundmath-plus/README.md), [18](1.labs/18.soundsprites/README.md), [19](1.labs/19.soundblaster/README.md), [21](1.labs/21.TetriSaraj-Full/README.md), [22](1.labs/22.soundmind/README.md).

<div align="center">
  <img alt="How retro games stored their music, four formats. Chip music (SID, NSF, SPC), Commodore 64 and its SID chip: the game's player code and note data, 1 to 10 KB a song; the smallest, but plays only on its chip. Register logs (VGM, IMF), the AdLib card and its Yamaha YM3812: every write to the sound chip, timed, 10 to 100 KB; exact, but tied to one chip. Tracker modules (MOD, XM, IT), the Amiga and its Paula chip: note patterns and the instruments' recordings, 20 to 500 KB; real instruments, the same everywhere, but big, mostly recordings. MIDI (.mid), ours, the Roland SCC-1 and a MIDI cable: notes, which, when, how loud, which instrument, 2 to 30 KB; any synth plays it, but it sounds only as good as its synth" width="90%" src="0.doc/images/retro-music-formats.png">
</div>

**How we store music?** We score it with MIDI, which is a playbook, not the sounds, so the same `.mid` file plays on each lab's synth: the CPU's square wave (8), the hardware oscillators and envelopes (15), filters (16), sines (17), recordings (18) and FM (19). One format, learned once, and the change you hear is the synth's alone. It also has the largest library: tens of thousands of game themes ([VGMusic](https://www.vgmusic.com)) and much of the classical repertoire ([Mutopia](https://www.mutopiaproject.org)) are free to download and play on your own eduSOC.

<div align="center">
  <img alt="One score, every synth: song.mid, a score of notes, feeds eight sound labs, each drawn with its own waveform: lab 8 a plucked square wave, the CPU computing every sample; in hardware, 15 oscillators and envelopes, 16 filters (subtractive), 17 a sum of sines (additive), 18 wave tables of recordings, 19 FM; 21 all together in the full game; 22 machine-learned timbres, from a small neural network. Play one song lab after lab and hear the sound grow" width="100%" src="0.doc/images/MIDI.one-score.png">
</div>

The songs as MIDI files, and eduSOC's sample rate: [`4.sw`](4.sw/README.md#music).

#### CPU123

The tools setup and the first blinkers are in [0. GPIO-LED-PushButton](1.labs/00.GPIO-LED-PushButton/README.md).

<table>
<tr>
<td width="25%">🔵 <b>1</b> <a href="1.labs/06.CPU123/LAB_01---MemoryPreloadedPatterns/README.md">Memory</a><br><sub>preloaded patterns, a PLL, a clock divider</sub></td>
<td width="25%">🔵 <b>2</b> <a href="1.labs/06.CPU123/LAB_02---InstructionDecoder/README.md">Decoder</a><br><sub>RV32I formats, opcodes, immediates</sub></td>
<td width="25%">🔵 <b>3</b> <a href="1.labs/06.CPU123/LAB_03---RegBank&amp;Pipeline/README.md">Registers</a><br><sub>the register file, fetch / read / execute</sub></td>
<td width="25%">🔵 <b>4</b> <a href="1.labs/06.CPU123/LAB_04---ALU/README.md">ALU</a><br><sub>arithmetic, logic, shifts</sub></td>
</tr>
<tr>
<td width="25%">🔵 <b>5</b> <a href="1.labs/06.CPU123/LAB_05---JUMP&amp;BRANCH/README.md">Jumps, branches</a><br><sub>JAL, JALR, the six branches</sub></td>
<td width="25%">🔵 <b>6</b> <a href="1.labs/06.CPU123/LAB_06---LUI&amp;AUIPC&amp;TimingAnalysis/README.md">LUI, AUIPC, timing</a><br><sub>the path that sets Fmax</sub></td>
<td width="25%">🔵 <b>7</b> <a href="1.labs/06.CPU123/LAB_07---SOC&amp;Memory/README.md">SoC</a><br><sub>the core and its program in block RAM</sub></td>
<td width="25%">🔵 <b>8</b> <a href="1.labs/06.CPU123/LAB_08---LOAD&amp;STOREunaligned/README.md">Loads, stores</a><br><sub>byte lanes, misaligned accesses</sub></td>
</tr>
<tr>
<td width="25%">🔵 <b>9</b> <a href="1.labs/06.CPU123/LAB_09---SizeOptimization&amp;Compiling/README.md">Smaller, and C</a><br><sub>shared adder, memory-mapped I/O, GCC</sub></td>
<td width="25%">🔵 <b>10</b> <a href="1.labs/06.CPU123/LAB_10---Verification/README.md">Verification</a><br><sub>39 riscv-tests against a reference model</sub></td>
<td width="25%">🔵 <b>11</b> <a href="1.labs/06.CPU123/LAB_11---ISS/README.md">ISS</a><br><sub>traces against wyvernSemi's rv32; a planted bug found</sub></td>
<td width="25%">🔵 <b>12</b> <a href="1.labs/06.CPU123/LAB_12---VProc/README.md">VProc</a><br><sub>a C driver on the RTL, no CPU</sub></td>
</tr>
<tr>
<td width="25%">🔵 <b>13</b> <a href="1.labs/06.CPU123/LAB_13---CSRs&amp;Traps/README.md">CSRs, traps</a><br><sub>Zicsr, <code>ecall</code>, a console; 51 tests pass</sub></td>
<td width="25%">🔵 <b>14</b> <a href="1.labs/06.CPU123/LAB_14---Interrupts/README.md">Interrupts</a><br><sub><code>mie</code>, <code>mip</code>, WFI; the latency measured</sub></td>
<td width="25%">🔵 <b>15</b> <a href="1.labs/06.CPU123/LAB_15---Timer/README.md">Timer</a><br><sub><code>mtime</code>, <code>mtimecmp</code>, a 1 ms tick</sub></td>
<td width="25%">🔵 <b>16</b> <a href="1.labs/06.CPU123/LAB_16---ContextSwitch/README.md">Context switch</a><br><sub>three tasks, round robin, yield by <code>ecall</code></sub></td>
</tr>
<tr>
<td width="25%">🟢 <b>17</b> <a href="1.labs/06.CPU123/LAB_17---Compressed/README.md">Compressed</a><br><sub>16-bit instructions: an expander, a halfword fetch; code 7 % smaller (composer, lab 22) to 27 % (FreeRTOS demo); board-tested on the openPCIE and openCologne-PCIE boards</sub></td>
<td width="25%">🔵 <b>18</b> <a href="1.labs/06.CPU123/LAB_18---ICache/README.md">Instruction cache</a><br><sub>code from SDRAM: 4 KB, 99.97 % hits on TetriSaraj; <code>fence.i</code></sub></td>
</tr>
</table>

Each lab: `README.md`, `0.doc` (the drawings and pictures; the old `.docx` notes, not kept up to date), `1.gowin` (Gowin EDA project, constraints, RTL, `run-gowin.tcl` for a batch build), `2.sim` (a self-checking bench: `run-sim.sh` prints PASS or FAIL; `WAVES=1` writes an FST and a WaveCrux session), `3.apicula` (`run-apicula.sh`: the same build with Yosys, nextpnr and Apicula). CPU123 labs 1 to 9 and 13 to 16 build for the Tang Nano 20K, and the benches of labs 1 to 16 pass in CI; the board test is still to come. Labs 10 to 12 have no board build: lab 10's `2.sw` holds the riscv-tests, and `3.sim/run-sim.sh` builds and runs them on lab 9's CPU; lab 11 runs them on the ISS too (`2.iss`, `3.sim`); lab 12 has only C (`2.sw`) and a bench. Lab 16 is a program for lab 15's chip. Labs 17 and 18 build into eduBOS5 and eduSOC themselves (`PLUS_RVC`, `PLUS_ICACHE`); their benches, [`5.sim`](5.sim/README.md)'s `rvc` and `icache`, run in CI.

## Simulation

Every bench runs on JanusHDL, the primary simulator (4-state, X propagation), and on Verilator, the backup; the eduSOC bench runs on Verilator by default, for speed. Icarus is there for learning. The eduSOC bench runs the whole SoC with its firmware against device models of the board, and turns its HDMI and speaker pins into PNG and `.wav` files. Its CPU socket takes eduBOS5's RTL, the rv32 ISS, or the firmware compiled for the PC through VProc.

<div align="center">
  <img alt="One bench: swap the CPU, keep the SoC. The CPU socket of the eduSOC bench takes eduBOS5's RTL, the rv32 ISS or native C through VProc (wyvernSemi); PeakRDL generates the CSR; the SoC runs on JanusHDL (primary) or Verilator (backup); out come waves in WaveCrux with its RISC-V decoder, the HDMI screen as PNG and the speaker as .wav" width="100%" src="0.doc/images/simulation.one-bench.png">
</div>

```sh
cd 5.sim
make soc            # the eduSOC bench; soc-iss, soc-native: the other CPUs
make sanity         # after every change; ~50 min
make regression     # before a push; a few hours
```

The benches, the three CPUs, the simulator flags and WaveCrux: [`5.sim`](5.sim/README.md).

**softfpga: an FPGA in the browser.** [softfpga](https://senolgulgonul.github.io/softfpga) (Şenol Gülgönül) needs no install and no board. Paste Verilog and its pin constraints, synthesize, place and route, and the design runs on a virtual Tang Nano 9K or iCEBreaker, with a logic analyzer, UART, VGA and sound. A good first step, before the labs' benches.

<div align="center">
  <img alt="softfpga in the browser: i2s_chord.v open in the editor, with tabs for its .cst and netlist; below, the Sound view plays the design's I2S output as a waveform, at 7813 samples a second" width="70%" src="0.doc/images/softfpga.i2s-chord.png">
</div>

## On the soundmap

[Lab 22](1.labs/22.soundmind/README.md), in progress: how the tools hand over, one to the next, from the PC to eduSOC.

<div align="center">
  <img alt="TinyML for the pure and HW-accelerated CPU. Lab 22, in progress: small networks compose new sevdalinkas and voice them with a real instrument's timbre. On the PC, once: 1, the song library, sevdalinkas as MIDI files read with mido in Python; 2, training, PyTorch, in float; 3, 8-bit integers as in industry, a scale, then a multiply and a shift, with a NumPy model as the reference, bit for bit; 4, weights in C, our own arrays, with emlearn to compare and TFLite Micro: does it fit? On eduSOC, live: 5, software, int8 C on eduBOS5 built with xPack GCC; 6, hardware, the inner loop as a MAC array, registers by PeakRDL or a custom-0 instruction; 7, checked, in JanusHDL and Verilator, lint, LEQ, formal; 8, built and played, Gowin EDA or Yosys, nextpnr and Apicula, new tunes on the synths of labs 8, 15 to 17 and 19. Measured at every step: clocks in software, then in hardware" width="100%" src="0.doc/images/soundmind.teaser.png">
</div>

## Formal

eduBOS5 is proven, not only simulated: riscv-formal checks every instruction against the ISA on both cores. How to run them, the results of every check (simulation, formal, lint, build), and a worked example to learn formal from: [`3.formal`](3.formal/README.md).

## Format, Lint, CDC, LEQ

```sh
S=6.build/hw_build.lint
bash $S/run-format.sh --check        # Verible format; without --check it formats
bash 6.build/sw_build/run-clang-format.sh --check   # clang-format for the C; without --check it formats
bash $S/run-lint.sh                  # tags, verilator, yosys, reset, init, ram, iob, strobe, checkrtl, slang, verible
VIEW=sim bash $S/run-lint.sh         # the simulation view: RVFI and SVA compiled in
bash $S/run-lintcrux.sh --fail-on-new-violations   # LintCrux
bash $S/run-lint.sh checkrtl         # CDC, RDC, reset and clock checks: the checkrtl Yosys plugin
bash $S/run-leq.sh <gold 2.rtl> 2.rtl    # prove a cleanup keeps the logic
python3 $S/check-gowin-ram.py [<1.gowin dir>]  # after a Gowin build: each memory where Yosys puts it, as many block RAMs
bash 6.build/sw_build/run-fw-qa.sh   # firmware QA: clang-format, cppcheck, clang-tidy, the firmware at -Os, -O1, -O2, size
bash qa-kit/hygiene/run-hygiene.sh   # reuse, line endings, local paths, AI credits
make qa                             # the fast tier: hygiene, CI pins, format, firmware QA; one verdict
make qa QA=full                     # the fast tier, then lint (chip and simulation view)
make doctor                         # the tools of these checks against qa-kit/ci/pins.env
```

The lint, format and firmware QA engines are [qa-kit](qa-kit) ([chili-qa-kit](https://github.com/chili-chips/chili-qa-kit)), the same in every Chili.CHIPS repo; the scripts here are eduBOS5's config of it. The firmware QA reports only in CI until its findings are cleared (`FW_GATE_STEPS: none` in `fw-lite.yml`). `make qa` runs the checks of [`qa-checks.py`](qa-checks.py) with qa-kit's tier runner: a log per check and `provenance.txt` in `qa-output/<tier>-<UTC>/`; `python3 qa-kit/tier/qa.py report <folder>` judges a saved run again, STALE once the code changed.

Lint runs every top in `LINT_TOPS` ([`sources.sh`](6.build/hw_build.lint/sources.sh)): eduBOS5 in each configuration (2-state, 3-state, block-RAM register file, RV32M with each multiplier, counters, interrupts, CFU, compressed, ASIC x0) and eduSOC: `eduSOC_top` (as built; with the RGB LCD, the SD bus and I2C at 400 kHz; with the instruction cache) and `eduSOC_fcapz_top` (with on-chip debug), whose pins the `iob` phase checks, as for every lab top (`1.labs`). The `ram` phase checks the memory mapping of AMD 7-series, Gowin GW2A and GateMate (eduSOC: Gowin): LUT RAM up to 64 words deep on Gowin, 256 on AMD, block RAM deeper, whatever the width; `check-gowin-ram.py` then holds Gowin EDA to the same mapping (block RAM, LUT RAM or flops) and to no more block RAMs than Yosys or the memory's size needs, on every finished Gowin build or the one named. The `checkrtl` phase checks clock and reset domain crossings, reset synchronizers and registers that can stay X, and each top against its Gowin timing constraints, with plain-RTL [models](6.build/hw_build.lint/checkrtl_models/README.md) of the Gowin primitives that pass a clock on. LEQ runs the eduBOS5 configurations. LintCrux lints eduBOS5 and each lab top, a project each, the labs also against their pin constraints (`.cst`). Waivers, each with its reason: [`run-lint-waivers.txt`](6.build/hw_build.lint/run-lint-waivers.txt). Format only through `run-format.sh`.

## LiteX Integration

<a href="https://github.com/enjoy-digital/litex"><img align="right" width="22%" alt="LiteX logo" src="0.doc/artwork/LiteX.logo.png"></a>

eduBOS5 as a CPU option of [LiteX](https://github.com/enjoy-digital/litex), Enjoy-Digital's SoC builder: a LiteX SoC, with its cores for SDRAM, Ethernet or PCIe, then runs on eduBOS5. The LiteX BIOS boots on it in `litex_sim`, `--cpu-type edubos5`, and a Tang Nano 20K SoC builds with the open tools; the board test is next. Work in progress ([#11](https://github.com/chili-chips/eduBOS5/issues/11)): [`8.litex`](8.litex/README.md).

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
  <a href="https://senolgulgonul.github.io/softfpga"><img width="18%" alt="softfpga logo" src="0.doc/artwork/softfpga.logo.png"></a>
</div>

<div align="center">
  <a href="https://www.yosyshq.com"><img width="22%" alt="YosysHQ logo" src="0.doc/artwork/YosysHQ.logo.png"></a>
  <a href="https://github.com/MikePopoloski/slang"><img width="20%" alt="slang logo" src="0.doc/artwork/slang.logo.png"></a>
  <a href="https://github.com/YosysHQ/apicula"><img width="10%" alt="Apicula logo" src="0.doc/artwork/Apicula.logo.png"></a>
</div>

<div align="center">
  <a href="https://github.com/chipsalliance/verible"><img width="16%" alt="Verible logo" src="0.doc/artwork/Verible.logo.png"></a>
  <a href="https://www.chipsalliance.org/projects"><img width="11%" alt="Chips Alliance SV Tools logo" src="0.doc/artwork/ChipsAlliance-SV-Tools.logo.png"></a>
  <a href="https://peakrdl.readthedocs.io"><img width="11%" alt="PeakRDL logo" src="0.doc/artwork/PeakRDL.logo.png"></a>
  <a href="https://www.drawio.com"><img width="15%" alt="draw.io logo" src="0.doc/artwork/drawio.logo.png"></a>
  <a href="https://www.freertos.org"><img width="12%" alt="FreeRTOS logo" src="0.doc/artwork/FreeRTOS.logo.png"></a>
  <a href="https://riscv.org"><img width="9%" alt="RISC-V logo" src="0.doc/artwork/RISC-V-logo.svg"></a>
  <a href="https://www.nandtier.com"><img width="14%" alt="NandTier logo" src="0.doc/artwork/NandTier.logo.png"></a>
  <a href="https://github.com/BrunoLevy/learn-fpga/tree/master/FemtoRV"><img width="8%" alt="FemtoRV logo" src="0.doc/artwork/FemtoRV.logo.png"></a>
</div>

<div align="center">
  <a href="https://www.edgeaifoundation.org"><img width="17%" alt="EDGE AI Foundation logo (formerly the tinyML Foundation)" src="0.doc/artwork/EdgeAI.logo.png"></a>
  <a href="https://pytorch.org"><img width="14%" alt="PyTorch logo" src="0.doc/artwork/PyTorch.logo.png"></a>
  <a href="https://github.com/emlearn/emlearn"><img width="11%" alt="emlearn logo" src="0.doc/artwork/emlearn.logo.png"></a>
  <a href="https://numpy.org"><img width="11%" alt="NumPy logo" src="0.doc/artwork/NumPy.logo.png"></a>
  <a href="https://ai.google.dev/edge/litert"><img width="12%" alt="LiteRT logo (formerly TensorFlow Lite)" src="0.doc/artwork/LiteRT.logo.png"></a>
  <a href="https://github.com/mido/mido"><img width="4%" alt="mido logo" src="0.doc/artwork/mido.logo.png"></a>
</div>

<table>
<tr><th><sub>Tool</sub></th><th><sub>Version</sub></th><th><sub>For</sub></th></tr>
<tr><td><sub><a href="https://que.no/janushdl/">JanusHDL</a></sub></td><td><sub>0.42.0</sub></td><td><sub>the primary simulator: every bench but the eduSOC one, 4-state, <code>--xprop merge</code>, <code>--strict</code>; the C/C++ models and VProc through DPI-C (<code>--sv-lib</code>)</sub></td></tr>
<tr><td><sub><a href="https://verilator.org">Verilator</a></sub></td><td><sub>5.055 (master <code>929d7281</code>)</sub></td><td><sub>the backup simulator: every bench (<code>SIMS=verilator</code>), the eduSOC bench's default; lint</sub></td></tr>
<tr><td><sub><a href="https://github.com/steveicarus/iverilog">Icarus Verilog</a> + <a href="https://github.com/zachjs/sv2v">sv2v</a></sub></td><td><sub>14.0 devel, v0.0.13</sub></td><td><sub>for learning and completeness: the core benches, 4-state</sub></td></tr>
<tr><td><sub><a href="https://github.com/YosysHQ/yosys">Yosys</a> + <a href="https://github.com/MikePopoloski/slang">slang</a></sub></td><td><sub>OSS CAD Suite 2026-12-17 (Yosys 0.72+25)</sub></td><td><sub>lint, LEQ, formal</sub></td></tr>
<tr><td><sub><a href="https://github.com/chipsalliance/uhdm2rtlil/tree/main/src/plugins/checkrtl">checkrtl</a> (Yosys plugin)</sub></td><td><sub><code>80c03eb8</code>, built for the Yosys in use</sub></td><td><sub>lint: clock and reset domain crossings, X-prone registers, timing constraints</sub></td></tr>
<tr><td><sub><a href="https://github.com/YosysHQ/sby">SymbiYosys</a>, ABC, Z3, <a href="https://github.com/YosysHQ/riscv-formal">riscv-formal</a></sub></td><td><sub>OSS CAD Suite 2026-12-17, riscv-formal <code>c992aa6</code></sub></td><td><sub>formal</sub></td></tr>
<tr><td><sub><a href="https://github.com/chipsalliance/verible">Verible</a></sub></td><td><sub>v0.0-4302-gc6b29d62</sub></td><td><sub>style lint, format</sub></td></tr>
<tr><td><sub><a href="https://clang.llvm.org/docs/ClangFormat.html">clang-format</a></sub></td><td><sub>21.1.8</sub></td><td><sub>C and C++ format</sub></td></tr>
<tr><td><sub><a href="https://lintcrux.app">LintCrux</a> (Ferrite Engineering) + svlint</sub></td><td><sub>2.0.0, v0.9.5</sub></td><td><sub>four linters, one baseline; its Verilator: the pinned one above</sub></td></tr>
<tr><td><sub><a href="https://cppcheck.sourceforge.io">cppcheck</a>, <a href="https://clang.llvm.org/extra/clang-tidy/">clang-tidy</a></sub></td><td><sub>2.19.0, 21.1.6</sub></td><td><sub>firmware QA (report only until clean)</sub></td></tr>
<tr><td><sub><a href="https://wavecrux.app">WaveCrux</a> (Ferrite Engineering)</sub></td><td><sub>Pro 2.0.0</sub></td><td><sub>the primary waveform viewer: RISC-V decoder, RVFI inspector</sub></td></tr>
<tr><td><sub><a href="https://peakrdl.readthedocs.io">PeakRDL</a></sub></td><td><sub>1.5.0</sub></td><td><sub>eduSOC's CSR from SystemRDL</sub></td></tr>
<tr><td><sub><a href="https://xpack-dev-tools.github.io/riscv-none-elf-gcc-xpack/">xPack RISC-V GCC</a></sub></td><td><sub>15.2.0-1</sub></td><td><sub>eduSOC firmware</sub></td></tr>
<tr><td><sub>Gowin EDA</sub></td><td><sub>1.9.12.04</sub></td><td><sub>labs and eduSOC bitstreams</sub></td></tr>
<tr><td><sub><a href="https://github.com/YosysHQ/yosys">Yosys</a> + <a href="https://github.com/YosysHQ/nextpnr">nextpnr</a> + <a href="https://github.com/YosysHQ/apicula">Apicula</a>, <a href="https://github.com/trabucayre/openFPGALoader">openFPGALoader</a></sub></td><td><sub>OSS CAD Suite 2026-12-17: Yosys 0.72+25, nextpnr 0.11.1-186, Apicula 0.37.dev29; openFPGALoader 1.2.0</sub></td><td><sub>open-source Gowin flow and programming for the labs and eduSOC: work in progress</sub></td></tr>
<tr><td><sub><a href="https://github.com/lcapossio/fpgacapZero">fpgacapZero</a> (fCAPZ)</sub></td><td><sub><code>main</code> at <code>f7ad9bf</code>, after v0.5.2</sub></td><td><sub>on-chip debug in eduSOC (<code>eduSOC_fcapz_top</code>): built and simulated; on the board: planned</sub></td></tr>
<tr><td><sub><a href="https://www.freertos.org">FreeRTOS</a></sub></td><td><sub>Kernel V11.3.3 (pinned: <code>4.sw/freertos</code>, commit <code>89592801dd8b</code>)</sub></td><td><sub>the RTOS of TetriSaraj in <a href="1.labs/09.TetriSaraj-RTOS/README.md">lab 9</a>: work in progress</sub></td></tr>
<tr><td colspan="3"><sub><b>TinyML</b> (<a href="https://www.edgeaifoundation.org">EDGE AI Foundation</a>, formerly the tinyML Foundation; <a href="https://tinyml.seas.harvard.edu">Harvard's TinyMLx</a>): small networks on eduSOC in <a href="1.labs/22.soundmind/README.md">lab 22</a>: work in progress (<a href="1.labs/22.soundmind/README.md#plan">plan</a>)</sub>
<table>
<tr><td><sub><a href="https://pytorch.org">PyTorch</a> (CPU)</sub></td><td><sub>2.16.0</sub></td><td><sub>training on the PC, in float</sub></td></tr>
<tr><td><sub><a href="https://github.com/emlearn/emlearn">emlearn</a></sub></td><td><sub>0.23.2</sub></td><td><sub>a small C inference library, compared with our own int8 C</sub></td></tr>
<tr><td><sub><a href="https://github.com/tensorflow/tflite-micro">TFLite Micro</a> (<a href="https://ai.google.dev/edge/litert">LiteRT</a> for Microcontrollers)</sub></td><td><sub><code>main</code> at <code>0afb6241</code></sub></td><td><sub>the industry's int8 runtime: does it fit eduSOC's 32 KB IMEM?</sub></td></tr>
<tr><td><sub><a href="https://numpy.org">NumPy</a></sub></td><td><sub>2.3.5</sub></td><td><sub>the int8 reference model, equal to the C bit for bit</sub></td></tr>
<tr><td><sub><a href="https://github.com/mido/mido">mido</a></sub></td><td><sub>1.3.3</sub></td><td><sub>reads the sevdalinka MIDI library to train on</sub></td></tr>
</table>
</td></tr>
</table>

# Community Outreach

### IEEE paper

**Spotlight:** [IEEE Xplore paper](https://ieeexplore.ieee.org/document/11183711), "eduBOS5: A Case Study in Structured SystemVerilog and PPA Optimization for Resource-Constrained RISC-V FPGA Cores", T. Ibrahimović, N. Osmić, at [Austrochip 2025, the 33rd Austrian Workshop on Microelectronics](https://iic.jku.at/austrochip/), Linz, September 24-25, 2025, pp. 57-60

<p align="center">
  <a href="https://ieeexplore.ieee.org/document/11183711"><img alt="IEEE Xplore: eduBOS5: A Case Study in Structured SystemVerilog and PPA Optimization for Resource-Constrained RISC-V FPGA Cores; Austrochip 2025, 33rd Austrian Workshop on Microelectronics, September 24-25, 2025, Linz, Austria" width="60%" src="0.doc/images/austrochip-2025.ieee-xplore.png"></a>
</p>

The paper is on the eduBOS5 core: how its SystemVerilog is structured, and how it was tuned for PPA (power, performance, area) on small FPGAs. The core in depth: [eduBOS5 README](2.rtl/2.eduBOS5/README.md).

### Maker Faire Sarajevo

We bring FPGAs, RISC-V and these labs to [Maker Faire Sarajevo](https://sarajevo.makerfaire.com): a stand where visitors try the boards, and a talk, *Računar baš po mojoj mjeri* (A computer made exactly per my measures): RISC-V, FPGA, Verilog, C. Our maker entries: [68](https://sarajevo.makerfaire.com/maker/entry/68/), [143](https://sarajevo.makerfaire.com/maker/entry/143/), [230](https://sarajevo.makerfaire.com/maker/entry/230/).

<div align="center">
  <img width="38%" alt="The Chili.CHIPS stand at Maker Faire Sarajevo" src="0.doc/images/MakerFaire-Sarajevo.2.web.jpg">
  <img width="34%" alt="Tang Nano boards, speakers and flyers on the stand" src="0.doc/images/MakerFaire-Sarajevo.1.png">
</div>

<div align="center">
  <img width="56%" alt="The talk on the main stage of Maker Faire Sarajevo" src="0.doc/images/MakerFaire-Sarajevo.3.png">
  <img width="33%" alt="The eduSOC block diagram on the main stage of Maker Faire Sarajevo" src="0.doc/images/MakerFaire-Sarajevo.4.jpg">
</div>

### ETFPGA Student Club

ETFPGA is the FPGA student club at the [Faculty of Electrical Engineering, University of Sarajevo](https://www.etf.unsa.ba). Its motto: '*Sklopi svoj hardver*' (We ourselves build our hardware); its banner: open-source, open-hardware, open mind. The members meet in the faculty's lab and build with FPGAs, RISC-V and the eduBOS5 labs.

<div align="center">
  <img width="60%" alt="The ETFPGA student club at UNSA-ETF: the members with the club's banner, and two lab sessions" src="0.doc/images/ETFPGA.jpg">
</div>

### FPGA Ignite Summer School 2024

eduBOS5 as a poster and a talk: *eduBOS5: RISC-V uController Dev Experience. From Combo to Pipelined, optimising PPA metrics for FPGA*: the 2- and 3-state cores, the options, the simulation flows, and the performance and area against PicoRV32 and others.

<div align="center">
  <img width="73%" alt="The eduBOS5 poster presented at the FPGA Ignite Summer School 2024" src="0.doc/images/FPGA-Ignite-Summer-School-2024.jpg">
</div>

### Our involvement: feedback, ideas, testing, ...

**Contributions upstream** from this project: issues, ideas, offers and test cases, open and closed. Thanks to the maintainers who attended to them.

<table>
<tr><th><sub>Tool</sub></th><th><sub>Contribution</sub></th><th><sub>What</sub></th><th><sub>State</sub></th></tr>
<tr><td><sub>Verilator</sub></td><td><sub><a href="https://github.com/verilator/verilator/issues/9589">verilator#9589</a></sub></td><td><sub><code>$dumpoff</code>/<code>$dumpon</code> ignored: lab wave files hold the whole run (<a href="https://github.com/chili-chips/eduBOS5/issues/8">#8</a>)</sub></td><td><sub>closed (fixed in master <code>929d7281</code>: the wall-clock FST 800 MB to 53 KB)</sub></td></tr>
<tr><td><sub>Verilator</sub></td><td><sub><a href="https://github.com/verilator/verilator/issues/9633">verilator#9633</a></sub></td><td><sub><code>int'()</code> cast inside a delay control: internal error "Unexpected Call" (lab 7 bench works around it)</sub></td><td><sub>fixed upstream (<code>ae4ea92</code>), not yet in our build</sub></td></tr>
<tr><td><sub>Verilator</sub></td><td><sub><a href="https://github.com/verilator/verilator/issues/9693">verilator#9693</a></sub></td><td><sub>a 1-bit <code>force</code> RHS read as an 8-byte <code>QData</code>: UBSan misaligned load (<a href="https://github.com/chili-chips/eduBOS5/issues/49">#49</a>)</sub></td><td><sub>fixed upstream (<code>618746bd</code>), not yet in our build</sub></td></tr>
<tr><td><sub>Verilator</sub></td><td><sub><a href="https://github.com/verilator/verilator/issues/9700">verilator#9700</a></sub></td><td><sub>feature request: <code>no_inline</code> for tasks that use their module's variables, and <code>no_inline -task</code> in control files: a bench <code>initial</code> of 120 tasks is one 53,666-line coroutine (<a href="https://github.com/chili-chips/eduBOS5/issues/50">#50</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>Verilator</sub></td><td><sub><a href="https://github.com/verilator/verilator/issues/9718">verilator#9718</a></sub></td><td><sub>the trace misses writes through a <code>ref</code> argument of a <code>no_inline_task</code>: a UART line with 15 changes is traced with 1 (<a href="https://github.com/chili-chips/eduBOS5/issues/58">#58</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/9">#9</a></sub></td><td><sub><code>%02d</code> pads with blanks, not zeros (the wall clock printed <code> 0: 0: 0</code>)</sub></td><td><sub>closed: JanusHDL follows IEEE 1800 21.2.1.2 (Questa pads with blanks too); the bench prints each digit with <code>%0d</code> (cd94aaf); JanusHDL will flag <code>%0Nd</code> under <code>--portability</code></sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/10">#10</a></sub></td><td><sub>the long lab benches (HDMI, fake frame buffer, wall clock) run 15 to 30 times slower than on Verilator: 23-26 min against 0.75-1.7 min</sub></td><td><sub>closed: 0.42.0, within 1.3 to 3.3 times Verilator</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/23">#23</a></sub></td><td><sub><code>--portability</code> counted a clock's value after <code>$finish</code>: every bench that stops on a clock edge was "not portable"</sub></td><td><sub>fixed in 0.38.0</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/32">#32</a></sub></td><td><sub><code>disable</code> of a named block from another process has no effect: the block runs to its end (found in a HyperRAM device model)</sub></td><td><sub>closed (fixed in 0.41.0)</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/33">#33</a></sub></td><td><sub>large 2-state memories take about 10 times the RAM of Verilator or Icarus: 32 MB of <code>bit</code> costs 376 MB (a 32 MB HyperRAM model)</sub></td><td><sub>open: 0.41.0 cuts it to 74 MB; the paged form is still slow</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/35">#35</a></sub></td><td><sub>an element of a packed array of a signed type reads as unsigned (lab 19 <code>tb_opl3_chip</code>)</sub></td><td><sub>closed (fixed in 0.42.0)</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/25">#25</a></sub></td><td><sub>an assignment pattern passed to a task's dynamic-array argument: not supported at run time (stops eduSOC's <code>hspi</code> test)</sub></td><td><sub>closed (fixed in 0.39.0)</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/26">#26</a></sub></td><td><sub><code>$past</code> not supported at run time, in procedures or assertions</sub></td><td><sub>closed (fixed in 0.39.0)</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/27">#27</a></sub></td><td><sub><code>$dumpvars</code> misses an instance named from inside a generate block</sub></td><td><sub>closed (fixed in 0.39.0)</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/28">#28</a></sub></td><td><sub>no method call on a <code>string</code> parameter: <code>S.len()</code> read as a hierarchical name</sub></td><td><sub>closed (fixed in 0.39.0)</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/29">#29</a></sub></td><td><sub>feature request: dump a packed struct's members to FST</sub></td><td><sub>open: recorded (0.41.0: still)</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/30">#30</a></sub></td><td><sub><code>++i</code> as a generate <code>for</code> step is a syntax error (lab 19's <code>opl3_fpga</code> <code>leds.sv</code>; legal, IEEE 1800-2023 27.4)</sub></td><td><sub>closed (fixed in 0.40.0)</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/31">#31</a></sub></td><td><sub>0.39.0: a delay in a task runs in the caller's timescale, not the declaring module's (another project's top bench, kept off JanusHDL in its CI)</sub></td><td><sub>closed (fixed in 0.41.0)</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/37">#37</a></sub></td><td><sub>speed: the eduSOC bench runs about 230x slower than Verilator (lab 19 part 8); part 9 can't reach its first console line in an hour</sub></td><td><sub>closed: 0.42.0, part 9 passes in 1.5 min</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/38">#38</a></sub></td><td><sub>an array of instances drives interface members with one instance's output, not one bit per instance (SDRAM pins read AUTO REFRESH)</sub></td><td><sub>closed (fixed in 0.41.0)</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/43">#43</a></sub></td><td><sub>lab 19 part 2 differs from Verilator and Nuked-OPL3 from the first note (93 of 98 samples, 0.40.0 and 0.41.0)</sub></td><td><sub>closed: our power-up X, not JanusHDL (lab 19 fix)</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/47">#47</a></sub></td><td><sub>an unsized <code>'1</code> on a port connection comes in 1 bit wide (lab 20 parts 4 and 6, <code>spr_soc</code>: STATUS clear; part 6 also BLT_CTRL.start)</sub></td><td><sub>closed (fixed in 0.42.0)</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/52">#52</a></sub></td><td><sub>ask: <code>--portability</code> with <code>--sv-lib</code>, for the benches with DPI-C reference models (labs 8, 9, 14 to 21)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/53">#53</a></sub></td><td><sub><code>--portability</code> reports a <code>join_none</code> child reading its parent's variables as a race (<code>sd_card_model</code>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/54">#54</a></sub></td><td><sub>two <code>--order-seed</code> orders run declaration initializers after the procedures, so <code>--portability</code> reports a fixed order as order dependent (clock models)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/55">#55</a></sub></td><td><sub>a task with queue arguments: internal error on its second call, fixed in their development version (lab 11 <code>tb_i2c_master</code>; its <code>sim</code> job in JanusHDL is marked known until the fix ships)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>JanusHDL</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/57">#57</a></sub></td><td><sub>speed: <code>push_back</code> on an element of an array of queues costs O(n) a call (lab 18 part 4 <code>effects_model</code>: the full run takes hours, Verilator 5 s)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>udcalar</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/issues/51">#51</a></sub></td><td><sub>ask: a CC-BY or CC0 licence for its ud SoundFont, for lab 22's ud voice</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>opl3_fpga</sub></td><td><sub><a href="https://github.com/gtaylormb/opl3_fpga/issues/56">gtaylormb/opl3_fpga#56</a></sub></td><td><sub>key-on clears the phase but adds no step that sample: every note one step behind Nuked-OPL3 (lab 19 part 3: 197,909 to 54,680 mismatches)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>opl3_fpga</sub></td><td><sub><a href="https://github.com/gtaylormb/opl3_fpga/issues/57">gtaylormb/opl3_fpga#57</a></sub></td><td><sub>OPL2 mode (NEW = 0) 6 dB too loud: C added into the left (lab 19 part 2)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>opl3_fpga</sub></td><td><sub><a href="https://github.com/gtaylormb/opl3_fpga/issues/58">gtaylormb/opl3_fpga#58</a></sub></td><td><sub>register 04 with bit 7 set also changes the timer start and mask bits (lab 19 part 2)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>opl3_fpga</sub></td><td><sub><a href="https://github.com/gtaylormb/opl3_fpga/issues/59">gtaylormb/opl3_fpga#59</a></sub></td><td><sub>envelope: <code>EG_INC_STEP</code> reads Nuked's <code>eg_incstep</code> with both indices reversed, rates 48 and up (lab 19 part 5)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>opl3_fpga</sub></td><td><sub><a href="https://github.com/gtaylormb/opl3_fpga/issues/60">gtaylormb/opl3_fpga#60</a></sub></td><td><sub>tremolo: the LFO steps a sample early, a new DAM applies mid-sample (lab 19 part 5; with #59: 350,428 to 0 envelope mismatches)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>opl3_fpga</sub></td><td><sub><a href="https://github.com/gtaylormb/opl3_fpga/issues/61">gtaylormb/opl3_fpga#61</a></sub></td><td><sub>rhythm: the noise LFSR steps once a sample; Nuked steps it every slot (lab 19 part 6)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>opl3_fpga</sub></td><td><sub><a href="https://github.com/gtaylormb/opl3_fpga/issues/62">gtaylormb/opl3_fpga#62</a></sub></td><td><sub>rhythm: a drum ignores its channel's own key (lab 19 part 6)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>opl3_fpga</sub></td><td><sub><a href="https://github.com/gtaylormb/opl3_fpga/issues/63">gtaylormb/opl3_fpga#63</a></sub></td><td><sub>rhythm: the cymbal's phase bits are also kept outside rhythm mode (lab 19 part 6)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>opl3_fpga</sub></td><td><sub><a href="https://github.com/gtaylormb/opl3_fpga/issues/64">gtaylormb/opl3_fpga#64</a></sub></td><td><sub>OPL2 waveforms masked on every read, not at the E0 write (lab 19 part 6)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>opl3_fpga</sub></td><td><sub><a href="https://github.com/gtaylormb/opl3_fpga/issues/65">gtaylormb/opl3_fpga#65</a></sub></td><td><sub>outputs: left = A + C, right = B + D, one clamp; a Sound Blaster plays A and B (lab 19 part 7)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>opl3_fpga</sub></td><td><sub><a href="https://github.com/gtaylormb/opl3_fpga/issues/66">gtaylormb/opl3_fpga#66</a></sub></td><td><sub>mix: the chip's delay, B and D after slot 14, A and C after slot 32 (lab 19 part 7)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>opl3_fpga</sub></td><td><sub><a href="https://github.com/gtaylormb/opl3_fpga/issues/67">gtaylormb/opl3_fpga#67</a></sub></td><td><sub>key and NTS read every slot; Nuked takes them at the register write (lab 19 part 7; with #61-#66: 0 samples differ from Nuked)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>FemtoRV</sub></td><td><sub><a href="https://github.com/BrunoLevy/learn-fpga/issues/186">learn-fpga#186</a></sub></td><td><sub>ideas: an option that trades CPI for Fmax, as our <code>PLUS_3STG=1</code> (electron closes at 72.5 MHz, eduSOC needs 108), and FreeRTOS support under a parameter, as our <code>PLUS_IRQ=1</code>; lab 8 offered as their work area (<a href="https://github.com/chili-chips/eduBOS5/issues/59">#59</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>opl3-tang20k</sub></td><td><sub><a href="https://github.com/carlosbravoa/opl3-tang20k/issues/1">carlosbravoa/opl3-tang20k#1</a></sub></td><td><sub>request: real-YMF262 captures (serial DAC stream + register writes), free license, for simulation benches</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>fpgacapZero</sub></td><td><sub><a href="https://github.com/lcapossio/fpgacapZero/issues/107">lcapossio/fpgacapZero#107</a></sub></td><td><sub>request: ELA start-up state from a reset, not initial values (11 registers our <code>init</code> lint waives)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>Icarus Verilog</sub></td><td><sub><a href="https://github.com/steveicarus/iverilog/issues/1820">iverilog#1820</a></sub></td><td><sub><code>unique if</code>, <code>unique0 if</code>, <code>priority if</code>: syntax error (<a href="https://github.com/chili-chips/eduBOS5/issues/15">#15</a>)</sub></td><td><sub>fixed upstream (PR <a href="https://github.com/steveicarus/iverilog/pull/2162">#2162</a>), not yet in our build</sub></td></tr>
<tr><td><sub>Icarus Verilog</sub></td><td><sub><a href="https://github.com/steveicarus/iverilog/issues/2083">iverilog#2083</a></sub></td><td><sub>associative array of dynamic arrays (a page-sparse memory model): not supported (<a href="https://github.com/chili-chips/eduBOS5/issues/34">#34</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>Icarus Verilog</sub></td><td><sub><a href="https://github.com/steveicarus/iverilog/issues/2178">iverilog#2178</a>, <a href="https://github.com/steveicarus/iverilog/issues/521">#521</a></sub></td><td><sub>variable outer index on a 2-D packed array as an l-value: not supported since 2021 (#521); #2178 adds the abort in <code>elab_lval.cc</code> (<a href="https://github.com/chili-chips/eduBOS5/issues/56">#56</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>Icarus Verilog</sub></td><td><sub><a href="https://github.com/steveicarus/iverilog/issues/2243">iverilog#2243</a></sub></td><td><sub>whole-array copy from an unpacked array parameter (<code>glyph_mem = font_pkg::FONT</code>): "Unable to bind variable" (<a href="https://github.com/chili-chips/eduBOS5/issues/61">#61</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>EBMC</sub></td><td><sub><a href="https://github.com/diffblue/hw-cbmc/issues/2341">hw-cbmc#2341</a></sub></td><td><sub>6.2 rejects a 1-bit enum</sub></td><td><sub>fixed</sub></td></tr>
<tr><td><sub>EBMC</sub></td><td><sub><a href="https://github.com/diffblue/hw-cbmc/issues/2662">hw-cbmc#2662</a></sub></td><td><sub>6.3: a function imported with <code>import p::*;</code> is unknown (<a href="https://github.com/chili-chips/eduBOS5/issues/16">#16</a>)</sub></td><td><sub>closed (fixed in PR <a href="https://github.com/diffblue/hw-cbmc/pull/2691">#2691</a>, after 6.3)</sub></td></tr>
<tr><td><sub>EBMC</sub></td><td><sub><a href="https://github.com/diffblue/hw-cbmc/issues/2854">hw-cbmc#2854</a></sub></td><td><sub>an assignment pattern with a <code>default:</code> key is a syntax error; 4 in <code>edubos5.sv</code>, so EBMC cannot read the core (<a href="https://github.com/chili-chips/eduBOS5/issues/48">#48</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>Yosys</sub></td><td><sub><a href="https://github.com/YosysHQ/yosys/issues/6630">yosys#6630</a></sub></td><td><sub>Gowin: <code>GW_JTAG</code> has no declaration (<a href="https://github.com/chili-chips/eduBOS5/issues/17">#17</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>Yosys</sub></td><td><sub><a href="https://github.com/YosysHQ/yosys/issues/6565">yosys#6565</a></sub></td><td><sub>proposal: a native CDC check pass</sub></td><td><sub>closed</sub></td></tr>
<tr><td><sub>Yosys</sub></td><td><sub><a href="https://github.com/YosysHQ/yosys/issues/6660">yosys#6660</a></sub></td><td><sub><code>synth_gowin</code>: carry chains in series, 35 logic levels where Gowin needs 8; the wall clock at 80.4 of 108 MHz (<a href="https://github.com/chili-chips/eduBOS5/issues/22">#22</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>Yosys</sub></td><td><sub><a href="https://github.com/YosysHQ/yosys/issues/6696">yosys#6696</a></sub></td><td><sub><code>synth_gowin</code>: BSRAM and multiplier registers left in the fabric, 625 flops where Gowin needs 355 in lab 20 part 2 (<a href="https://github.com/chili-chips/eduBOS5/issues/39">#39</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>Yosys</sub></td><td><sub><a href="https://github.com/YosysHQ/yosys/issues/6698">yosys#6698</a></sub></td><td><sub><code>synth_gowin</code>: a compare against a constant becomes an ALU carry chain, 52 ALUs where Gowin uses 0; 44 in lab 17 (<a href="https://github.com/chili-chips/eduBOS5/issues/40">#40</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>Yosys</sub></td><td><sub><a href="https://github.com/YosysHQ/yosys/issues/6699">yosys#6699</a></sub></td><td><sub><code>synth_gowin</code>: a 32×16 multiply as 2 <code>MULT18X18</code> plus 30 ALUs where Gowin uses one <code>MULTALU36X18</code>; lab 17 (<a href="https://github.com/chili-chips/eduBOS5/issues/41">#41</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>Yosys</sub></td><td><sub><a href="https://github.com/YosysHQ/yosys/issues/6700">yosys#6700</a></sub></td><td><sub><code>read_slang</code>: a ROM filled in an <code>initial</code> loop from a function with a <code>case</code> gets the <code>default</code> in every word (all zeros); lab 18 (<a href="https://github.com/chili-chips/eduBOS5/issues/42">#42</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>Yosys</sub></td><td><sub><a href="https://github.com/YosysHQ/yosys/issues/6709">yosys#6709</a></sub></td><td><sub><code>equiv_make</code>: two <code>$mem_v2</code> with one MEMID, assert <code>memids_pool</code>; lab 19 part 2 LEQ, run-leq.sh names the memories (<a href="https://github.com/chili-chips/eduBOS5/issues/45">#45</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>Yosys</sub></td><td><sub><a href="https://github.com/YosysHQ/yosys/issues/6687">yosys#6687</a></sub></td><td><sub><code>synth_gowin</code>: a true dual-port RAM with two write ports maps to flops (Yosys keeps the old data for a read beside the other port's write); eduSOC DMEM maps with <code>(* no_rw_check *)</code></sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>Yosys</sub></td><td><sub><a href="https://github.com/YosysHQ/yosys/issues/6710">yosys#6710</a></sub></td><td><sub><code>read_slang</code>: a <code>defparam</code> string becomes bits, so <code>gowin_pack</code> misreads rPLL <code>FCLKIN</code>; first <a href="https://github.com/YosysHQ/apicula/issues/710">apicula#710</a>, closed there (<a href="https://github.com/chili-chips/eduBOS5/issues/13">#13</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>nextpnr</sub></td><td><sub><a href="https://github.com/YosysHQ/nextpnr/issues/1988">nextpnr#1988</a></sub></td><td><sub>Gowin: the pin pair form <code>IO_LOC "x_p[n]" P,N</code> leaves a bus bit's N side unconstrained (<a href="https://github.com/chili-chips/eduBOS5/issues/14">#14</a>)</sub></td><td><sub>closed (fixed in OSS CAD Suite 2026-12-17; workaround dropped)</sub></td></tr>
<tr><td><sub>nextpnr</sub></td><td><sub><a href="https://github.com/YosysHQ/nextpnr/issues/1989">nextpnr#1989</a></sub></td><td><sub>Gowin: <code>--placer sa</code> segfaults at its first iteration, even on a 6-line blinker (<a href="https://github.com/chili-chips/eduBOS5/issues/21">#21</a>)</sub></td><td><sub>closed (fixed in OSS CAD Suite 2026-12-17)</sub></td></tr>
<tr><td><sub>nextpnr</sub></td><td><sub><a href="https://github.com/YosysHQ/nextpnr/issues/1864">nextpnr#1864</a></sub></td><td><sub>Gowin: a flop's asynchronous clear timed as data; the wall clock's worst path starts at its reset; our case added (<a href="https://github.com/chili-chips/eduBOS5/issues/24">#24</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>nextpnr</sub></td><td><sub><a href="https://github.com/YosysHQ/nextpnr/issues/1863">nextpnr#1863</a></sub></td><td><sub>Gowin: PLL and CLKDIV clocks not derived; our HDMI case added (<a href="https://github.com/chili-chips/eduBOS5/issues/12">#12</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>nextpnr</sub></td><td><sub><a href="https://github.com/YosysHQ/nextpnr/issues/1910">nextpnr#1910</a></sub></td><td><sub>no <code>set_multicycle_path</code> on any family (ours, filed for GateMate); our Gowin case added: the two-clock paths of the 3-state core of then (<a href="https://github.com/chili-chips/eduBOS5/issues/60">#60</a>); the core has none now</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>OSS CAD Suite</sub></td><td><sub><a href="https://github.com/YosysHQ/oss-cad-suite-build/issues/228">oss-cad-suite-build#228</a></sub></td><td><sub>ship the checkrtl plugin (CDC/RDC checks) (<a href="https://github.com/chili-chips/eduBOS5/issues/18">#18</a>)</sub></td><td><sub>open; PR <a href="https://github.com/YosysHQ/oss-cad-suite-build/pull/229">#229</a></sub></td></tr>
<tr><td><sub>checkrtl</sub></td><td><sub><a href="https://github.com/chipsalliance/uhdm2rtlil/issues/1916">uhdm2rtlil#1916</a>, <a href="https://github.com/chipsalliance/uhdm2rtlil/issues/1923">#1923</a></sub></td><td><sub>data flops counted as unreset control</sub></td><td><sub>fixed in <code>e5d9d06f</code></sub></td></tr>
<tr><td><sub>checkrtl</sub></td><td><sub><a href="https://github.com/chipsalliance/uhdm2rtlil/issues/1952">uhdm2rtlil#1952</a></sub></td><td><sub>check that timing exceptions are valid</sub></td><td><sub>done in <code>e5d9d06f</code></sub></td></tr>
<tr><td><sub>checkrtl</sub></td><td><sub><a href="https://github.com/chipsalliance/uhdm2rtlil/issues/2236">uhdm2rtlil#2236</a></sub></td><td><sub>rule <code>rstsync</code> takes the mux of two PLL outputs as asynchronous to them (openPCIE <code>init_ctrl</code>; after <a href="https://github.com/chipsalliance/uhdm2rtlil/issues/2001">#2001</a>, fixed in <code>e5d9d06f</code>)</sub></td><td><sub>fixed in <code>eb697cc5</code> (openPCIE waiver removed)</sub></td></tr>
<tr><td><sub>checkrtl</sub></td><td><sub><a href="https://github.com/chipsalliance/uhdm2rtlil/issues/2260">uhdm2rtlil#2260</a></sub></td><td><sub>rule <code>rstsync</code> drops a reset crossing between two unrelated primary clocks unless <code>set_clock_groups</code> declares them (after #2236; openCologne-PCIE <code>clk_brd</code> vs <code>pclk</code>)</sub></td><td><sub>fixed in <code>80c03eb8</code>, our CI pin</sub></td></tr>
<tr><td><sub>LintCrux</sub></td><td><sub><a href="https://github.com/Ferrite-Engineering/lintcrux/issues/22">lintcrux#22</a>, <a href="https://github.com/Ferrite-Engineering/lintcrux/issues/23">#23</a></sub></td><td><sub>a parse failure ended "clean"; top-level parameters for every engine</sub></td><td><sub>fixed</sub></td></tr>
<tr><td><sub>LintCrux</sub></td><td><sub><a href="https://github.com/Ferrite-Engineering/lintcrux/issues/58">lintcrux#58</a></sub></td><td><sub>a rule for flops with no reset that lock at X (<a href="https://github.com/chili-chips/eduBOS5/issues/19">#19</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>LintCrux</sub></td><td><sub><a href="https://github.com/Ferrite-Engineering/lintcrux/issues/72">lintcrux#72</a></sub></td><td><sub>a rule that ticks, strobes and clock enables come from a flop (<a href="https://github.com/chili-chips/eduBOS5/issues/44">#44</a>)</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>LintCrux</sub></td><td><sub><a href="https://github.com/Ferrite-Engineering/lintcrux/issues/71">lintcrux#71</a></sub></td><td><sub>a rule against initial values in RTL (ports, variables, <code>initial</code>); ours: the <code>init</code> lint phase</sub></td><td><sub>open</sub></td></tr>
<tr><td><sub>WaveCrux</sub></td><td><sub><a href="https://github.com/Ferrite-Engineering/wavecrux/issues/117">wavecrux#117</a></sub></td><td><sub>list the signals still X after reset</sub></td><td><sub>done</sub></td></tr>
<tr><td><sub>WaveCrux</sub></td><td><sub><a href="https://github.com/Ferrite-Engineering/wavecrux/issues/124">wavecrux#124</a></sub></td><td><sub>offer: HDMI frames and I2S sound from a simulation (<a href="https://github.com/chili-chips/eduBOS5/issues/20">#20</a>)</sub></td><td><sub>answered: raster, I2S and sound planned after WaveCrux's January 2027 release; our FSTs as fixtures</sub></td></tr>
<tr><td><sub>NetCrux</sub></td><td><sub><a href="https://github.com/Ferrite-Engineering/netcrux/issues/24">netcrux#24</a>, <a href="https://github.com/Ferrite-Engineering/netcrux/issues/25">#25</a>, <a href="https://github.com/Ferrite-Engineering/netcrux/issues/26">#26</a></sub></td><td><sub>package imports, layout of the core, headless PNG/SVG</sub></td><td><sub>fixed</sub></td></tr>
<tr><td><sub>SimCrux</sub></td><td><sub><a href="https://github.com/Ferrite-Engineering/simcrux/issues/17">simcrux#17</a>, <a href="https://github.com/Ferrite-Engineering/simcrux/issues/19">#19</a></sub></td><td><sub>lost counterexamples; riscv-formal results</sub></td><td><sub>fixed</sub></td></tr>
</table>

### In the news

- [Prvi bosanski RISC-V procesor](https://www.chili-chips.xyz/news/prvi-bosanski-risc-v-procesor/) (the first Bosnian RISC-V processor)
- [fCAPZ on Gowin, open tools only](https://lnkd.in/p/gZCkcmWd): Gowin from RTL to waveform, open tools only; fCAPZ is an FPGA-agnostic on-chip debugger.
- [A RISC-V CPU from scratch, debugged from a web browser](https://lnkd.in/p/guAPAAXT): the path the [CPU123 labs](#cpu123) walk.

Posts' sampler, looking back:

<table>
<tr><th><sub>Date</sub></th><th><sub>Topics</sub></th></tr>
<tr><td><sub>2026-12-28</sub></td><td><sub><a href="https://lnkd.in/p/gigrf2pg">FemtoRV joins eduSOC as a CPU swap-in, on YosysHQ's post: Bruno Levy at YUG, from blinker to RISC-V</a></sub></td></tr>
<tr><td><sub>2026-12-27</sub></td><td><sub><a href="https://lnkd.in/p/gWWUqPeY">Lab 22 MAC array, on Revuri Usha Kiran's post: AI inference on FPGAs at the edge</a></sub></td></tr>
<tr><td><sub>2026-12-24</sub></td><td><sub><a href="https://lnkd.in/p/gw3nSGaA">softfpga, on Şenol Gülgönül's post: an FPGA emulator in the browser, for students without a board</a></sub></td></tr>
<tr><td><sub>2026-12-24</sub></td><td><sub><a href="https://lnkd.in/p/g_5GH5BB">eduBOS5 labs, on Abdul Mohsin's post: a 12-week FPGA study plan; from blinkers to an ML sevdah soundtrack</a></sub></td></tr>
<tr><td><sub>2026-12-14</sub></td><td><sub><a href="https://lnkd.in/p/gzc99aHr">TetriSaraj, on Dilshan Jayakody's post: Tetris on an FPGA with no CPU, all in logic</a></sub></td></tr>
<tr><td><sub>2025-02-22</sub></td><td><sub><a href="https://lnkd.in/p/gfA-PDVW">open source, FPGA</a></sub></td></tr>
<tr><td><sub>2024-10-16</sub></td><td><sub><a href="https://lnkd.in/p/gmPtFQf4">TetriSaraj, GateMate, open source</a></sub></td></tr>
<tr><td><sub>2024-08-06</sub></td><td><sub><a href="https://lnkd.in/p/gYxCatup">FPGA, RISC-V, eduBOS5</a></sub></td></tr>
<tr><td><sub>2024-08-01</sub></td><td><sub><a href="https://lnkd.in/p/g_XGWTQ5">a student's post: RISC-V, FPGA, algorithms</a></sub></td></tr>
<tr><td><sub>2023-08-17</sub></td><td><sub><a href="https://lnkd.in/p/gBxTCCTF">education, FPGA, SoC</a></sub></td></tr>
<tr><td><sub>2023-08-05</sub></td><td><sub><a href="https://lnkd.in/p/g3Kwhz_F">FPGA, HLS, RTL</a></sub></td></tr>
<tr><td><sub>2023-06-19</sub></td><td><sub><a href="https://lnkd.in/p/ggidk2MG">FPGA, ASIC, open source</a></sub></td></tr>
<tr><td><sub>2023-06-05</sub></td><td><sub><a href="https://lnkd.in/p/gVuj64wF">education, FPGA, RISC-V</a></sub></td></tr>
<tr><td><sub>2023-06-03</sub></td><td><sub><a href="https://lnkd.in/p/gAiyZ8m2">FPGA, RISC-V, SoC</a></sub></td></tr>
<tr><td><sub>2023-05-31</sub></td><td><sub><a href="https://lnkd.in/p/gX-Pbq5B">FPGA, FOSS, Yosys</a></sub></td></tr>
<tr><td><sub>2023-04-19</sub></td><td><sub><a href="https://lnkd.in/p/gTjUXcsy">education, FPGA, Tang Nano 9K</a></sub></td></tr>
<tr><td><sub>2023-01-02</sub></td><td><sub><a href="https://lnkd.in/p/gENgfg4w">RISC-V, FPGA, ASIC</a></sub></td></tr>
<tr><td><sub>2022-12-30</sub></td><td><sub><a href="https://lnkd.in/p/gc7tgarn">education, Gowin, FPGA</a></sub></td></tr>
<tr><td><sub>2022-12-16</sub></td><td><sub><a href="https://lnkd.in/p/g3sw5CUr">RISC-V, FPGA, Gowin</a></sub></td></tr>
<tr><td><sub>2022-12-09</sub></td><td><sub><a href="https://lnkd.in/p/g5iFcR5Z">Gowin, education, FPGA</a></sub></td></tr>
<tr><td><sub>2022-10-11</sub></td><td><sub><a href="https://lnkd.in/p/g-xvkvHP">FPGA, HDMI, video</a></sub></td></tr>
<tr><td><sub>2022-09-02</sub></td><td><sub><a href="https://lnkd.in/p/g6AsyuDA">FPGA, education, RISC-V</a></sub></td></tr>
<tr><td><sub>2022-07-26</sub></td><td><sub><a href="https://lnkd.in/p/g-sBBAZE">chip, FPGA, embedded</a></sub></td></tr>
<tr><td><sub>2022-05-29</sub></td><td><sub><a href="https://lnkd.in/p/gjfXcSUK">maker, FPGA, BiH</a></sub></td></tr>
<tr><td><sub>2022-05-16</sub></td><td><sub><a href="https://lnkd.in/p/gMVGy3T3">Sarajevo Maker Faire</a></sub></td></tr>
</table>

## Acknowledgments

<div align="center">
  <img width="95%" alt="Thank you! Hvala! To everyone who helped eduBOS5~eduSOC~eduML and its labs come to life: those who teach with them, learn with them and try them out, the communities that gave them a stage, the makers of the chips and boards they run on, and the developers of every open-source tool they are made with." src="0.doc/images/acknowledgments.banner.png">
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

[1] [Sipeed Tang Nano 20K wiki](https://wiki.sipeed.com/hardware/en/tang/tang-nano-20k/nano-20k.html): the eduSOC target board (GW2AR-18, 8 MB SDRAM in package, HDMI, 40-pin RGB LCD, microSD, WS2812, I2S amp, BL616 USB-UART/JTAG), with its schematic and pinout. Our board and pinout drawings take their pin data from Sipeed\
[2] [TangNano-20K-example](https://github.com/sipeed/TangNano-20K-example), Sipeed: example designs for the board: LEDs, UART, HDMI, RGB LCD, WS2812, audio, NESTang, Linux on LiteX\
[3] [The FPGA Chronicles: Exploring the Tang Nano 20K](https://hackaday.com/2026/09/28/the-fpga-chronicles-exploring-the-tang-nano-20k/), Hackaday: a friendly first look at the board and its FPGA, with a first design and its pin constraints\
[4] [nand2mario's projects](https://nand2mario.github.io/projects): open-source retro cores for the Tang boards (NESTang, SNESTang, TangCore)\
[5] [RISC-V ISA specifications](https://riscv.org/technical/specifications/): RV32I, M, C, Zicntr\
[6] [riscv-formal](https://github.com/YosysHQ/riscv-formal), YosysHQ: the formal checks of RISC-V cores through RVFI\
[7] [riscv-tests](https://github.com/riscv-software-src/riscv-tests): the ISA tests of CPU123 lab 10\
[8] [NandTier](https://www.nandtier.com) ([GitHub](https://github.com/NandTier/nandtier)): "Gates to Games", a course from one logic gate to an RV32IM SoC with HDMI, SD card and games on the Tang Nano 9K\
[9] [Nandland](https://nandland.com): beginner FPGA tutorials in Verilog and VHDL, the Go Board, and the book *Getting Started with FPGAs*\
[10] [CS2300: Foundations of Computer Systems Design](https://cse.iitm.ac.in/~ayon/courses/CS2300/CS2300.html), IIT Madras: a course on how a computer is built, with its TARA16 lab\
[11] [HaDes-V](https://github.com/tscheipel/HaDes-V), TU Graz: an open course (MIT) in which students build a pipelined RV32 processor in SystemVerilog, stage by stage against golden models, on a Basys3\
[12] [openPCIE](https://github.com/chili-chips/openPCIE): where eduBOS5 grew up; its SoC, co-simulation and ISS timing model of the core\
[13] [openXC7-TetriSaraj](https://github.com/chili-chips/openXC7-TetriSaraj): our Tetris on a RISC-V SoC with HDMI; eduSOC runs it ([lab 8](1.labs/08.TetriSaraj-Bare/README.md))\
[14] [openeye-CamSI](https://github.com/chili-chips/openeye-CamSI): our open-source camera-to-HDMI video pipeline (MIPI CSI-2 sensors in 720p/1080p on Artix-7)\
[15] [WaveCrux](https://wavecrux.app) and [LintCrux](https://lintcrux.app), Ferrite Engineering: waveforms with the RISC-V decoder and RVFI inspector; four linters with one baseline\
[16] [softfpga](https://senolgulgonul.github.io/softfpga): an iCE40 and Gowin FPGA emulator in the browser: Verilog and pin constraints in, synthesis, place and route, then the design runs on a virtual Tang Nano 9K or iCEBreaker, with logic analyzer, UART and VGA views\
[17] [learn-fpga](https://github.com/BrunoLevy/learn-fpga), Bruno Levy: learning FPGA with Yosys, nextpnr and RISC-V, from a blinker to a RISC-V core step by step; home of [FemtoRV](https://github.com/BrunoLevy/learn-fpga/tree/master/FemtoRV), a minimal RV32 core in a few hundred lines\
[18] [icepi-zero-dac-adc](https://github.com/gallicchio/icepi-zero-dac-adc), Jason Gallicchio: a physics-lab FPGA course on an ECP5 board with a 25 MS/s ADC and DAC: waveforms, a lock-in amplifier and network analyzer, an FFT spectrum analyzer, an AM radio, then a RISC-V computer running C and Linux; open tools throughout\
[19] [Verilog Meetup](https://github.com/verilog-meetup): language, microarchitecture and design verification for industry and education: SystemVerilog homework and microarchitecture challenges, FPGA exercises for beginners (graphics and music), Tiny Tapeout templates

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). For AI agents: [AGENTS.md](AGENTS.md).

## License

BSD-3-Clause ([LICENSE](LICENSE), [LICENSES](LICENSES), [REUSE.toml](REUSE.toml); `reuse lint` passes). Third-party files keep their own license, named in their SPDX headers: wyvernSemi's VProc, rv32 ISS and memory model in [`5.sim/0.models/wyvernsemi`](5.sim/0.models/wyvernsemi) (GPL-3.0-or-later, Simon Southwell), fCAPZ in [`2.rtl/1.lib/fpgacapZero`](2.rtl/1.lib/fpgacapZero) (Apache-2.0, bard0 design and BrisbaneSilicon), the u-vga16 font of the screen monitor ([`video_png_font.h`](5.sim/0.models/video_png_font.h), Dmitry Bolkhovityanov), riscv-tests in CPU123 lab 10 (BSD-3-Clause, the Regents of the University of California), Gowin-generated IP in the labs (Gowin Semiconductor), the tool logos (their owners).

---
## GenAI

Our repo may contain elements of work facilitated by modern GenAI tools <img alt="Claude" height="16" src="https://cdn.simpleicons.org/claude/D97757">, used under the guidance and supervision of the blood-and-flesh developers.

In the end, it is us, the human devs, who are fully responsible for any shortfalls you may uncover while tapping into repo resources.

---
## Star and cite

If this project helps your work, give it a ⭐ and cite it 📚:

> Chili.CHIPS (2026). *eduBOS5\~eduSOC\~eduML: a tiny RISC-V MCU, SOC and AI platform for learning*. https://github.com/chili-chips/eduBOS5

```bibtex
@software{edubos5,
  author = {{Chili.CHIPS}},
  title  = {eduBOS5{\textasciitilde}eduSOC{\textasciitilde}eduML: a tiny RISC-V MCU, SOC and AI platform for learning},
  year   = {2026},
  url    = {https://github.com/chili-chips/eduBOS5}
}
```

--------------------
#### End of Document
