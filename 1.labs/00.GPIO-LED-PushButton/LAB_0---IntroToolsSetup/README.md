[< Prev: 0. GPIO: LEDs and push buttons](../README.md) · [Back to **GPIO**](../README.md) · [Next: GPIO lab 1: my first crude Verilog blinker >](../LAB_1---My1stCrudeVerilogBlinker/README.md)<!-- nav -->

# GPIO lab 0: tools setup

Six LEDs blink on your board. Between your text file and those LEDs sit a simulator, a synthesis tool, a place-and-route tool and a programmer. This lab sets them all up, once, and runs one small design through every one.

**What you'll build:** your tool setup, WSL2 for the open-source tools and Windows for the vendor tools, and a blinker on the Tang Nano 20K that you simulated first.

**Where it lives:** every chip team works this way: RTL in text files, a bench that checks it, lint in CI, then the vendor's tools for the chip itself.

<div align="center">
  <img alt="The tool flow. In WSL2 Ubuntu: lab_0.sv, the RTL, and tb_lab_0.sv, the bench that drives the pins and checks the LEDs, go into run-sim.sh: Verilator lint, then the bench in JanusHDL (Verilator with SIMS=verilator), PASS or FAIL. With WAVES=1 it writes tb_lab_0.fst and a tb_lab_0.wavecrux session, opened in WaveCrux on Windows with File, Open. lab_0.sv also goes to run-lint.sh, eduBOS5's lint and format, also in CI. On Windows: the same files reach Gowin EDA, synthesis and place and route with gw_sh run-gowin.tcl, which writes lab_0.fs. The .fs goes to the Gowin Programmer, or openFPGALoader in WSL with usbipd-win, then over USB-C to the Tang Nano 20K, the GW2AR-18C FPGA with LEDs, S1 and S2. Tera Term is the serial console, from the UART labs on" width="100%" src="0.doc/lab0-tools.png">
</div>

## Set up the tools

| Where | Tool | For | Get it |
|---|---|---|---|
| Windows | WSL2 with Ubuntu | the Linux side, for all the open-source tools | PowerShell as administrator: `wsl --install` |
| WSL | [JanusHDL](https://que.no/janushdl/) 0.42 | the simulator: every bench | below |
| WSL | Verilator 5 | lint; the backup simulator | `sudo apt install verilator make g++` (eduBOS5 is tested with 5.055: [Tools](../../../README.md#free-and-opensource-tooling)) |
| WSL | git, Python 3 | the repository, scripts | `sudo apt install git python3` |
| Windows | [WaveCrux](https://wavecrux.app) | the waveform viewer | the installer from its site |
| Windows | Gowin EDA | synthesis, place and route; the Gowin Programmer | [gowinsemi.com](https://www.gowinsemi.com/en/support/download_eda/) (free account) |
| WSL (option) | openFPGALoader + [usbipd-win](https://github.com/dorssel/usbipd-win) | load the board from WSL | `sudo apt install openfpgaloader`; usbipd-win on Windows |
| Windows | [Tera Term](https://teratermproject.github.io/index-en.html) | the serial console, from the UART labs on | see [Console](../../../6.build/README.md#console) |

JanusHDL, in WSL: download `janushdl-0.42.0-linux-x86_64.tar.gz` from [que.no/janushdl/download.html](https://que.no/janushdl/download.html) and check it against the SHA-256 printed there, then:

```sh
mkdir -p ~/opt && tar -xzf janushdl-0.42.0-linux-x86_64.tar.gz -C ~/opt
echo 'export PATH=$HOME/opt/janushdl-0.42.0-linux-x86_64/bin:$PATH' >> ~/.bashrc
. ~/.bashrc && jhdl --version     # jhdl 0.42.0
```

Then, in WSL:

```sh
cd ~
git clone https://github.com/chili-chips/eduBOS5.git
cd eduBOS5/1.labs/00.GPIO-LED-PushButton/LAB_0---IntroToolsSetup
```

Windows sees this folder as `\\wsl.localhost\Ubuntu\home\<you>\eduBOS5`. Keep folder names free of spaces: some tools stop at them.

## The design

The first design is a blinker: a counter, and six LEDs that take a step each time it is all ones. [Lab 1](../LAB_1---My1stCrudeVerilogBlinker/README.md) reads it line by line; here it is only a passenger.

<div align="center">
  <img alt="Block diagram of the blinker on the Tang Nano 20K. The 27 MHz oscillator on pin 4 clocks every flop. S1 on pin 88 goes to a reset synchronizer: srst_n, on at once, off 2 clocks later, resets every flop. S2 on pin 87 goes through mode_sync, 2 flops. cnt, 23 bits, plus 1 a clock, 4 bits in the bench. When cnt is all ones, strobe gives a step every 0.31 s. leds, 6 flops: with S2 let go they toggle, with S2 held they shift in the inverted top bit, a thermometer. LED flops, where 0 lights, drive pins 15 to 20, LED0 to LED5" width="100%" src="0.doc/lab0-blocks.png">
</div>

| On the board | What it does |
|---|---|
| **S1** | reset: all LEDs off while held |
| **S2** let go | all six LEDs toggle at once, every 0.31 s |
| **S2** held | a thermometer: the LEDs fill up one by one, then empty |

## Step 1: simulate (WSL)

```sh
bash 2.sim/run-sim.sh            # lint, then the bench: PASS or FAIL
WAVES=1 bash 2.sim/run-sim.sh    # also 2.sim/tb_lab_0.fst, for its WaveCrux session 2.sim/tb_lab_0.wavecrux
SIMS=verilator bash 2.sim/run-sim.sh # the backup: the same in Verilator
```

The bench, [`tb_lab_0.sv`](2.sim/tb_lab_0.sv), drives the chip's pins only, like your fingers. It checks each LED step: toggle, then the thermometer while S2 is held, then S1. The counter has 4 bits in the bench (`CNT_BITS = 4`), not 23, so a step takes 16 clocks, not 8 million. It prints `PASS` and exits 0, or names the first errors and exits 1. CI runs the same script on every push.

## Step 2: look at the waves (Windows)

Open WaveCrux, then *File > Open* `2.sim/tb_lab_0.wavecrux` (through the `\\wsl.localhost` path). It shows the clock, S1, S2, the reset, the counter, the step and the LEDs. Zoom until you see `cnt` count to 15 and `leds` change one clock later.

<div align="center">
  <img alt="WaveCrux view of the bench, 0 to 12 µs: clk_27; a short press of rst_btn (S1) and the reset srst; cnt counting; a strobe pulse every 16 clocks; leds move one step on each pulse, and from about 3.5 µs, while mode_btn (S2) is held, they fill as a thermometer; led_n is leds inverted" width="100%" src="0.doc/tb_lab_0-wavecrux.png">
</div>

## Step 3: build (Windows)

Gowin EDA runs on a Windows path: clone the whole repo on a Windows drive too (say `C:\eduBOS5`), and work in this lab's `1.gowin` there. Later labs' projects use files from `2.rtl` and other labs, so copy the whole repo, not one `1.gowin`. Then either:

- the IDE: *File > Open* `lab_0.gprj`, then *Run All*; or
- the command line: `gw_sh run-gowin.tcl` (in Gowin's `IDE\bin`). It fails if timing fails.

[`lab_0.gprj`](1.gowin/lab_0.gprj) is already set for the board's FPGA, GW2AR-LV18QN88C8/I7. The pins are in [`pinout.cst`](1.gowin/constraints/pinout.cst), the clock in [`timing.sdc`](1.gowin/constraints/timing.sdc). For a new project of your own: *File > New > FPGA Design Project*, the same device, then *Project > Configuration > Synthesize*: Verilog language **SystemVerilog 2017**.

## Step 4: load the board

Plug in the board's USB-C cable. Then either:

- **Gowin Programmer** (Windows): *Program Device* in the IDE. Operation *SRAM Program* loads the FPGA until power-off; *embFlash Erase, Program* keeps it in the flash.
- **openFPGALoader** (WSL): pass the board to WSL first (PowerShell as administrator: `usbipd list`, then `usbipd bind --busid <id>` once, then `usbipd attach --wsl --busid <id>`). Then `openFPGALoader -b tangnano20k impl/pnr/lab_0.fs`; add `-f` to keep it in the flash. `usbipd detach --busid <id>` gives the board back to Windows.

Pins: 27 MHz on 4, S1 on 88, S2 on 87 (high while pressed), LED0..LED5 on 15 to 20 (low lights). All on the board: no wires to add.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, Gowin EDA 1.9.12.04:

| Check | Result |
|---|---|
| Verilator lint of `lab_0` | clean |
| `tb_lab_0`, Verilator and JanusHDL `--strict --xprop merge`: 5 toggles, 24 thermometer steps, 4 toggles, S1, 2 toggles; seeds 1 to 6 | ✅ |
| eduBOS5 `run-lint.sh`, all phases; `run-format.sh --check`; LintCrux | 0 findings (S1, an asynchronous reset pin, waived in `iob`); clean; clean |
| Gowin, timing | met: 27 MHz, Fmax 305.9 MHz |
| Gowin, resources | 44 logic, 40 registers (7 in the I/O blocks) |

**Status:** simulated; board test pending.

## Try it yourself

1. Change `CNT_BITS` in `lab_0.sv` to 21, then to 25. Build and load each. How fast does it blink? Why?
2. Break the design on purpose: swap `~leds` for `leds`. Run the bench. What does it say?
3. Copy this lab folder as the start of your own design: rename the files, edit the RTL, and make the bench check your new behaviour.
4. **Bold:** a second clone on Windows, and a `git pull` on both sides: which tool sees which copy? Make one folder the only one you edit.

## Go further

- [Verilator manual](https://verilator.org/guide/latest/): what `--binary` and `--timing` do.
- [WSL documentation](https://learn.microsoft.com/en-us/windows/wsl/): how Windows and Linux share files.
- [Tang Nano 20K](https://wiki.sipeed.com/hardware/en/tang/tang-nano-20k/nano-20k.html): the board, its schematic and pins.

### 🎁 Bonus: Gowin's own documents

For those who want to know the chip itself. Copies are in [`0.doc/Gowin`](../../../0.doc/Gowin):

| Document | What you learn | Where it helps |
|---|---|---|
| [DS226: GW2AR data sheet](../../../0.doc/Gowin/DS226-2.7.1E_GW2AR%20series%20of%20FPGA%20Products%20Data%20Sheet.pdf) | the FPGA on the board: its LUTs, block RAMs, multipliers, PLLs, packages | every lab |
| [UG289: Programmable IO](../../../0.doc/Gowin/UG289-2.3E_Gowin%20Programmable%20IO%20%28GPIO%29%20User%20Guide.pdf) | pins, IO standards, pull-ups, DDR and serializers | this lab, HDMI (OSER10, TLVDS) |
| [UG286: Clocks](../../../0.doc/Gowin/UG286-2.1E_Gowin%20Clock%20User%20Guide.pdf) | PLLs, clock dividers, clock networks | HDMI, the CPU labs |
| [UG285: BSRAM and SSRAM](../../../0.doc/Gowin/UG285-1.5E_Gowin%20BSRAM%20%26%20SSRAM%20User%20Guide.pdf) | block RAM and LUT RAM: sizes, modes, byte enables | the CPU's IMEM and DMEM, frame buffers |
| [UG287: DSP](../../../0.doc/Gowin/UG287-1.4E_Gowin%20Digital%20Signal%20Processing%20%28DSP%29%20User%20Guide.pdf) | the multipliers: MULT18X18, MULTALU, MULTADDALU, one macro unit = two 18×18 | sound and ML labs |
| [SUG283: Primitives](../../../0.doc/Gowin/SUG283-3.6.1E_Gowin%20Primitives%20User%20Guide.pdf) | every primitive synthesis can use, with its ports | when you read a synthesis report |

[Next: GPIO lab 1: my first crude Verilog blinker >](../LAB_1---My1stCrudeVerilogBlinker/README.md)<!-- nav -->

-----------
#### End-of-Document
