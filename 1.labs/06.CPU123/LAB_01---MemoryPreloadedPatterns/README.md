[< Prev: 5. Debug and bring-up](../../05.debug-bringup/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: CPU123 lab 2: the instruction decoder >](../LAB_02---InstructionDecoder/README.md)<!-- nav -->

# CPU123 lab 1: memory with preloaded patterns

Before a CPU can run a program, the program has to sit somewhere: in a memory that is already full when the chip powers up. This lab builds that memory, and slows the clock down from 27 MHz to a few kHz with the FPGA's own clock blocks.

**What you'll build:** a ROM of 32 LED patterns, walked by a counter, one pattern every 0.23 s. The slow clock comes from two hard blocks of the FPGA, a PLL and a clock divider, made with Gowin's **IP Core Generator**.

<div align="center">
  <img alt="Block diagram of lab 1 on the Tang Nano 20K. The 27 MHz oscillator on pin 4 feeds Gowin_rPLL, made with the IP Core Generator: CLKOUT 27 / 6 = 4.5 MHz, CLKOUTD / 128 = 35.156 kHz. CLKOUTD feeds Gowin_CLKDIV, also from the IP Core Generator: / 4 = 8.789 kHz, the clock clk that runs every flop, a pattern every 2048 clocks, 0.23 s. The PLL's lock and S1 on pin 88 go to a 2-flop reset synchronizer: srst_n, on at once while there is no lock or S1 is pressed, off 2 clocks later. srst_n resets every flop: cnt, a 16-bit counter whose top 5 bits address the ROM of 32 patterns of 6 bits, a clock to read, synthesis builds it from LUTs. The pattern goes to the LED flops, inverted because 0 lights, a flop at each pin, then pins 15 to 20, LED0 to LED5" width="100%" src="0.doc/lab1-blocks.png">
</div>

**Where it lives:** every chip that boots holds a ROM: the boot code of your phone, the BIOS of a PC, the startup code of a microcontroller. And every FPGA design with more than one clock has PLLs; vendors hand them out as IP (Intellectual Property) blocks, made by a generator, not written by hand.

## How it works

| Block | Its job |
|---|---|
| [`cpu123_lab1`](1.gowin/src/cpu123_lab1.sv) | the chip: clocks, reset, counter, ROM, LEDs |
| [`ROM`](1.gowin/src/ROM.sv) | 32 patterns, 6 bits each, read on the clock |
| [`gowin_rpll`](1.gowin/src/gowin_rpll) | the PLL, from the IP Core Generator: `.v`, its settings `.ipc`, `.mod` |
| [`gowin_clkdiv`](1.gowin/src/gowin_clkdiv) | the clock divider, from the IP Core Generator |
| [`gowin_prom`](1.gowin/src/gowin_prom) | a block-RAM ROM from the IP Core Generator, for "Try it yourself" |

| On the board | What it does |
|---|---|
| **S1** | reset: the patterns start again at pattern 0 |
| LED0 to LED5 | the pattern: bit n lights LEDn |

### Two clock blocks

<div align="center">

| Block | In | Out | How |
|---|---|---|---|
| rPLL | 27 MHz | CLKOUT 4.5 MHz | 27 / (IDIV_SEL + 1) = 27 / 6; its VCO runs at 4.5 x 112 = 504 MHz |
| rPLL | | CLKOUTD 35.156 kHz | CLKOUT / 128 (DYN_SDIV_SEL), the slowest it goes |
| CLKDIV | 35.156 kHz | 8.789 kHz | / 4 |

</div>

A **PLL** (phase-locked loop) makes a new clock from the oscillator: multiply, divide, shift its phase. Its oscillator, the VCO, runs at CLKOUT x ODIV_SEL, and only between 500 and 1250 MHz on this FPGA. That is why 27 / 6 and not 27 / 7, as on the old Tang Nano 9K: 27 / 7 x 112 is 432 MHz. Its **LOCK** output says when the new clock is stable: until then, the design stays in reset.

A **CLKDIV** divides a clock by 2, 3.5, 4, 5 or (on some Gowin chips) 8, on the clock network. On the GW2AR-18C, 8 is not allowed: the IP Core Generator still makes it, and only the build warns. Read the warnings!

Both run on the FPGA's clock network. Never make a clock from a counter bit (such as `pc[9]`): it is late, it can glitch, and timing analysis can't see it.

### The IP Core Generator

In Gowin EDA: *Tools > IP Core Generator*, then *Clock > rPLL* (or *CLKDIV*, or *Memory > pROM*). Set the device to GW2AR-18C, fill in the frequencies, and it writes three files into `src/gowin_*/`: the Verilog (`.v`), a template to copy into your design (`_tmp.v`), and the settings (`.ipc`, `.mod`) to open it again. The same from the command line, as these files were made:

```sh
GowinModGen.exe -do src/gowin_rpll/gowin_rpll.mod      # Gowin EDA's IDE/bin; the output folder must exist
```

The generated Verilog is Gowin's: you don't edit it, you make it again.

### The ROM

```systemverilog
always_ff @(posedge clk) begin : _rom
  unique case (ad_i)
    5'd0 : dout_o <= 6'b011011;  // 27
    5'd1 : dout_o <= 6'b000100;  //  4
    ...
```

A `case` in a clocked block: the pattern comes out a clock after its address, like from a block RAM. Synthesis picks how to build it; 32 x 6 bits is small, so it uses LUTs. The address is the counter's top 5 bits: the low 11 bits count 2048 clocks, 0.23 s, per pattern.

## The real-life concept

- **Preloaded memory**: ROM, flash, or a RAM loaded with the bitstream; the program a CPU starts from.
- **Vendor IP** for the hard blocks: PLLs, clock dividers, block RAM, DSP. Generated, not written.
- **A PLL's lock** as the reset source: nothing runs before its clock is stable.
- **One clock domain**, from clock blocks, not logic.

## Run it

Simulation (WSL; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup):

```sh
bash 2.sim/run-sim.sh            # lint, then the bench; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh # the backup: the same in Verilator
WAVES=1 bash 2.sim/run-sim.sh    # also 2.sim/tb_cpu123_lab1.fst, for its WaveCrux session 2.sim/tb_cpu123_lab1.wavecrux
PICS=1 bash 2.sim/run-sim.sh     # also draw 0.doc/lab1-wave.png (Python 3, matplotlib)
```

Gowin's simulation models are not open, so the bench uses its own: [`bfm/Gowin_rPLL.sv`](2.sim/bfm/Gowin_rPLL.sv) and [`bfm/Gowin_CLKDIV.sv`](2.sim/bfm/Gowin_CLKDIV.sv) do what the settings say. The bench, [`tb_cpu123_lab1.sv`](2.sim/tb_cpu123_lab1.sv), measures both clocks, then checks the 32 patterns in order, twice round, a pattern every 2 clocks (`PATTERN_BITS = 1`), and S1.

<div align="center">
  <img alt="Timing diagram from the bench, clocks 3 to 18. srst_n is low until clock 6, then high. cnt counts 0, 1, 2 and up; rom_addr, its top bits, is 0, 0, 1, 1, 2, 2. pattern follows a clock after the address: 27, 4, 25, 28, 1, 59. leds show the same patterns as bits a clock later: 011011, 000100, 011001, 011100, 000001, 111011" width="100%" src="0.doc/lab1-wave.png">
</div>

**WaveCrux:** open `2.sim/tb_cpu123_lab1.wavecrux` (*File > Open*) after a `WAVES=1` run: the three clocks, the counter, the ROM and the LEDs.

<div align="center">
  <img alt="WaveCrux view of the whole 20 ms bench: the clocks, the reset at the start and again at about 16 ms, the counter cnt, rom_addr stepping through the ROM, the pattern read from it, and led_n showing it" width="100%" src="0.doc/tb_cpu123_lab1-wavecrux.png">
</div>

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                     # -> impl/pnr/cpu123_lab1.fs
openFPGALoader -b tangnano20k impl/pnr/cpu123_lab1.fs   # or the Gowin Programmer
```

Open tools, in WSL: `bash 3.apicula/run-apicula.sh` builds the same project with Yosys, nextpnr and Apicula, into `3.apicula/build/cpu123_lab1.fs`.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, Gowin EDA 1.9.12.04:

| Check | Result |
|---|---|
| Verilator lint of `cpu123_lab1` | clean |
| `tb_cpu123_lab1`, Verilator and JanusHDL `--strict --xprop merge`: the clocks, 64 patterns, S1, 32 more | ✅ |
| eduBOS5 `run-lint.sh`, all phases (the generated IP waived); `run-format.sh --check`; LintCrux | 0 findings; clean; clean |
| Gowin, timing | met: clk 8.789 kHz, Fmax 278.9 MHz |
| Gowin, resources | 36 logic, 32 registers (7 in the I/O blocks), 1 PLL, 1 CLKDIV; the ROM in LUTs |

**Status:** simulated; board test pending.

## Try it yourself

1. Make the patterns change twice as fast. Two ways: in the RTL, or in the IP. Which is better, and why?
2. Open `gowin_rpll` in the IP Core Generator and ask for CLKOUT = 3 MHz. What does it say, and why?
3. Replace the patterns with a running light: 000001, 000010, ... Write them by script.
4. **Bold:** use `gowin_prom` (a block-RAM ROM) instead of `ROM.sv`: add the patterns as its `INIT_RAM_00` parameter, and compare the Gowin resources.

## Go further

- [Phase-locked loop](https://en.wikipedia.org/wiki/Phase-locked_loop).
- [Read-only memory](https://en.wikipedia.org/wiki/Read-only_memory): mask ROM to flash.
- [Gowin clock user guide, UG286](https://www.gowinsemi.com/en/support/database/): rPLL and CLKDIV on Gowin FPGAs (free login for the PDF).

[Next: CPU123 lab 2: the instruction decoder >](../LAB_02---InstructionDecoder/README.md)<!-- nav -->

-----------
#### End-of-Document
