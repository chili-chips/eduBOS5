[Back to **eduBOS5**](../../README.md)

# Debug and bring-up (planned)

The simulation passed, the bitstream is in, and the board does nothing. Now what? Labs 0 to 4 had no CPU to print with: this lab shows how to look inside the running chip, before [6.CPU123](../6.CPU123) adds one.

**The tool:** [fCAPZ](https://github.com/lcapossio/fpgacapZero) (fpgacapZero, Apache-2.0), an open, vendor-neutral embedded logic analyzer in plain Verilog, with a Gowin TAP wrapper, driven over JTAG from the PC:
- **ELA**, the logic analyzer: pick signals, a trigger (a value, an edge, a sequence), a depth; the samples go to block RAM, then to the PC as a waveform for [WaveCrux](https://wavecrux.app);
- **EIO**, virtual I/O: read internal signals and drive inputs from the PC, buttons and LEDs without wires;
- the bus bridge, later: read and write eduSOC's memory map from the PC, no CPU needed.

**Bring-up, in order:**
1. the clock and the reset: is anything counting? (a blinking LED is a debug tool too);
2. the PLL locked?
3. one interface at a time, simplest first;
4. capture what you can't see: trigger on the first wrong value, look back in time;
5. compare with the simulation: the same stimulus, the same waveform? where they part is the bug.

**Exercises:** capture lab 3's frame buffer reads around a tile's first pixel; trigger on an RTC carry ([1.poor-student-RTC](../1.poor-student-RTC)); fix a bug planted in a lab without re-reading the code.

**The real-life concept:** observability: what it costs (block RAM, logic, a timing path) and why designers build it in from the start.

**To check first:** the JTAG path on the Tang Nano 20K: its BL616 debugger with openFPGALoader or OpenOCD, or fCAPZ's serial TAP over two spare pins and a UART.

-----------
#### End-of-Document
