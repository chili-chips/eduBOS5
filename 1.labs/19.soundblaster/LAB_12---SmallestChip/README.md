[< Prev: Soundblaster lab 11: the small OPL3](../LAB_11---SmallChip/README.md) · [Back to **Soundblaster**](../README.md) · [Next: 20. Videosprites >](../../20.videosprites/README.md)<!-- nav -->

# Soundblaster lab 12: the smallest OPL3

Part 11 does a slot in 4 steps, each unit as wide as its operand. This part goes serial: one 8-bit adder does every sum, a byte a clock, 51 clocks a slot. Its operands sit in two small LUT RAMs, and a step table of 64 words says which byte goes where. The samples stay bit-exact, one sample later. The surprise is the size: the adders shrink by half, but the chip does not shrink. It saves a block RAM, and pays for it in LUTs.

<div align="center">
  <img alt="lab_19_12: the smallest OPL3. The datapath: a step table in LUT ROM addresses TMP and MIX, two 16-byte LUT RAMs, the A side of one 8-bit adder; its B side is the byte bus: the block RAM, the DSP's product bytes, the operator's fields, the table ROM. The DSP is the one multiplier and shifter. One slot: 51 steps, the mix of the operator before, then this one's sums. A frame of 2176 clocks: the write log, 36 slots and a tail" width="100%" src="../0.doc/lab19-smallest.png">
</div>

## What you learn

- **Serial arithmetic:** a 20-bit sum is three bytes through one adder, low byte first; the carry waits in a flop.
- **LUT RAM as a multiplexer:** an address picks one of 16 bytes, with no LUT per input.
- **A step table:** the control is a ROM of 51 words a slot, not a state machine.
- **One shifter for all:** `x >> s` is `(x × 2^(k − s)) >> k`. The DSP does every shift.
- **A new contract:** the sweep takes most of the sample, so host writes wait in a log, and the outputs come a sample later.
- **Where the logic goes:** narrow adders save little when the operands need a wide multiplexer and the rest of the chip does not fold.

## Why bytes

Each sum takes ⌈bits / width⌉ clocks. At 108 MHz a sample is 2176 clocks, 60 a slot if the sweep takes the whole sample:

<table>
<tr><th><sub>Width</sub></th><th><sub>Clocks a slot, product on the DSP</sub></th><th><sub>Shift-and-add product</sub></th><th><sub>Fits 60?</sub></th></tr>
<tr><td><sub>1 bit</sub></td><td><sub>about 230</sub></td><td><sub>about 310</sub></td><td><sub>❌</sub></td></tr>
<tr><td><sub>4 bits (nibble)</sub></td><td><sub>61</sub></td><td><sub>81</sub></td><td><sub>❌ no room for the RAM's turns</sub></td></tr>
<tr><td><sub>8 bits (byte)</sub></td><td><sub>35 estimated, 51 built</sub></td><td><sub>45</sub></td><td><sub>✅</sub></td></tr>
<tr><td><sub>9 bits</sub></td><td><sub>34</sub></td><td><sub>44</sub></td><td><sub>✅</sub></td></tr>
<tr><td><sub>part 11 (full width)</sub></td><td><sub>4 steps</sub></td><td><sub>-</sub></td><td><sub>✅</sub></td></tr>
</table>

Bytes match the register map and the block RAM. A 9-bit adder saves one clock a slot: the wide sums (15, 19, 20 bits) take two or three passes either way.

## One slot, 51 steps

[`opl3b_pkg.sv`](opl3-serial/opl3b_pkg.sv) holds the step table, `UCODE`. Each step is one adder pass, plus one block RAM read for the step after:

<table>
<tr><th><sub>Steps</sub></th><th><sub>The adder</sub></th><th><sub>Clocks</sub></th></tr>
<tr><td><sub>0..11</sub></td><td><sub>the mix of the operator before: 4 sums × 3 bytes, in MIX. Meanwhile this operator's registers come in</sub></td><td><sub>12</sub></td></tr>
<tr><td><sub>12..21</sub></td><td><sub>f ± vibrato to the DSP; the output a sample ago to TMP; the phase step from the DSP; the feedback sum to the DSP</sub></td><td><sub>10</sub></td></tr>
<tr><td><sub>22..29</sub></td><td><sub>acc + step, 4 bytes, back to the block RAM; the modulation (feedback, FM or 0); the phase</sub></td><td><sub>8</sub></td></tr>
<tr><td><sub>30..43</sub></td><td><sub>att = level × 8; the new level (attack or decay); att + TL × 32 + KSL × 8 + tremolo × 8 + log-sine</sub></td><td><sub>14</sub></td></tr>
<tr><td><sub>44..50</sub></td><td><sub>wait for the table ROM; 2<sup>x</sup> to the DSP; wait for the DSP; the output and its sign</sub></td><td><sub>7, 3 of them waits</sub></td></tr>
</table>

48 steps do work and 3 wait. The table holds 64 words: the slot's 51, then the tail's own 13 (the clamp, the timers). The tail starts with the slot's steps 0..11, the mix, so they are not there twice. 64 words is LUT ROM, not a block RAM. The estimate of 35 left out the copies (the last output, the phase step and the level go through TMP), the DSP's loads, and the waits for the ROM and the DSP.

**The DSP is the shifter.** Its A side takes a byte a step from the adder; its B side is a power of two, or MULT × 2 for the phase step:

<table>
<tr><th><sub>Use</sub></th><th><sub>A</sub></th><th><sub>B</sub></th><th><sub>Bytes taken</sub></th></tr>
<tr><td><sub>the phase step</sub></td><td><sub>f ± vibrato</sub></td><td><sub>MULT × 2 &lt;&lt; (block + 5)</sub></td><td><sub>1..3: acc, 7 bits up</sub></td></tr>
<tr><td><sub>the feedback</sub></td><td><sub>y<sub>1</sub> + y<sub>2</sub></sub></td><td><sub>2<sup>FB + 7</sup>, or 0</sub></td><td><sub>2, 3</sub></td></tr>
<tr><td><sub>the attack</sub></td><td><sub>level × 8</sub></td><td><sub>2<sup>shift + 1</sup></sub></td><td><sub>1, 2, inverted: −(level &gt;&gt; k) − 1</sub></td></tr>
<tr><td><sub>the exponent</sub></td><td><sub>2<sup>x</sup> × 2</sub></td><td><sub>2<sup>16 − shift</sup>, or 0 when silent</sub></td><td><sub>2, 3</sub></td></tr>
</table>

**What stays parallel.** Sums of a few bits stay where part 11 had them: the envelope's rate (7 bits), KSL's base, the timers. One more source on the byte bus costs about 8 LUTs. A 7-bit adder costs about 4.

## LUT RAM for the operands

The adder's A side is TMP (the scratch bytes) or MIX (the four mix sums). Each is 16 × 8 of LUT RAM: two RAM16SDP4. The step table gives the address, so the RAM's read is the operand multiplexer. The same two files built from flops, with a 16-to-1 byte multiplexer each (Yosys `synth_gowin`):

<table>
<tr><th><sub>TMP + MIX</sub></th><th><sub>LUT</sub></th><th><sub>MUX2</sub></th><th><sub>Registers</sub></th><th><sub>RAM16SDP4</sub></th></tr>
<tr><td><sub>LUT RAM (this part)</sub></td><td><sub>0</sub></td><td><sub>0</sub></td><td><sub>0</sub></td><td><sub>4</sub></td></tr>
<tr><td><sub>flops and multiplexers</sub></td><td><sub>331</sub></td><td><sub>148</sub></td><td><sub>256</sub></td><td><sub>0</sub></td></tr>
</table>

The B side cannot do this. Its 25 sources are flops and RAM outputs that exist anyway, so it stays a multiplexer: the largest single block of the chip.

## The write log

The sweep runs from clock 70 to 1930 of the 2176. A host write that lands mid-sweep would reach half the operators. So [`opl3b_log.sv`](opl3-serial/opl3b_log.sv) keeps the writes in a FIFO of 64 in LUT RAM. At a frame's start it marks its tail, and replays up to the mark, a write a clock:

<table>
<tr><th><sub>Clocks of a frame</sub></th><th><sub>What</sub></th></tr>
<tr><td><sub>0</sub></td><td><sub><code>sample_valid</code>: the last sweep's A, B, C, D; the log marks its tail</sub></td></tr>
<tr><td><sub>1..66</sub></td><td><sub>the last frame's writes go into the registers</sub></td></tr>
<tr><td><sub>70..1930</sub></td><td><sub>36 slots of 51 clocks, then the tail: the last mix, the clamp, the timers</sub></td></tr>
</table>

A write in frame f goes in at frame f + 1, and its first sample comes out at the start of frame f + 2: one sample later than part 11. The benches learn it: the pin bench compares at lags 0 and −1 (part 11: 1 and 0); the chip bench takes Nuked's B and D one sample back. The VGM player sends at most 32 writes a sample, half the log.

## Against Nuked-OPL3

Part 7's chip bench with this chip's frame, [`tb_opl3b_chip`](2.sim/tb_opl3b_chip.sv): random writes, A, B, C, D and all 36 operators every sample. The pin bench, [`tb_lab_19_12`](2.sim/tb_lab_19_12.sv): the test tune, every sample, section by section, as [`baseline.txt`](2.sim/baseline.txt). Both fail at once on a hang: no sample in two sample times.

## Planted bugs

<img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail.

<table>
<tr><th><sub>Bug (a changed copy of the block)</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>the carry dropped between acc's bytes 0 and 1: <code>opl3b_pkg.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_opl3b_chip</code>: 109 857 output errors, 119 563 operator errors</sub></td></tr>
<tr><td><sub>a wrong scratch address: acc's byte 2 adds the step's byte 1: <code>opl3b_pkg.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_opl3b_chip</code>: 369 785 output errors, 2 280 078 operator errors</sub></td></tr>
<tr><td><sub>the log replays up to its tail, not the frame's mark: writes land mid-sweep: <code>opl3b_log.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_opl3b_chip</code>: 361 594 output errors, 1 794 436 operator errors</sub></td></tr>
<tr><td><sub>4-op routing: operator 4 without FM when only one CNT is set: <code>opl3b_core.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_opl3b_chip</code>: 78 215 output errors, 45 531 operator errors</sub></td></tr>
<tr><td><sub>the table ROM read every clock: the exponent's word lasts one step, not two (an older version): <code>opl3b_core.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_opl3b_chip</code>: 365 562 output errors, 1 976 987 operator errors</sub></td></tr>
</table>

Not caught: the sweep started at clock 36, while the log still drains (`START = DRAIN / 2`). `tb_opl3b_chip` sends at most 4 writes a sample, in by clock 11; the VGM player 32 at most, in by clock 35. A full log (64) would catch it.

## Size

The whole build on the Tang Nano 20K, with its VGM player and I2S:

<table>
<tr><th><sub>Tool</sub></th><th><sub>Part 11 (35 MHz)</sub></th><th><sub>Part 12 (108 MHz)</sub></th></tr>
<tr><td><sub>Gowin: logic (LUT, ALU; ROM16)</sub></td><td><sub>1308 (1034, 226)</sub></td><td><sub>1562 (1135, 142; 93)</sub></td></tr>
<tr><td><sub>Gowin: RAM16, registers</sub></td><td><sub>8, 657</sub></td><td><sub>32, 774</sub></td></tr>
<tr><td><sub>Gowin: block RAMs, DSP</sub></td><td><sub>4, ½</sub></td><td><sub>3, ½</sub></td></tr>
<tr><td><sub>Gowin: Fmax</sub></td><td><sub>89.3 MHz at 35 ✅</sub></td><td><sub>108.6 MHz at 108 ✅</sub></td></tr>
<tr><td><sub>Apicula: LUT4, ALU</sub></td><td><sub>1693, 546</sub></td><td><sub>1932, 452</sub></td></tr>
<tr><td><sub>Apicula: DFF, RAM16SDP4</sub></td><td><sub>721, 8</sub></td><td><sub>1004, 32</sub></td></tr>
<tr><td><sub>Apicula: block RAMs, DSP; Fmax</sub></td><td><sub>4, ½; 50.1 MHz at 35 ✅</sub></td><td><sub>3, ½; 62.1 MHz at 108 ❌</sub></td></tr>
</table>

One block RAM of each build is the board's: the test tune. **Block RAMs.** The chip needs two: the registers with the state (2048 bytes), the tables. Part 11 needs three. The step table (64 × 35) and the write log (64 × 17) are 64 deep: LUT memory, by [lab 19's rule](../README.md) (64 words or fewer). Both tools put them in blocks on their own, so the RTL says it: `rom_style` and `ram_style` for Yosys, `syn_romstyle` and `syn_ramstyle` for Gowin EDA, as part 11's LUT RAMs do. What each step cost:

<table>
<tr><th><sub>The whole build</sub></th><th><sub>Gowin: block RAMs; logic (LUT, ALU; ROM16); RAM16</sub></th><th><sub>Apicula: block RAMs; LUT4; RAM16SDP4</sub></th></tr>
<tr><td><sub>a 128-word step table; the log in two halves of 64</sub></td><td><sub>5; 1262 (1073, 117); 12</sub></td><td><sub>5; 1602; 12</sub></td></tr>
<tr><td><sub>a 64-word step table; the log a FIFO of 64</sub></td><td><sub>5; 1256 (1042, 142); 12</sub></td><td><sub>4; 1809; 32</sub></td></tr>
<tr><td><sub>the log in LUT RAM</sub></td><td><sub>4; 1433 (1099, 142); 32</sub></td><td><sub>4; 1809; 32</sub></td></tr>
<tr><td><sub>the step table in LUTs</sub></td><td><sub>3; 1562 (1135, 142; 93); 32</sub></td><td><sub>3; 1932; 32</sub></td></tr>
</table>

Gowin counts a RAM16 as 6 logic cells. Each block saved costs about 130 to 180 of them. Past 64 words, a block wins; here the rule picks LUTs.

The chip alone (Gowin, by module): about 1042 logic in part 11 (869 LUT, 173 ALU), 1153 here (966 LUT, 94 ALU, 93 ROM16), and 24 RAM16. **The estimate was 500 to 650: refuted.** The ALUs halved; the LUTs grew. Where they go, from Yosys with one part of the core taken out at a time (core: 807 LUT):

<table>
<tr><th><sub>Part of <code>opl3b_core</code></sub></th><th><sub>LUTs it costs, about</sub></th></tr>
<tr><td><sub>the byte bus, with the operator's fields that only it reads</sub></td><td><sub>305</sub></td></tr>
<tr><td><sub>the step table, 64 × 35 in LUTs</sub></td><td><sub>105</sub></td></tr>
<tr><td><sub>the step decode: the operator's choices on the step's word (modulation, attack or decay, the mix weights)</sub></td><td><sub>100</sub></td></tr>
<tr><td><sub>the envelope's rate, KSL, its step</sub></td><td><sub>55</sub></td></tr>
<tr><td><sub>the mix weights, the modulation's source</sub></td><td><sub>20</sub></td></tr>
<tr><td><sub>the DSP's B: v &lt;&lt; e</sub></td><td><sub>30</sub></td></tr>
<tr><td><sub>the drums' phases; the waveforms' addresses</sub></td><td><sub>30; 25</sub></td></tr>
</table>

Part 11's adders were never the cost: an ALU is one cell a bit. The operator's own logic (rates, KSL, waveforms, drums, routing) does not fold, and the narrow adder needs a wide multiplexer in front. What this part buys is the clock: 108 MHz, part 8's eduSOC clock, with no multicycle paths. **Apicula** misses 108 MHz: its worst path is the operator's register offset and channel, from the slot number, in one clock.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-17:

<table>
<tr><th><sub>Check</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>Verilator lint (<code>-Wall</code>): the chip, the board</sub></td><td><sub>clean</sub></td></tr>
<tr><td><sub><code>tb_opl3b_chip</code>, Verilator</sub></td><td><sub>✅ 100 000 samples, 399 998 output checks, 3 599 964 operator checks, 0 errors; rhythm mode in half, a 4-op pair in nearly all, OPL2 mode in half</sub></td></tr>
<tr><td><sub><code>tb_lab_19_12</code>, Verilator, all 9.5 s</sub></td><td><sub>✅ 472 530 samples, 603 register writes; every section 0 differ, as <code>baseline.txt</code>; 472 528 frames at the pins, 0 errors</sub></td></tr>
<tr><td><sub><code>tb_opl3b_chip</code> and <code>tb_lab_19_12</code>, JanusHDL <code>--strict --xprop merge</code>: 500 samples; the first 1100</sub></td><td><sub>✅ <code>tb_opl3b_chip</code>: 1998 checks, 0 errors; <code>tb_lab_19_12</code>: 1098 frames, 0 errors</sub></td></tr>
<tr><td><sub>Icarus</sub></td><td><sub>not run: both benches call Nuked-OPL3 through DPI-C, which Icarus lacks</sub></td></tr>
<tr><td><sub>Gowin, timing</sub></td><td><sub>met: 108 MHz, Fmax 108.6 MHz; no latches</sub></td></tr>
<tr><td><sub>Apicula, timing</sub></td><td><sub>❌ 108 MHz, Fmax 62.1 MHz</sub></td></tr>
</table>

**Status:** simulated; board test pending.

**Later:** this chip is to become `2.rtl/1.lib/audio/opl3.CHILIs8` in the common IP library, next to part 11's `opl3.CHILI`.

## Listen

Three videos of the whole test tune, stereo, 49 632 Hz. The RTL, Nuked-OPL3, and the difference × 256, silent where the two are bit-exact:

<!-- lab19_12-rtl.mp4 -->

<!-- lab19_12-nuked.mp4 -->

<!-- lab19_12-diff.mp4 -->

On the board: `openFPGALoader -b tangnano20k 1.gowin/impl/pnr/lab_19_12.fs`.

## Try it yourself

1. Move step 44's wait after step 45. Which bench fails, and in which operator first?
2. Make the scratch files flops (`opl3b_lutram.sv`) and build. How many LUTs does the chip gain?
3. Give the log 32 entries. Does the test tune still pass? Which write would be lost first?

## Build and run

Simulation (WSL or Linux; [Verilator](https://verilator.org) 5, `g++`, Python 3):

```sh
bash 2.sim/run-sim.sh                          # lint, tb_opl3b_chip, then all 9.5 s in Verilator (20 min)
SIMS=janushdl bash 2.sim/run-sim.sh            # JanusHDL: 500 random samples, the first 1100 samples
```

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                            # -> impl/pnr/lab_19_12.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_19_12.fs

bash 3.apicula/run-apicula.sh                  # -> 3.apicula/build/lab_19_12.fs; misses 108 MHz
```

**Licenses:** [`opl3b_regs.sv`](opl3-serial/opl3b_regs.sv), [`opl3b_core.sv`](opl3-serial/opl3b_core.sv) and the chip's top, [`opl3.sv`](opl3-serial/opl3.sv), derive from opl3_fpga by way of part 11: LGPL-3.0-or-later. [`opl3b_pkg.sv`](opl3-serial/opl3b_pkg.sv), [`opl3b_ram.sv`](opl3-serial/opl3b_ram.sv), [`opl3b_lutram.sv`](opl3-serial/opl3b_lutram.sv), [`opl3b_log.sv`](opl3-serial/opl3b_log.sv), the board's top, benches and scripts: BSD-3-Clause.

[Next: 20. Videosprites >](../../20.videosprites/README.md)<!-- nav -->

-----------
#### End-of-Document
