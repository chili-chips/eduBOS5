[< Prev: Soundblaster lab 9: TetriSaraj with a Sound Blaster](../LAB_9---TetriSaraj/README.md) · [Back to **Soundblaster**](../README.md) · [Next: Soundblaster lab 11: the small OPL3 >](../LAB_11---SmallChip/README.md)<!-- nav -->

# Soundblaster lab 10: the exact clock

Part 8's Sound Blaster plays every note 3 cents flat: 108 MHz does not divide down to the OPL3's rate. The board has a clock chip that can make the right one. This part runs the OPL3 from it, at exactly 49 716 Hz, and builds the bridge between two clocks that know nothing of each other.

<div align="center">
  <img alt="lab_19_10. The MS5351M clock chip makes 28.63636 MHz (25 MHz x (35 + 28/55) / 31) for FPGA pin 10. The 108 MHz side holds the PC and the card: eduBOS5, the ports, the DSP, the mixer. The clk_opl side holds the OPL3 (part 11's chip, a step every 2nd clock, 288 a sample, 49 715.9 Hz) and the I2S (18 clocks a BCLK, 576 a frame). Between them: an async FIFO of 16 for the register writes, two flops for each timer flag, an async FIFO of 4 for the samples (their arrival is the tick that starts the mix) and one of 4 for the mix. opl_clk_mon measures clk_opl for 16 ms and holds the sound in reset while it is missing or wrong" width="100%" src="../0.doc/lab19-clock.png">
</div>

**What you'll build:** two clock domains, and four crossings between them. The program, the songs and the card's ports stay part 8's.

**Where it lives:** every chip with a USB, HDMI or network port. Each has its own clock, and the data must get across.

**The real-life concept:** clock domain crossing. It fails rarely, on some boards, on warm days. So it is designed and checked by rule, not by trying.

## Two clocks

| | clk | clk_opl |
|---|---|---|
| Frequency | 108 MHz | 28.63636 MHz, twice the YMF262's crystal |
| From | the 27 MHz oscillator, a PLL | the MS5351M, pin 10 |
| Runs | the CPU, the card, the DSP, the mixer | the OPL3, the I2S |
| A sample | 2172.3 clocks: not a whole number | 576 clocks, exactly |

The OPL3 steps every 2nd clock, 288 steps a sample, as the real chip. The I2S sends 32 bits of 18 clocks: 576 too. So one frame carries one sample, always.

## Four crossings

| What crosses | How | Why |
|---|---|---|
| the CPU's register writes | [`async_fifo`](../../../2.rtl/1.lib/fifo/async_fifo.sv), 16 deep | they must all arrive, in order |
| the two timer flags | 2 flops each | one bit, slow: early or late by a clock is fine |
| the OPL3's samples, A and B | `async_fifo`, 4 deep | 32 bits that belong together |
| the mix, left and right | `async_fifo`, 4 deep | the same |

**Gray pointers.** The two sides of a FIFO read each other's pointer. In binary, 7 to 8 changes four bits, and the other clock may catch some old and some new: a number that never was. In gray code one bit changes a step, so it catches the old number or the new one. Both are safe.

**The wires count too.** Gray code helps only while the pointer's bits arrive less than one step apart. So [`timing.sdc`](1.gowin/constraints/timing.sdc) does not cut the crossings, as is often done. It limits each to 9.26 ns, one step of the faster clock, and Gowin checks it.

**One pace.** Nothing here counts samples at 108 MHz. The OPL3's sample arrives, that starts the mix, and the mix is back before the I2S needs it. No two rates drift apart, so no FIFO ever fills up or runs dry.

**Writes no longer wait.** Part 8 held the CPU for up to 7 µs a write. Here a write goes into the FIFO and the CPU goes on. A read of the status waits until the chip has all earlier writes: the AdLib detection test writes, then reads.

## A clock that may not be there

The clock chip must be set once, by you. A board fresh from the shop has another clock on pin 10, or none. A CPU that waits for a dead clock hangs, so [`opl_clk_mon`](1.gowin/src/opl_clk_mon.sv) measures it all the time, with the 108 MHz as its ruler. Until it is within 0.5 %, the sound side stays in reset, and writes to it are dropped.

The program can ask, on three new ports:

| Port | Read |
|---|---|
| 84, 85 | clk_opl in kHz: low byte, high byte |
| 86 | 1: the clock is right |

`sb_player` does, and says so on the console: `no sound: pin 10 has 27000 kHz, not 28636`. On part 8's card these ports read ff, so the same program runs on both.

## Results

`tb_lab_19_10` is part 8's bench on two clocks: the whole SoC, its program, the microSD card, 0.98 s of the board's time.

<table>
<tr><th><sub>Check</sub></th><th><sub>Against</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>every OPL3 sample, all four outputs</sub></td><td><sub>Nuked-OPL3, fed the writes the chip got</sub></td><td><sub>✅ 48 829 samples, 0 differ</sub></td></tr>
<tr><td><sub>the crossing</sub></td><td><sub>the writes the CPU made, in order</sub></td><td><sub>✅ 1686 bus writes</sub></td></tr>
<tr><td><sub>the rate at the pins</sub></td><td><sub>576 clocks, each frame</sub></td><td><sub>✅ 48 828 frames: 49 716.0 Hz; the I2S FIFO never dry</sub></td></tr>
<tr><td><sub>the song and the VGM</sub></td><td><sub><a href="../LAB_8---eduSOC/2.sim/sb_player_ref.py"><code>sb_player_ref.py</code></a>: each write on time</sub></td><td><sub>✅ 812 writes, at most 536 µs late; 31, at most 137 µs</sub></td></tr>
<tr><td><sub>the mix, and the pins</sub></td><td><sub>the bench's own CT1345 mix</sub></td><td><sub>✅ 48 829 frames, 48 410 at the pins</sub></td></tr>
</table>

`tb_sb_card_10` checks the card alone: part 8's checks, a burst of 40 writes with no pause, the clock stopped, wrong (27 MHz), and right again. 196 checks. Verilator runs it five times, each with the two clocks shifted by another 1.9 ns, since real ones never line up twice.

<table>
<tr><th><sub>Check</sub></th><th><sub>Verilator 5.055</sub></th><th><sub>JanusHDL 0.41.0</sub></th></tr>
<tr><td><sub><code>tb_sb_card_10</code></sub></td><td><sub>✅ 5 clock phases</sub></td><td><sub>✅</sub></td></tr>
<tr><td><sub><code>tb_lab_19_10</code></sub></td><td><sub>✅ 0.98 s in 255 s</sub></td><td><sub>✅ 50 ms in 63 min</sub></td></tr>
<tr><td><sub>lint (<code>run-lint.sh</code>, the lab's top); Gowin: timing</sub></td><td colspan="2"><sub>✅ 0 findings; ✅ met: clk 108.7 MHz (108), clk_opl 92.3 MHz (28.6), the crossings 9.26 ns</sub></td></tr>
</table>

**Status:** simulated; board test pending.

## Planted bugs

<img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted) made the check fail.

<table>
<tr><th><sub>Bug (a changed copy of the block)</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub><b>binary pointers</b>, no gray code: <code>async_fifo.sv</code></sub></td><td><sub>❌ the simulation passes, at all five phases<br><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>run-lint.sh</code> (<a href="https://github.com/YosysHQ/yosys">Yosys</a> with checkrtl): "unless the bus changes one bit at a time (Gray code)"</sub></td></tr>
<tr><td><sub>a status read does not wait: <code>sb_card.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> the timer's reset, then port 220 reads c0, not 00</sub></td></tr>
<tr><td><sub>a full FIFO is ignored: <code>sb_card.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> 56 writes, the chip has 35</sub></td></tr>
<tr><td><sub>a write leaves the FIFO before the chip took it: <code>sb_fm_cdc.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> the status is read a write too early: c0, not 00</sub></td></tr>
<tr><td><sub>no check of the clock: <code>opl_clk_mon.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> the clock stops, and the CPU hangs</sub></td></tr>
<tr><td><sub>287 steps a sample: <code>sb_card.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> samples not 576 clocks apart</sub></td></tr>
<tr><td><sub>no write window in the sweep: <code>sb_fm_cdc.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> a write in the middle of a sweep</sub></td></tr>
</table>

💡 **The first row is the lesson.** In a simulator all bits of a pointer change at the same instant, so the bug cannot show. On the board it would, once in a while. A crossing needs a tool that reads the structure, not only a bench that runs it.

## Size

<table>
<tr><th><sub>Gowin</sub></th><th><sub>Part 10</sub></th></tr>
<tr><td><sub>logic (LUT, ALU)</sub></td><td><sub>14 031 (11 348, 1717): 68 % of the chip</sub></td></tr>
<tr><td><sub>RAM16, registers</sub></td><td><sub>161, 7419</sub></td></tr>
<tr><td><sub>block RAMs, DSP blocks</sub></td><td><sub>34, 7½</sub></td></tr>
<tr><td><sub>Fmax</sub></td><td><sub>113.8 MHz at 108 ✅; the OPL3's clock 133.3 MHz at 28.636 ✅</sub></td></tr>
</table>

Here the OPL3 has a slow clock of its own; its paths fit one clock at 108 MHz too, as in part 8.

## Set the clock chip

Once, before the first run. The board's USB chip (BL616) sets the MS5351M; its console is on the board's USB serial port, 115 200 baud.

1. Open the port in a terminal. Press Ctrl+X, Ctrl+C, then Enter: the BL616's prompt.
2. `pll_clk` shows the clocks.
3. `pll_clk O0=28.63636M -s` sets CLK0 and saves it.
4. `pll_clk` again: O0 should show 28.636 MHz.

⚠️ Not tried on the board yet. [Sipeed's page](https://wiki.sipeed.com/hardware/en/tang/tang-nano-20k/example/unbox.html#pll_clk) shows only whole MHz. If the fraction is not taken, `sb_player` tells you what pin 10 has.

## Build and run

Simulation (WSL or Linux; as part 8):

```sh
bash 2.sim/run-sim.sh                 # lint, the card at five clock phases, the SoC: 0.98 s (5 min)
SIMS=janushdl bash 2.sim/run-sim.sh   # JanusHDL: the card, and the SoC up to 15 ms into the song (1 hour)
```

Board (Gowin EDA 1.9.12): the build's files in Linux (WSL), then Gowin on a Windows path:

```sh
cd 1.gowin
bash run-gowin.sh prep
gw_sh run-gowin.tcl                          # -> build/lab_19_10/impl/pnr/lab_19_10.fs; fails if timing is missed
openFPGALoader -b tangnano20k build/lab_19_10/impl/pnr/lab_19_10.fs
```

The microSD card is [part 8's](../LAB_8---eduSOC/README.md#build-and-run).

## Try it yourself

1. Play the same VGM on part 8, then here. 3 cents is hard to hear alone. Play both at once, from two boards: what is the beat's rate at 440 Hz?
2. Set the clock chip to 28 MHz. What does the console say? What if you widen `TOL_KHZ` to 1000: which note does A4 become?
3. Make the write FIFO 4 deep. Does the bench still pass? What does the CPU do more often?
4. Swap the gray pointers for binary ones and run it on the board. How long until something goes wrong? Is "never" proof?

**Licenses:** as [part 8](../LAB_8---eduSOC/README.md): the OPL3 LGPL-3.0-or-later, the rest BSD-3-Clause.

**References:** Clifford E. Cummings, [Simulation and Synthesis Techniques for Asynchronous FIFO Design](http://www.sunburst-design.com/papers/CummingsSNUG2002SJ_FIFO1.pdf); the [MS5351M data sheet](https://www.qrp-labs.com/images/synth/ms5351m.pdf); Skyworks [AN619](https://www.skyworksinc.com/-/media/Skyworks/SL/documents/public/application-notes/AN619.pdf), the dividers a + b/c.

[Next: Soundblaster lab 11: the small OPL3 >](../LAB_11---SmallChip/README.md)<!-- nav -->

-----------
#### End-of-Document
