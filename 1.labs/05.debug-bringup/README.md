[< Prev: 4. Wall clock](../04.wall-clock/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# Debug and bring-up

The simulation passed, the bitstream is in, and the board does nothing. Now what?

**What you'll build:** a window into the running chip. You pick signals and a trigger, and the FPGA records what happened around it, for you to read as a waveform on the PC. You'll press buttons from the PC and stop the CPU in its tracks. Labs 0 to 4 had no CPU to print with; this is how you look inside before [06.CPU123](../06.CPU123) adds one.

**Where it lives:** the JTAG port you use here was made for testing circuit boards (IEEE 1149.1, 1990) and is now on most processors and FPGAs. Debugging from far away is a whole craft: in 2024 NASA engineers found a failed memory chip in Voyager 1's flight data computer, 24 billion km away, and moved its code around the broken part.

**The tool:** [fCAPZ](https://github.com/lcapossio/fpgacapZero) (fpgacapZero, Apache-2.0), an open, vendor-neutral embedded logic analyzer in plain Verilog, with a Gowin TAP wrapper, driven over JTAG from the PC:
- **ELA**, the logic analyzer: pick signals, a trigger (a value, an edge, a sequence), a depth; the samples go to block RAM, then to the PC as a waveform for [WaveCrux](https://wavecrux.app);
- **EIO**, virtual I/O: read internal signals and drive inputs from the PC, buttons and LEDs without wires;
- the bus bridge, later: read and write eduSOC's memory map from the PC, no CPU needed.

**Status:** eduSOC has fCAPZ built in (`FCAPZ=1`). It builds, meets timing and passes in simulation. The board part is still planned: nothing below has run on a Tang Nano 20K yet.

## What is in eduSOC

`eduSOC_top` has a parameter, `FCAPZ` (0 by default: no debug logic, the build as before). With `FCAPZ=1`:

| Part | What |
|---|---|
| ELA | 64 probe bits x 2048 samples, on the 108 MHz clock; the probes go through a flop first. The trigger sees bits 31:0 |
| EIO | in: `halted`, LED0, LED1, S1, S2. Out: `halt` (stops the CPU), S1, S2 (virtual buttons) |
| JTAG | the FPGA's own TAP (`GW_JTAG`), user chain ER1 (IR `0x42`). The EIO sits at register `0x8000` of the same chain |
| clocks | the samples on `clk` (108 MHz); fCAPZ's JTAG side on `clk_dbg`, 108 / 4 = 27 MHz |
| cost | Gowin 1.9.12.04, HDMI, fCAPZ `f7ad9bf` (2026-12-09): +1159 LUT, +1184 FF, +7 BSRAM (30 of 46); timing met at 108 MHz ([6.build](../../6.build/README.md#bitstream)) |

The probe map, [`6.build/eduSOC.fcapz.prob`](../../6.build/eduSOC.fcapz.prob) (fCAPZ's format, for its host tools):

| Bits | Name | What |
|---|---|---|
| 13:0 | `pc` | the address the CPU fetches (IMEM: 16 KB) |
| 14, 15 | `halt`, `halted` | the EIO's request; the CPU stopped |
| 16 | `dmem_vld` | a CPU load or store to DMEM |
| 17, 18 | `bus_vld`, `bus_rdy` | a CPU load or store to the fabric (CSR, video, SDRAM); its answer |
| 19 | `write` | that access is a store |
| 20 | `uart_vld` | the UART bus master (a PC on the console) |
| 21 to 24 | `led0`, `led1`, `s1`, `s2` | the LEDs as the CSR drives them; the buttons, debounced |
| 25 | `cpu_rst_n` | 0 while the UART loader holds the CPU |
| 31:26 | `nsec_hi` | the RTC's `nsec[29:24]`: 0 in the first 16.8 ms of each second |
| 47:32 | `addr` | the CPU's data address: its page (47:44), the low 12 bits of the offset as a word address (43:34; 33:32 are 0). In a page, addresses 4 KB apart look the same |
| 63:48 | `wdat` | the store data, low half |

**Clock crossings.** fCAPZ's Gowin TAP clocks nothing with TCK. It samples TCK and the TAP's outputs on `clk_dbg` through two flops, and acts on TCK's falling edge. TDO comes from a `clk_dbg` flop that holds still between two falling edges. So TCK must stay below `clk_dbg` / 10: 2.7 MHz. Between `clk_dbg` and `clk`, the ELA uses toggle synchronizers (arm, reset), a handshake (the capture's length and start) and a dual-clock RAM (the samples); the settings it takes at the arm were written long before. Three status bits (armed, triggered, overflow) it reads straight from `clk`: a poll may see one a clock early or late, and the next poll is right. The EIO's inputs cross in fCAPZ, its outputs (`halt`, the buttons) through two flops in `eduSOC_top`. `eduSOC.fcapz.sdc` makes the three clocks asynchronous groups.

**Reset.** The SoC's reset clears the debugger. The CPU's reset (the UART loader) does not, so a capture can see the CPU start.

## Build it

```sh
make -C 6.build sw_all filelist FCAPZ=1                          # in WSL
GW_SH=<Gowin>/IDE/bin/gw_sh.exe make -C 6.build hw_all FCAPZ=1   # HDMI; VIDEO_OUT=LCD for the LCD
```

`make filelist FCAPZ=1` adds fCAPZ's files ([`2.rtl/1.lib/fpgacapZero`](../../2.rtl/1.lib/fpgacapZero/README.md), `main` at `f7ad9bf`, unmodified) and the debug clocks (`eduSOC.fcapz.sdc`). The JTAG pins need no constraint: `GW_JTAG` takes the FPGA's dedicated pins 5 to 8.

## What the simulation shows

```sh
make -C 5.sim soc-fcapz     # about a minute
```

The SoC bench builds with `FCAPZ=1` and runs `main.c`. It plays the PC: it drives the JTAG pins of a `GW_JTAG` model ([`gw_jtag.sv`](../../5.sim/0.models/gw_jtag.sv)) at 2.5 MHz, as fCAPZ's host would, and:

1. reads the IDCODE (`0x0000081B`, GW2AR-18), selects ER1, reads the ELA's and the EIO's identity and size;
2. arms the ELA on LED1 and presses S1 through the EIO. The capture shows S1 (debounced), then the CPU's store to the LED register (`0x2000_0200`, LED1's bit set), then LED1;
3. arms the ELA on `halted` and raises `halt` through the EIO. The capture shows `halt`, then `halted`, then a CPU that stands still: the same `pc`, no load or store. A character sent on the console is not echoed until the bench releases `halt`.

## Bring-up, in order

1. the clock and the reset: is anything counting? (a blinking LED is a debug tool too);
2. the PLL locked?
3. one interface at a time, simplest first;
4. capture what you can't see: trigger on the first wrong value, look back in time;
5. compare with the simulation: the same stimulus, the same waveform? where they part is the bug.

**The real-life concept:** observability: what it costs (block RAM, logic, a timing path) and why designers build it in from the start.

## Try it yourself

1. Trigger on an RTC carry ([01.poor-student-RTC](../01.poor-student-RTC): `nsec_hi` back to 0).
2. Capture lab 3's frame buffer reads around a tile's first pixel.
3. Bold: a friend plants a bug in a lab. Find it with the logic analyzer, without re-reading the code.

## Go further

- [Logic analyzer](https://en.wikipedia.org/wiki/Logic_analyzer) and [JTAG](https://en.wikipedia.org/wiki/JTAG).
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
