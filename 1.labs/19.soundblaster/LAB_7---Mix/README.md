[< Prev: Soundblaster lab 6: the operator, FM, feedback, 4-op, rhythm](../LAB_6---Operator/README.md) · [Back to **Soundblaster**](../README.md) · [Next: Soundblaster lab 8: eduSOC, a Sound Blaster Pro 2 >](../LAB_8---eduSOC/README.md)<!-- nav -->

# Soundblaster lab 7: the channels, the mix, 49.716 kHz

Part 6 made one operator for all 36. This step reads each slot's registers, runs the 36 slots back to back, and sums them into the chip's four outputs. The last two upstream blocks go: every line of the chip is ours now. And it is exact: every sample of the test tune, on all four outputs, matches Nuked-OPL3.

<div align="center">
  <img alt="lab_19_7: the chip, every block ours. opl3_host_if, opl3_regs (chip-wide, C0's outputs and CNT), opl3_op_regs (20..F5 and A0..C8 in LUT RAMs, by slot; the keys), opl3_operator (part 6), opl3_mix (once, twice or not; to A, B, C, D by C0; 36 summed, clamped), four 16-bit outputs. opl3_strobes: sample_en every 704 clocks, then 36 slots of 2 clocks. A sample: the chip takes B and D after slot 14, A and C after slot 32; slots 15 to 32 count on B and D with the sample before's output, slots 33 to 35 on all four. How often an operator counts: 2-op, 4-op pair, drums. Fixed here: four outputs each clamped; the mix delay; a key is a B0 write; NTS from a channel's next frequency write" width="100%" src="../0.doc/lab19-mix.png">
</div>

## A sample, slot by slot

[`opl3_strobes`](../0.common/opl3/opl3_strobes.sv) (part 2) gives a sample strobe every 704 clocks, 49 715.909 Hz. With `SLOT_CLKS` 2 it also gives the 36 slots, back to back, in the first 72 clocks. The operator needs exactly that: its FM input is the output of the slot 3 before, 6 clocks earlier. The rest of the sample, 632 clocks, the chip waits.

Upstream's `control_operators` did the same with a state machine, a delay counter and three delay lines. Here the sweep is a counter, and the slot number is the operator's name: `slot_op()` turns slot 20 into bank 1, operator 2.

## The registers, by slot

[`opl3_op_regs.sv`](../0.common/opl3/opl3_op_regs.sv) keeps what each operator and channel reads, and hands one slot all of it at its p0, as part 6's `op_regs_t`:

<table>
<tr><th><sub>What</sub></th><th><sub>Registers</sub></th><th><sub>Kept in</sub></th></tr>
<tr><td><sub>an operator's</sub></td><td><sub>20..35, 40..55, 60..75, 80..95, E0..F5</sub></td><td><sub>five LUT RAMs, 64 words: {bank, offset}</sub></td></tr>
<tr><td><sub>a channel's note, FB</sub></td><td><sub>A0..A8, B0..B8, C0..C8 bits 3..1</sub></td><td><sub>three LUT RAMs, 64 words: {bank, channel}</sub></td></tr>
<tr><td><sub>a channel's key, its NTS</sub></td><td><sub>B0..B8 bit 5; 08 bit 6</sub></td><td><sub>18 flops each</sub></td></tr>
<tr><td><sub>outputs, CNT; the chip-wide</sub></td><td><sub>C0..C8, BD, 104, 105</sub></td><td><sub><code>opl3_regs</code>, part 2</sub></td></tr>
</table>

**A RAM has no reset.** After the reset, `opl3_op_regs` writes 0 into every word, one a clock, 64 clocks. The real chip's IC pin clears its registers the same way.

**A 4-op pair** plays its first channel's note: channel c + 3's operators read channel c's A0 and B0.

**The key is an event.** A B0 write keys its channel's two operators on or off. A pair's first channel keys all four, and a write to its second channel keys none. A later 104 write leaves the keys as they are. Upstream read the key from the register each slot: change 104 while a note plays, and the note jumps.

## The mix

[`opl3_mix.sv`](../0.common/opl3/opl3_mix.sv) adds each operator to the outputs as it leaves the pipeline, 6 clocks after its p0:

<table>
<tr><th><sub>Channel</sub></th><th><sub>How often each operator counts</sub></th><th><sub>Routed by</sub></th></tr>
<tr><td><sub>2-op</sub></td><td><sub>the second; the first too when CNT is 1</sub></td><td><sub>its own C0</sub></td></tr>
<tr><td><sub>4-op pair</sub></td><td><sub>by both CNTs: the chains of part 6</sub></td><td><sub>the second channel's C0</sub></td></tr>
<tr><td><sub>drums</sub></td><td><sub>each twice; the bass drum's first never</sub></td><td><sub>its own C0</sub></td></tr>
</table>

C0 bits 4 to 7 send a channel to A, B, C, D. Each output sums its 36 terms in 20 bits, then clamps to 16. **A Sound Blaster wires only A and B**, left and right: the card has one two-channel DAC. C and D are a second pair, for four speakers. The board plays A + B, as before.

**The chip's timing.** The YMF262 does not wait for slot 35. It takes B and D right after slot 14, and A and C after slot 32. So the slots after those are a sample late on that side:

<table>
<tr><th><sub>Slots</sub></th><th><sub>On A and C</sub></th><th><sub>On B and D</sub></th></tr>
<tr><td><sub>0..14</sub></td><td><sub>this sample's output</sub></td><td><sub>this sample's</sub></td></tr>
<tr><td><sub>15..32</sub></td><td><sub>this sample's</sub></td><td><sub>the sample before's</sub></td></tr>
<tr><td><sub>33..35</sub></td><td><sub>the sample before's</sub></td><td><sub>the sample before's</sub></td></tr>
</table>

Slots 15 to 17 are the carriers of channels 6, 7 and 8, the drums in rhythm mode; 18 to 35 are bank 1. Each of slots 15 to 35 keeps its last output in a 32 × 13 LUT RAM, and the late side takes that one. Nuked-OPL3 models it as `OPL_QUIRK_CHANNELSAMPLEDELAY`. You won't hear a sample, 20 µs; the bench sees every one.

## Against Nuked-OPL3

**The chip alone.** `tb_opl3_chip` writes random registers over the host bus into `opl3`, and into a second Nuked chip. Every sample it checks all four outputs and the 36 operators. 100 000 samples, 399 998 output checks, 3 600 000 operator checks: 0 errors. Rhythm mode, 4-op pairs, OPL2 mode, every C0 routing. A watchdog fails the run when no sample comes in two sample times: a hang fails at once, not at the timeout.

**The chip, from its pins.** Every section of the test tune is exact now, on all four outputs:

<table>
<tr><th><sub>Section</sub></th><th><sub>Part 6: differ</sub></th><th><sub>Part 7: differ</sub></th><th><sub>Why</sub></th></tr>
<tr><td><sub>init to 4op (7 sections)</sub></td><td><sub>0</sub></td><td><sub>0</sub></td><td><sub>✅ exact</sub></td></tr>
<tr><td><sub>outputs</sub></td><td><sub>8 949</sub></td><td><sub>0</sub></td><td><sub>✅ A alone, not A + C</sub></td></tr>
<tr><td><sub>rhythm</sub></td><td><sub>25 755</sub></td><td><sub>0</sub></td><td><sub>✅ the mix delay</sub></td></tr>
<tr><td><sub>opl2</sub></td><td><sub>6 763</sub></td><td><sub>0</sub></td><td><sub>✅ the mix delay</sub></td></tr>
<tr><td><sub>sevdalinka</sub></td><td><sub>7 046</sub></td><td><sub>0</sub></td><td><sub>✅ the mix delay</sub></td></tr>
<tr><td><sub><b>all</b></sub></td><td><sub><b>48 513</b></sub></td><td><sub><b>0</b></sub></td><td><sub>bit-exact</sub></td></tr>
</table>

## Fixed here

Upstream differs from Nuked in four more places. The chip bench caught the first two; `tb_opl3_chip` the last two:

<table>
<tr><th><sub>Upstream (opl3_fpga at 93f8bcb)</sub></th><th><sub>Nuked, and ours</sub></th></tr>
<tr><td><sub><b>The outputs.</b> <code>channels.sv</code>: A + C on the left, B + D on the right, clamped once</sub></td><td><sub>four outputs, each clamped; a Sound Blaster plays A and B</sub></td></tr>
<tr><td><sub><b>The mix's timing.</b> every slot of the same sample</sub></td><td><sub>B, D after slot 14; A, C after slot 32 (above)</sub></td></tr>
<tr><td><sub><b>The key.</b> <code>control_operators.sv</code>: read from B0 each slot; a pair's from its first channel</sub></td><td><sub>set by the B0 write; a later 104 write leaves it</sub></td></tr>
<tr><td><sub><b>NTS.</b> read each slot</sub></td><td><sub>a channel takes it at its A0 or B0 write, channels 3..5 also at a 104 write</sub></td></tr>
</table>

The last two are Nuked's view of the chip: it works out a key and a key scale when a register is written, not every slot. Nobody has measured a real YMF262 on this; we follow the golden model.

## Planted bugs

<img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail.

<table>
<tr><th><sub>Bug (a changed copy of the block)</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>no mix delay: <code>opl3_mix.sv</code>, every slot on time on both sides</sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_opl3_chip</code>: 259 915 output errors, 0 operator errors</sub></td></tr>
<tr><td><sub>a pair keyed as upstream, from its first channel; any B0 write keys its own: <code>opl3_op_regs.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_opl3_chip</code>: 310 107 output errors, 761 090 operator errors</sub></td></tr>
</table>

## Size

Gowin EDA and Apicula, the whole chip on the Tang Nano 20K:

<table>
<tr><th><sub>Tool</sub></th><th><sub>Upstream (part 1)</sub></th><th><sub>Part 6</sub></th><th><sub>Part 7</sub></th></tr>
<tr><td><sub>Gowin: logic (LUT, ALU)</sub></td><td><sub>1931 (333 ALU)</sub></td><td><sub>2281 (1334, 299)</sub></td><td><sub>2305 (1348, 237)</sub></td></tr>
<tr><td><sub>Gowin: RAM16, registers</sub></td><td><sub>57, 931</sub></td><td><sub>108, 734</sub></td><td><sub>120, 675</sub></td></tr>
<tr><td><sub>Gowin: block RAMs; Fmax at 35 MHz</sub></td><td><sub>6; 61.1 MHz</sub></td><td><sub>2; 54.1 MHz</sub></td><td><sub>2; 58.6 MHz ✅</sub></td></tr>
<tr><td><sub>Apicula: LUT4, ALU</sub></td><td><sub>3185, 616</sub></td><td><sub>3382, 638</sub></td><td><sub>2886, 640</sub></td></tr>
<tr><td><sub>Apicula: DFF, RAM16SDP4</sub></td><td><sub>1411, 82</sub></td><td><sub>1406, 106</sub></td><td><sub>1354, 110</sub></td></tr>
<tr><td><sub>Apicula: block RAMs; Fmax at 35 MHz</sub></td><td><sub>5; 38.3 MHz</sub></td><td><sub>2; 42.2 MHz</sub></td><td><sub>2; 42.4 MHz ✅</sub></td></tr>
</table>

Against part 6: Apicula 493 LUT4 and 52 flops fewer; Gowin 59 registers fewer, 24 logic more, with 12 more RAM16 (the RAMs of every register, by slot). Two upstream files go (`control_operators`, `channels`), with the state machine, its delay lines and the multi-bank RAM blocks. The critical path is ours now, both tools. In Gowin it ran from the slot counter through the operator's name, its channel and the 4-op pair to the note's RAM and the phase's first stage: 48.4 MHz. A register after `slot_op()` cut it in two: the name is ready a clock early, and the sweep starts a clock later. 58.6 MHz now, the same samples.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-17:

<table>
<tr><th><sub>Check</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>Verilator lint (<code>-Wall</code>): the chip and the board, all ours</sub></td><td><sub>clean</sub></td></tr>
<tr><td><sub>eduBOS5 lint (<code>run-lint.sh</code>), parts 2 to 7: upstream as is waived by path, its changed copies checked in full</sub></td><td><sub>✅ 0 findings</sub></td></tr>
<tr><td><sub>LintCrux, lab 19 part 7, as a trial (not in CI: the OPL3 labs hold upstream files)</sub></td><td><sub>0 findings in our files; 87 in upstream <code>opl3_pkg.sv</code>, its <code>`timescale</code> and untyped parameters</sub></td></tr>
<tr><td><sub><code>tb_opl3_chip</code>, Verilator</sub></td><td><sub>✅ 100 000 samples, 399 998 output checks and 3 600 000 operator checks, 0 errors; rhythm mode in half, a 4-op pair in nearly all, OPL2 mode in half</sub></td></tr>
<tr><td><sub><code>tb_lab_19_7</code>, Verilator, all 9.5 s</sub></td><td><sub>✅ 472 530 samples, 603 register writes; every section 0 differ, as <code>baseline.txt</code>; 472 528 frames at the pins, 0 errors; <code>lab19_7.wav</code></sub></td></tr>
<tr><td><sub><code>tb_opl3_chip</code> and <code>tb_lab_19_7</code>, JanusHDL <code>--strict --xprop merge</code>: 500 samples; the first 1100 samples</sub></td><td><sub>✅ <code>tb_opl3_chip</code>, as Verilator; ✅ <code>tb_lab_19_7</code>: 1098 frames at the pins, 0 errors, as <code>baseline.txt</code></sub></td></tr>
<tr><td><sub>Gowin, timing</sub></td><td><sub>met: 35 MHz, Fmax 58.6 MHz (part 6: 54.1); 2305 logic, 120 RAM16, 675 registers, no latches; 2 block RAMs; half a DSP block</sub></td></tr>
<tr><td><sub>Apicula, timing</sub></td><td><sub>met: 35 MHz, Fmax 42.4 MHz (part 6: 42.2)</sub></td></tr>
</table>

**Status:** simulated; board test pending.

**Upstream's changed files left:** none. One upstream file stays: `opl3_pkg.sv`, the package, with part 1's two clock constants. Our host bus takes its write type, and parts 2 to 6 share that bus.

## Listen

Three videos of the whole test tune, stereo, 49 716 Hz. The RTL:

https://github.com/user-attachments/assets/d20b8ce2-2607-43b1-87db-c8a0fd26bf1f

Nuked-OPL3, the golden model:

https://github.com/user-attachments/assets/1752f4d5-e262-4585-a797-11275de9fad8

The difference × 256, silent where the two are bit-exact:

https://github.com/user-attachments/assets/68763820-dfc5-43c5-b44a-e8297f7fbde1

The difference is silent from start to end: the RTL is Nuked, sample for sample. On the board: `openFPGALoader -b tangnano20k 1.gowin/impl/pnr/lab_19_7.fs`.

## Try it yourself

1. Send a channel to C only (C0 bit 6). Why is the board silent, and what would a four-speaker card do?
2. Play a note on channel 0 and the same on channel 6. Which one reaches the right side a sample later, and why can't you hear it?
3. Pair channels 0 and 3, key channel 0, then clear 104. Does the note stop? What did upstream do?

## Build and run

Simulation (WSL or Linux; [Verilator](https://verilator.org) 5, `g++`, Python 3):

```sh
bash 2.sim/run-sim.sh                 # lint, tb_opl3_chip, then all 9.5 s in Verilator (7 min)
SIMS=janushdl bash 2.sim/run-sim.sh   # JanusHDL: 500 random samples, the first 1100 samples
TRACE=1 bash 2.sim/run-sim.sh         # also lab19_7.csv: every sample of both
```

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                   # -> impl/pnr/lab_19_7.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_19_7.fs

cd ..
bash 3.apicula/run-apicula.sh                         # -> 3.apicula/build/lab_19_7.fs
```

**Licenses:** [`opl3_op_regs.sv`](../0.common/opl3/opl3_op_regs.sv), [`opl3_mix.sv`](../0.common/opl3/opl3_mix.sv) and the chip's top derive from opl3_fpga: LGPL-3.0-or-later. The board's top, benches and scripts: BSD-3-Clause.

[Next: Soundblaster lab 8: eduSOC, a Sound Blaster Pro 2 >](../LAB_8---eduSOC/README.md)<!-- nav -->

-----------
#### End-of-Document
