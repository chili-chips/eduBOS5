[< Prev: 4. Wall clock](../04.wall-clock/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: CPU123 lab 1: memory with preloaded patterns >](../06.CPU123/LAB_01---MemoryPreloadedPatterns/README.md)<!-- nav -->

# Debug and bring-up

The simulation passed, the bitstream is in, and the board does nothing. Now what?

**What you'll build:** a window into the running chip. You pick signals and a trigger, and the FPGA records what happened around it, for you to read as a waveform on the PC. You'll press buttons from the PC and stop the CPU in its tracks. Labs 0 to 4 had no CPU to print with; this is how you look inside before [06.CPU123](../06.CPU123) adds one.

**Where it lives:** the JTAG port you use here was made for testing circuit boards (IEEE 1149.1, 1990) and is now on most processors and FPGAs. Debugging from far away is a whole craft: in 2024 NASA engineers found a failed memory chip in Voyager 1's flight data computer, 24 billion km away, and moved its code around the broken part.

<div align="center">
  <img alt="The debug path. Your PC runs fCAPZ's host over OpenOCD and talks USB to the BL616, the board's debugger chip, which looks like an FT2232. The BL616 drives the FPGA's JTAG pins: TCK 6, TMS 5, TDI 7, and reads TDO 8. Inside the GW2AR-18: GW_JTAG, the FPGA's own TAP (IDCODE 0x0000081B; IR 0x42 selects ER1, the user chain), then jtag_reg_iface (a 49-bit scan, on clk_dbg at 27 MHz), then a register mux: the ELA at 0x0000, the EIO at 0x8000. eduSOC on clk, 108 MHz: eduBOS5, the bus, GPIO, the RTC send 64 probes to the ELA; the EIO sends halt to the CPU and S1, S2 to the GPIO, and reads halted, the LEDs and the buttons" width="100%" src="0.doc/lab5-debug-path.png">
</div>

**The tool:** [fCAPZ](https://github.com/lcapossio/fpgacapZero) (fpgacapZero, Apache-2.0), an open, vendor-neutral embedded logic analyzer in plain Verilog, with a Gowin TAP wrapper, driven over JTAG from the PC:
- **ELA**, the logic analyzer: pick signals, a trigger (a value or an edge; a sequence of them is a build option, not used here), a depth; the samples go to block RAM, then to the PC as a waveform (fCAPZ's host saves VCD) for [WaveCrux](https://wavecrux.app);
- **EIO**, virtual I/O: read internal signals and drive inputs from the PC, buttons and LEDs without wires;
- the bus bridge, later: read and write eduSOC's memory map from the PC, no CPU needed.

**Status:** eduSOC has fCAPZ built in (`eduSOC_fcapz_top`, `make hw_all FCAPZ=1`). It builds and passes in simulation (the HDMI build misses 108 MHz by 0.1 ns, outside fCAPZ: [6.build](../../6.build/README.md#bitstream)): the lab's bench runs in CI, in Verilator and, a shorter script, in JanusHDL. The board part is still planned: nothing here has run on a Tang Nano 20K yet ([To check first](#to-check-first-on-the-board)).

## What is in eduSOC

The debugger has a top of its own, [`eduSOC_fcapz_top`](../../2.rtl/3.eduSOC/eduSOC_fcapz_top.sv): `eduSOC_top`'s pins plus the JTAG pins, and eduSOC with `FCAPZ = 1`: [`soc_fcapz`](../../2.rtl/3.eduSOC/soc_fcapz.sv) inside, fed by the probe struct `soc_probe_t` and driving `soc_dbg_t` (halt, S1, S2). `eduSOC_top` has `FCAPZ = 0`: no debug logic, no JTAG pins. The debugger:

| Part | What |
|---|---|
| ELA | 64 probe bits x 2048 samples, on the 108 MHz clock; the probes go through a flop first. The trigger sees bits 31:0 |
| EIO | in: `halted`, LED0, LED1, S1, S2. Out: `halt` (stops the CPU), S1, S2 (virtual buttons) |
| JTAG | the FPGA's own TAP (`GW_JTAG`), user chain ER1 (IR `0x42`). The EIO sits at register `0x8000` of the same chain |
| clocks | the samples on `clk` (108 MHz); fCAPZ's JTAG side on `clk_dbg`, 108 / 4 = 27 MHz |
| cost | Gowin 1.9.12.04 (the table in [6.build](../../6.build/README.md#bitstream)): about +1300 LUT, +1184 FF, +7 BSRAM (38 of 46); HDMI: Fmax 107.0 MHz, 0.1 ns short of 108, in the fabric and DMEM read path |

### The probes

<div align="center">
  <img alt="The 64 probe bits, in two rows of 32. Bits 63 to 48: wdat, the store data. 47 to 32: addr, the data address. 31 to 27: nsec_hi from the RTC. 26: cpu_rst_n. 25 to 22: s2, s1, led1, led0. 21: uart_vld. 20: write. 19: bus_rdy. 18: bus_vld. 17: dmem_vld. 16: halted. 15: halt. 14 to 0: pc. The trigger compares bits 31 to 0" width="100%" src="0.doc/lab5-probes.png">
</div>

The probe map, [`6.build/eduSOC.fcapz.prob`](../../6.build/eduSOC.fcapz.prob) (fCAPZ's format, for its host tools; the picture is drawn from it):

| Bits | Name | What |
|---|---|---|
| 14:0 | `pc` | the address the CPU fetches, all of IMEM (32 KB); bits 1:0 are 0 |
| 15, 16 | `halt`, `halted` | the EIO's request; the CPU stopped |
| 17 | `dmem_vld` | a CPU load or store to DMEM |
| 18, 19 | `bus_vld`, `bus_rdy` | a CPU load or store to the fabric (CSR, video, SDRAM); its answer |
| 20 | `write` | that access is a store |
| 21 | `uart_vld` | the UART bus master (a PC on the console) |
| 22 to 25 | `led0`, `led1`, `s1`, `s2` | the LEDs as the CSR drives them; the buttons, debounced |
| 26 | `cpu_rst_n` | 0 while the UART loader holds the CPU |
| 31:27 | `nsec_hi` | the RTC's `nsec[29:25]`: steps of 33.6 ms, 0 to 29 in each second, back to 0 at the carry |
| 47:32 | `addr` | the CPU's data address: its page (47:44), the low 12 bits of the offset as a word address (43:34; 33:32 are 0). In a page, addresses 4 KB apart look the same |
| 63:48 | `wdat` | the store data, low half |

### How the PC talks to it

<div align="center">
  <img alt="One register access: a 49-bit scan of ER1, shifted in on TDI, bit 0 first: data[31:0], then addr[15:0], then the write bit. A write is one scan, for example data 0x0000_0001 to address 0x0004 (CTRL) arms the ELA. A read is two scans: the first names the address, the second brings its data out on TDO. About 55 TCKs a scan, 22 us at 2.5 MHz" width="100%" src="0.doc/lab5-scan.png">
</div>

Every register of the ELA and the EIO is one scan away: 49 bits in, the answer to the scan before comes out. A capture of n samples is 2n + 1 scans, 64 bits a sample.

### The trigger and its window

<div align="center">
  <img alt="The trigger window. Armed, the ELA writes a sample every clock into a ring of 2048. When the trigger matches (LED1 = 1 in capture 1), it keeps PRETRIG samples before it, the trigger sample (sample 0), and POSTTRIG after it, then stops: done. The trigger is a value match, (probes and MASK) equals (VALUE and MASK) on bits 31 to 0; TRIG_MODE bit 1 makes it an edge. The PC polls armed, triggered, done, then reads the samples oldest first" width="100%" src="0.doc/lab5-window.png">
</div>

The ELA records all the time; the trigger only says which samples to keep. That is the trick: you can look back in time, before the moment you noticed.

**Clock crossings.** fCAPZ's Gowin TAP clocks nothing with TCK. It samples TCK and the TAP's outputs on `clk_dbg` through two flops, and acts on TCK's falling edge. TDO comes from a `clk_dbg` flop that holds still between two falling edges. So TCK must stay below `clk_dbg` / 10: 2.7 MHz. Between `clk_dbg` and `clk`, the ELA uses toggle synchronizers (arm, reset), a handshake (the capture's length and start) and a dual-clock RAM (the samples); the settings it takes at the arm were written long before. Three status bits (armed, triggered, overflow) it reads straight from `clk`: a poll may see one a clock early or late, and the next poll is right. The EIO's inputs cross in fCAPZ, its outputs (`halt`, the buttons) through two flops in `eduSOC_top`. `eduSOC.fcapz.sdc` makes the three clocks asynchronous groups.

**Reset.** The SoC's reset clears the debugger. The CPU's reset (the UART loader) does not, so a capture can see the CPU start.

## Build it

```sh
make -C 6.build sw_all filelist FCAPZ=1                          # in WSL
GW_SH=<Gowin>/IDE/bin/gw_sh.exe make -C 6.build hw_all FCAPZ=1   # HDMI; VIDEO_OUT=LCD for the LCD
```

`make filelist FCAPZ=1` picks `eduSOC_fcapz_top` and adds fCAPZ's files ([`2.rtl/1.lib/fpgacapZero`](../../2.rtl/1.lib/fpgacapZero/README.md), `main` at `f7ad9bf`, unmodified) and the debug clocks (`eduSOC.fcapz.sdc`). The JTAG pins need no constraint: `GW_JTAG` takes the FPGA's dedicated pins 5 to 8.

## Simulate it

```sh
bash 2.sim/run-sim.sh                           # JanusHDL, the short script; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh            # Verilator, the full script, about 2.5 minutes
SIMS=verilator WAVES=1 bash 2.sim/run-sim.sh    # also each capture as a waveform, and its WaveCrux session
SIMS=verilator PICS=1 bash 2.sim/run-sim.sh     # also draw the pictures of 0.doc (Python 3, matplotlib)
```

The bench is the eduSOC bench ([`tb_soc.sv`](../../5.sim/2.soc-rtl/tb_soc.sv), `APP=fcapz`), built with `FCAPZ=1`, eduSOC as `eduSOC_fcapz_top` has it. The SoC runs [`main.c`](../../4.sw/main.c). The bench plays the PC: it drives the JTAG pins of a `GW_JTAG` model ([`gw_jtag.sv`](../../5.sim/0.models/gw_jtag.sv)) at 2.5 MHz, as fCAPZ's host would, and reads every answer back.

**Two scripts.** JTAG is slow: every sample read back takes 2 scans, 44 µs at 2.5 MHz, and capture 1 has 497 samples. JanusHDL, the 4-state simulator, would need hours for the full script: in 2 h 20 min it got only 7 ms into main.c ([#10](https://github.com/chili-chips/eduBOS5/issues/10)). So JanusHDL runs the short one (`FCAPZ_SHORT`): while `main.c` boots, the TAP, the cores and capture 2, 12 samples before and 4 after. Verilator runs the full script, every step below. CI runs both. `FULL=1` gives JanusHDL the full one too.

| Step | What must happen |
|---|---|
| the TAP | IDCODE `0x0000081B` (GW2AR-18); IR `0x42` selects ER1 |
| the cores | ELA version `0x00054C41` ("LA", 0.5), 64 bits x 2048 samples; EIO `0x0005494F` ("IO", 0.5), 5 inputs, 3 outputs; `halted` is 0 |
| capture 1 (full script) | armed on LED1 (bit 23), 480 samples before, 16 after; S1 pressed through the EIO. In this order: S1 rises, the CPU stores `[`, `S`, `1`, `]` to the UART, then LED1's bit to the LED register (`0x2000_0200`), then LED1 rises at sample 0. The pc moves |
| capture 2 | armed on `halted` (bit 16), 16 before, 16 after (the short script: 12 and 4); `halt` raised through the EIO. `halt` comes first (or in the same sample), then `halted`; from sample 0 on, the same pc and no load or store |
| the console (full script) | `[S1]` arrives; a key sent while halted gets no echo, until `halt` goes; then it comes back |

### Capture 1: a button, seen from inside

<div align="center">
  <img alt="Capture 1 from the simulation, 497 samples. S1 rises at sample -374. Then the CPU stores four characters to the UART, one store each: [, S, 1, ]. Then it stores LED1's bit to 0x2000_0200, and LED1 rises at sample 0, the trigger. Below, up close from sample -24: the store to address 2..200 with data 2 starts at sample -2, LED1 follows" width="100%" src="0.doc/lab5-capture-1.png">
</div>

S1 rose 374 samples (3.5 µs) before LED1. Where did the time go? The firmware saw the new press and printed `[S1]` first: four stores to the UART. Only then did it write the LEDs. The capture shows the code's order, not the code: you read it straight from the bus.

### Capture 2: stop the CPU

<div align="center">
  <img alt="Capture 2 from the simulation, 33 samples. halt rises at sample -3, halted at sample 0: the CPU finished its instruction first. From there, pc stays at the same value in every sample, and neither dmem_vld nor bus_vld comes again" width="100%" src="0.doc/lab5-capture-2.png">
</div>

`halt` stops the CPU before its next instruction. Here it came in the middle of one, so `halted` followed 3 samples later. Between two instructions, both would rise in the same sample: run it with another `SEED`, or change the time of the press, and look.

**Waves.** `WAVES=1` writes each capture as fCAPZ's host would save it, a VCD with the probes by name, and turns it into `2.sim/output/capture-1.fst` and `capture-2.fst`. Open `2.sim/capture-1.wavecrux` or `capture-2.wavecrux` in [WaveCrux](https://wavecrux.app) (File > Open): the probes in groups of colour, the whole capture in view, sample 0 at the trigger.

## Bring-up, in order

<div align="center">
  <img alt="Bring-up as a flow, five steps left to right, each with a yes arrow to the next and a no arrow down to what to look at. 1. Clock and reset: is anything counting? If not: the pins, the constraints, the reset polarity. 2. The PLL: locked? If not: the input clock, the PLL settings, its reset. 3. One interface at a time, the simplest first. If not: pins, levels, baud rate. 4. Capture: trigger on the first wrong value, look back in time. If nothing: the trigger, the probes, arm again with a wider window. 5. Compare with the simulation: where they part is the bug" width="100%" src="0.doc/lab5-bringup.png">
</div>

1. the clock and the reset: is anything counting? (a blinking LED is a debug tool too);
2. the PLL locked?
3. one interface at a time, simplest first;
4. capture what you can't see: trigger on the first wrong value, look back in time;
5. compare with the simulation: the same stimulus, the same waveform? where they part is the bug.

**The real-life concept:** observability: what it costs (block RAM, logic, a timing path) and why designers build it in from the start.

## Results

WSL2 Ubuntu 26.04, JanusHDL 0.42.0, Verilator 5.055, Gowin EDA 1.9.12.04. Simulated; the board is still to do.

<img src="../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail, as it must.

| Check | Result |
|---|---|
| `run-sim.sh`, JanusHDL `--strict --xprop merge`: the short script | ✅ |
| `SIMS=verilator run-sim.sh`: the full script, every check above | ✅ 145 s |
| a planted bug: the EIO's `halted` input wired to LED0 | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> on both: "EIO reads halted" |
| Gowin, `eduSOC_fcapz_top`, HDMI and LCD | ❌ HDMI 107.0 MHz (108 needed), LCD met ([6.build](../../6.build/README.md#bitstream)) |
| on the board | not yet ([To check first](#to-check-first-on-the-board)) |

## Try it yourself

1. Trigger on an RTC carry ([01.poor-student-RTC](../01.poor-student-RTC): `nsec_hi` back to 0).
2. Capture 1 kept 480 samples before LED1. Make it 300: what is missing now? Then find the smallest window that still shows S1 rise.
3. Trigger on a store to the fabric (`bus_vld` and `write`, bits 18 and 20). Which stores go to the UART, which to the video? Tell them apart by `addr`.
4. Bold: a friend plants a bug in a lab. Find it with the logic analyzer, without re-reading the code.

## Go further

- [Logic analyzer](https://en.wikipedia.org/wiki/Logic_analyzer) and [JTAG](https://en.wikipedia.org/wiki/JTAG): the TAP state machine and boundary scan.
- [fpgacapZero](https://github.com/lcapossio/fpgacapZero): the cores, the host (Python, CLI, web), VCD export.
- [Voyager 1 sends engineering data again](https://www.jpl.nasa.gov/news/nasas-voyager-1-resumes-sending-engineering-updates-to-earth/) (NASA JPL, 2024): bring-up from 24 billion km.

## To check first (on the board)

**The JTAG path to the PC.** The Tang Nano 20K has no FTDI chip. Its BL616 is the USB debugger: JTAG to the FPGA, and a USB UART for the console ([Sipeed wiki](https://wiki.sipeed.com/hardware/en/tang/tang-nano-20k/nano-20k.html)). It shows up as an FT2232: openFPGALoader's `tangnano20k` board uses its `ft2232` cable, USB `0403:6010`, interface A, MPSSE ([board.hpp](https://github.com/trabucayre/openFPGALoader/blob/master/src/board.hpp), [cable.hpp](https://github.com/trabucayre/openFPGALoader/blob/master/src/cable.hpp)). OpenOCD talks to the FPGA through it too, and the user IR codes are `0x42` and `0x43` ([JTAG on the Tang Nano 20k](https://retroramblings.net/?p=2042)).

**Which fCAPZ transport.** OpenOCD first, as fCAPZ's GW1NR-9 example does: `adapter driver ftdi`, `ftdi vid_pid 0x0403 0x6010`, `ftdi channel 0`, a tap with `-irlen 8 -expected-id 0x0000081B`, `adapter speed 2000` at most (TCK below 2.7 MHz). Then `fcapz --backend openocd --tap <name>` (a tap named `GW...` gets the Gowin IR table); the EIO with `--chain 1 --base-addr 0x8000`. fCAPZ's own FTDI backend (MPSSE, no OpenOCD) second.

**Open questions:**
- the BL616's MPSSE is firmware, not an FTDI chip: does it do all that OpenOCD's `ftdi` driver and fCAPZ send, at 2 MHz? No fCAPZ result on this board is known yet;
- the debugger firmware: version 2024122312 cannot be flashed from Linux; update it if openFPGALoader fails ([openFPGALoader troubleshooting](https://trabucayre.github.io/openFPGALoader/guide/troubleshooting.html), [Sipeed: update the debugger](https://wiki.sipeed.com/hardware/en/tang/common-doc/update_debugger.html));
- the console (interface B) and JTAG at the same time: with Gowin's udev rule for JTAG the UART stops (retroramblings, above); with openFPGALoader's rules both should work;
- the fallback, if the BL616 falls short: an FT2232H on the board's JTAG test points, or fCAPZ's serial TAP (`fcapz_uart_tap.v`) over two spare pins and a UART.

[Next: CPU123 lab 1: memory with preloaded patterns >](../06.CPU123/LAB_01---MemoryPreloadedPatterns/README.md)<!-- nav -->

-----------
#### End-of-Document
