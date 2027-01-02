[Back to **README**](README.md)

# Getting started

From a fresh PC to a blinking board and a talking console, in one afternoon. This page lists what to buy, what to install, the first runs, and the pitfalls others already hit. Which lab next: the [lab map](1.labs/README.md).

<div align="center">
  <img alt="The tool flow. In WSL2 Ubuntu: the RTL and its bench go into run-sim.sh: Verilator lint, then the bench in JanusHDL (Verilator with SIMS=verilator), PASS or FAIL; with WAVES=1 a waveform for WaveCrux on Windows. On Windows: the same files reach Gowin EDA, synthesis and place and route, which writes the .fs bitstream. The .fs goes to the Gowin Programmer, or openFPGALoader in WSL with usbipd-win, then over USB-C to the Tang Nano 20K. Tera Term is the serial console" width="100%" src="1.labs/00.GPIO-LED-PushButton/LAB_0---IntroToolsSetup/0.doc/lab0-tools.png">
</div>

## 1. What you need

**No board yet?** Every lab has a self-checking bench: you can do them all in simulation first. [softfpga](README.md#simulation) runs small designs in the browser, with no install.

**The board and the parts.** One USB-C cable does it all: power, the bitstream and the console. The rest depends on the labs you pick.

<table>
<tr><th><sub>Part</sub></th><th><sub>Labs</sub></th><th><sub>Notes</sub></th></tr>
<tr><td><sub><b><a href="https://wiki.sipeed.com/hardware/en/tang/tang-nano-20k/nano-20k.html">Sipeed Tang Nano 20K</a></b></sub></td><td><sub>all</sub></td><td><sub>GW2AR-18 FPGA with 8 MB SDRAM inside; LEDs, S1, S2, HDMI, the LCD connector, microSD slot, SPI flash, MAX98357A amplifier and BL616 (USB debugger and UART) on the board</sub></td></tr>
<tr><td><sub><b>USB-C cable</b> (data, not charge-only)</sub></td><td><sub>all</sub></td><td><sub>to the PC</sub></td></tr>
<tr><td><sub><b>PC</b></sub></td><td><sub>all</sub></td><td><sub>Windows 10 or 11 with WSL2, or Linux. A few GB for the tools; Gowin EDA needs a free account</sub></td></tr>
<tr><td><sub><b>HDMI monitor</b> and cable</sub></td><td><sub>2, 3, 4, 11, 20; 8, 9, 21 (or the LCD)</sub></td><td><sub>720p60 for eduSOC; lab 11 reads the monitor's EDID through the cable</sub></td></tr>
<tr><td><sub><b>5" 800x480 RGB LCD</b></sub></td><td><sub>8, 9, 21: instead of HDMI</sub></td><td><sub>Sipeed's SH500J01Z (sold with the board), on the 40-pin connector; the IPS ER-TFT050-6 matches the pins, not tested yet (<a href="1.labs/08.TetriSaraj-Bare/README.md#the-lcd-panel-and-a-better-one-planned">lab 8</a>)</sub></td></tr>
<tr><td><sub><b>Speaker</b>, 4 to 8 Ω</sub></td><td><sub>8, 9, 14 to 19, 21, 22</sub></td><td><sub>two bare pads, P and N ("SPK" on the back): solder its wires or a 2-pin header; no amplifier to add. Ours: 8 Ω, 5 W (<a href="1.labs/14.I2S_master/README.md">lab 14</a>)</sub></td></tr>
<tr><td><sub><b>5-way rocker module</b> and 8 female-to-female jumper wires</sub></td><td><sub>8, 9, 19 (part 9), 21</sub></td><td><sub>four directions, MID, SET, RST; nothing to solder (<a href="1.labs/08.TetriSaraj-Bare/README.md#connect-it">lab 8, Connect it</a>)</sub></td></tr>
<tr><td><sub><b>DS2 gamepad</b> on Sipeed's joystick adapter (option)</sub></td><td><sub>the same, instead of the rocker</sub></td><td><sub>from Sipeed's retro game kit; the left header, HDMI end; <code>g</code> on the console hands it the pins</sub></td></tr>
<tr><td><sub><b>microSD card</b>, FAT32 (32 GB or less is simplest: bigger ones come as exFAT), and a card reader for the PC</sub></td><td><sub>13 (part 2), 18 (part 3), 19 (parts 8 to 10), 21</sub></td><td><sub>the labs copy their files to it (<code>BANJALUK.MOD</code>, the songs, the effects)</sub></td></tr>
<tr><td><sub><b>Logic analyzer</b> (option)</sub></td><td><sub>19</sub></td><td><sub>on the I2S pins 54 to 56; or fCAPZ inside the FPGA (<a href="1.labs/05.debug-bringup/README.md">lab 5</a>)</sub></td></tr>
</table>

The SPI flash, the SDRAM, the clock chip and the amplifier are on the board: labs 10, 12, 13, 14 and 19 need nothing more. Every pin, and what eduSOC does with it: [the pinout](0.doc/images/tang-nano-20k.pinout.png).

## 2. The tools

The open-source tools live in WSL2 (Ubuntu), the vendor tools and the viewers on Windows. On Linux, everything runs natively (Gowin EDA has a Linux build too). CI pins the versions below; newer ones usually work.

<table>
<tr><th><sub>Tool</sub></th><th><sub>Version</sub></th><th><sub>Where</sub></th><th><sub>For</sub></th><th><sub>Get it</sub></th></tr>
<tr><td colspan="5"><sub><b>To start: every lab</b></sub></td></tr>
<tr><td><sub>WSL2, Ubuntu</sub></td><td><sub>24.04 or newer</sub></td><td><sub>Windows</sub></td><td><sub>the Linux side</sub></td><td><sub>PowerShell as administrator: <code>wsl --install</code></sub></td></tr>
<tr><td><sub>git, make, g++, Python 3</sub></td><td><sub>Ubuntu's</sub></td><td><sub>WSL</sub></td><td><sub>the repository, the scripts</sub></td><td><sub><code>sudo apt install git make g++ python3 python3-venv</code></sub></td></tr>
<tr><td><sub><a href="https://que.no/janushdl/">JanusHDL</a></sub></td><td><sub>0.42.0</sub></td><td><sub>WSL</sub></td><td><sub>the primary simulator</sub></td><td><sub><a href="1.labs/00.GPIO-LED-PushButton/LAB_0---IntroToolsSetup/README.md#set-up-the-tools">lab 0</a>: the tarball, its SHA-256, <code>PATH</code></sub></td></tr>
<tr><td><sub><a href="https://verilator.org">Verilator</a></sub></td><td><sub>5.055 (master <code>929d7281</code>)</sub></td><td><sub>WSL</sub></td><td><sub>lint, the backup simulator, the eduSOC bench</sub></td><td><sub><code>sudo apt install verilator</code> to start; the pinned one from source (below)</sub></td></tr>
<tr><td><sub><a href="https://wavecrux.app">WaveCrux</a></sub></td><td><sub>2.0.0</sub></td><td><sub>Windows</sub></td><td><sub>the waveform viewer</sub></td><td><sub>the installer from its site</sub></td></tr>
<tr><td><sub><a href="https://www.gowinsemi.com/en/support/download_eda/">Gowin EDA</a></sub></td><td><sub>1.9.12.04</sub></td><td><sub>Windows (or Linux)</sub></td><td><sub>synthesis, place and route, the Gowin Programmer</sub></td><td><sub>free account; the Education edition is enough for the HDMI labs</sub></td></tr>
<tr><td><sub><a href="https://teratermproject.github.io/index-en.html">Tera Term</a></sub></td><td><sub>any</sub></td><td><sub>Windows</sub></td><td><sub>the serial console, 115200 8N1</sub></td><td><sub>the installer; <a href="6.build/README.md#console">6.build, Console</a></sub></td></tr>
<tr><td colspan="5"><sub><b>Then, as the labs need them</b></sub></td></tr>
<tr><td><sub><a href="https://xpack-dev-tools.github.io/riscv-none-elf-gcc-xpack/">xPack RISC-V GCC</a></sub></td><td><sub>15.2.0-1</sub></td><td><sub>WSL</sub></td><td><sub>C for CPU123 labs 4 to 16 and eduSOC (8 on); the benches use the tracked image without it</sub></td><td><sub>the <code>linux-x64</code> tarball from its releases, into <code>~/opt</code>, its <code>bin</code> on <code>PATH</code></sub></td></tr>
<tr><td><sub><a href="https://github.com/YosysHQ/oss-cad-suite-build">OSS CAD Suite</a>: Yosys, nextpnr, Apicula</sub></td><td><sub>2026-12-17</sub></td><td><sub>WSL</sub></td><td><sub>the open-source bitstream (<code>3.apicula</code>), the lint</sub></td><td><sub><code>oss-cad-suite-linux-x64-20261217.tgz</code> into <code>~/opt</code>; its <code>bin</code> on <code>PATH</code> after JanusHDL and Verilator</sub></td></tr>
<tr><td><sub><a href="https://github.com/trabucayre/openFPGALoader">openFPGALoader</a> + <a href="https://github.com/dorssel/usbipd-win">usbipd-win</a></sub></td><td><sub>1.2.0</sub></td><td><sub>WSL + Windows</sub></td><td><sub>load the board from WSL</sub></td><td><sub><code>sudo apt install openfpgaloader</code>; usbipd-win's installer on Windows</sub></td></tr>
<tr><td><sub>pyserial</sub></td><td><sub>3.5</sub></td><td><sub>WSL</sub></td><td><sub><code>make load</code>, the <code>7.test</code> scripts</sub></td><td><sub>pip, below</sub></td></tr>
<tr><td><sub><a href="https://peakrdl.readthedocs.io">PeakRDL</a></sub></td><td><sub>1.5.0</sub></td><td><sub>WSL</sub></td><td><sub>eduSOC's CSR, only if you change <code>csr.rdl</code></sub></td><td><sub>pip, below</sub></td></tr>
<tr><td><sub>NumPy, PyTorch (CPU), soundfile, mido, emlearn, SciPy, matplotlib</sub></td><td><sub>2.3.5, 2.16.0, 0.14.0, 1.3.3, 0.23.2, 1.18.1, 3.11.2</sub></td><td><sub>WSL</sub></td><td><sub>the ML lab (22; SciPy for part 9's sample bank); NumPy also for lab 18's checks (parts 4, 5); matplotlib for the drawings (<code>PICS=1</code>)</sub></td><td><sub>pip, below</sub></td></tr>
<tr><td><sub>Icarus Verilog + sv2v; Verible, clang-format, LintCrux</sub></td><td><sub><a href="README.md#free-and-opensource-tooling">the tools table</a></sub></td><td><sub>WSL</sub></td><td><sub>Icarus for learning; the others to contribute (<a href="CONTRIBUTING.md">CONTRIBUTING</a>)</sub></td><td><sub>as their sites say</sub></td></tr>
</table>

The Python packages, in a virtual environment (Ubuntu refuses a plain `pip install`):

```sh
python3 -m venv ~/venv-edubos5 && . ~/venv-edubos5/bin/activate
pip install pyserial peakrdl==1.5.0 numpy==2.3.5 soundfile==0.14.0 mido==1.3.3 emlearn==0.23.2 scipy==1.18.1 matplotlib==3.11.2
pip install torch==2.16.0 --index-url https://download.pytorch.org/whl/cpu   # lab 22 only
```

Verilator as CI builds it (the Ubuntu package is fine for the first labs):

```sh
sudo apt install autoconf flex bison help2man libfl-dev zlib1g-dev
git clone https://github.com/verilator/verilator.git && cd verilator && git checkout 929d7281
autoconf && ./configure --prefix=$HOME/.local && make -j$(nproc) && make install
```

## 3. First build and run

Clone in WSL, in your home, not on a Windows drive:

```sh
cd ~ && git clone https://github.com/chili-chips/eduBOS5.git
cd eduBOS5/1.labs/00.GPIO-LED-PushButton/LAB_0---IntroToolsSetup
```

| Step | Where | Do | You get |
|---|---|---|---|
| 1. Simulate | WSL | `bash 2.sim/run-sim.sh`; `SIMS=verilator bash 2.sim/run-sim.sh` | lint, then `PASS` from JanusHDL, then from Verilator |
| 2. Waves | WSL, Windows | `WAVES=1 bash 2.sim/run-sim.sh`, then WaveCrux *File > Open* `2.sim/tb_lab_0.wavecrux` via `\\wsl.localhost\Ubuntu\home\<you>\eduBOS5` | the clock, the counter, the LEDs |
| 3. Gowin build | Windows | a copy of the whole repo on a Windows drive (clone it there too, say `C:\eduBOS5`: most projects use files from `2.rtl` and other labs); then in the lab's `1.gowin`, `gw_sh run-gowin.tcl`, or open `lab_0.gprj` and *Run All* | `impl/pnr/lab_0.fs`; it fails if timing fails |
| 4. Apicula build | WSL | `bash 3.apicula/run-apicula.sh` (OSS CAD Suite on `PATH`) | `3.apicula/build/lab_0.fs`, from open-source tools only |
| 5. Load the board | Windows or WSL | Gowin Programmer, *SRAM Program*; or `openFPGALoader -b tangnano20k <file>.fs` after `usbipd attach` (add `-f` for the flash) | LEDs toggle; S2 held: a thermometer; S1: reset |
| 6. The console | Windows | [lab 7](1.labs/07.UART/README.md)'s `lab_7.fs`, then Tera Term on the BL616's port, 115200 8N1 | every key comes back |
| 7. eduSOC | WSL, Windows | `make -C 6.build sw_all filelist`, then `GW_SH=<Gowin>/IDE/bin/gw_sh.exe make hw_all` from a Windows folder; load it, then [`7.test`](7.test/README.md) | `CSR: pass`, `SDRAM: pass`, the echo |

Each step in depth: [lab 0, part 0](1.labs/00.GPIO-LED-PushButton/LAB_0---IntroToolsSetup/README.md) (1 to 5), [lab 7](1.labs/07.UART/README.md) (6), [`6.build`](6.build/README.md#bitstream) and [`7.test`](7.test/README.md) (7). After that, a program goes into a running eduSOC without a new bitstream: `make -C 6.build load APP=<name>`.

## 4. Troubleshooting

The pitfalls the labs already met:

| Symptom | Cause, and the fix |
|---|---|
| `$'\r': command not found`, a script stops at its first line | Windows line endings: the clone was made on Windows with `core.autocrlf`. Clone in WSL; the repo keeps LF (`run-format.sh --check` reports a CR) |
| `gw_sh.exe` fails on a WSL folder, or a Gowin project misses files | Gowin EDA on Windows needs a Windows path. Clone the whole repo on a Windows drive too and build there: the projects reach into `2.rtl` and other labs, so a lone `1.gowin` is not enough ([6.build](6.build/README.md#bitstream)) |
| a tool stops at a path | a space in a folder name: keep names free of spaces (lab 0) |
| a new Gowin project does not parse `logic` or `always_ff` | *Project > Configuration > Synthesize*: Verilog language **SystemVerilog 2017** (lab 0) |
| two new serial ports on Windows: which one? | the BL616's UART is usually the second ([Console](6.build/README.md#console)) |
| `make load` or a `7.test` script finds no port | the port is in Windows: close Tera Term, `usbipd attach --wsl --busid <id>`; it is `/dev/ttyUSB1` in WSL (`PORT=` for another); `usbipd detach` gives it back |
| openFPGALoader sees no board in WSL | the board is still in Windows: `usbipd list`, `bind` once, then `attach` (lab 0, step 4) |
| openFPGALoader fails on a board that Windows loads | old BL616 debugger firmware: update it ([Sipeed](https://wiki.sipeed.com/hardware/en/tang/common-doc/update_debugger.html)); version 2024122312 cannot be flashed from Linux ([lab 5](1.labs/05.debug-bringup/README.md#to-check-first-on-the-board)) |
| the console stops while JTAG works | Gowin's udev rule for JTAG takes the UART too; openFPGALoader's rules keep both ([lab 5](1.labs/05.debug-bringup/README.md#to-check-first-on-the-board)) |
| the bench of an eduSOC lab runs long in JanusHDL | the eduSOC bench runs Verilator by default; the lab scripts run a short script in JanusHDL and the full one in Verilator |
| `riscv-none-elf-gcc: command not found` | the xPack GCC is not on `PATH`. The benches then use the tracked program image; `make app`, `make load` and lab 22 parts 2 and 5 need the compiler |
| no sound, or the amplifier gets hot | the speaker goes on the two SPEAKER pads, neither to GND; never headphones: up to 3.6 V there, far too loud ([lab 14](1.labs/14.I2S_master/README.md)) |
| the gamepad does nothing | the rocker has the pins at power-up: type `g` on the console. Not the kit's second place, on the right header: its pins 52, 53 carry the monitor's EDID ([lab 8](1.labs/08.TetriSaraj-Bare/README.md#connect-it)) |
| no picture on the LCD | one video output per bitstream: build with `VIDEO_OUT=LCD`; the HDMI and the LCD share FPGA pins ([lab 8](1.labs/08.TetriSaraj-Bare/README.md)) |
| a lab does not find its file on the card | the card must be FAT32, the file in its root folder ([lab 13](1.labs/13.solid-storage/README.md)). A card over 32 GB comes as exFAT: format it FAT32 (Windows' own dialog offers only exFAT there: use a FAT32 tool, or `mkfs.fat -F 32` in Linux) |

Still stuck? Open an [Issue](https://github.com/chili-chips/eduBOS5/issues): the lab, the command, and the log.

-----------
#### End-of-Document
[Back to **README**](README.md)
