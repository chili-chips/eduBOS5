[< Prev: Soundblaster lab 10: the exact clock](../LAB_10---ExactClock/README.md) · [Back to **Soundblaster**](../README.md) · [Next: 20. Videosprites >](../../20.videosprites/README.md)<!-- nav -->

# Soundblaster lab 11: the small OPL3

Part 7's chip works, but it is big: 2305 logic, 120 RAM16. Too much to drop into every app that wants FM music. This part folds it. The same samples, bit for bit; the same pins and registers, so part 8's card and part 9's game take it as it is. About half the logic, at eduSOC's 108 MHz, one clock, no multicycle paths.

<div align="center">
  <img alt="lab_19_11: the small OPL3. opl3_host_if, opl3_regs and opl3_timers from part 2; opl3s_regs: 20..F5 and A0..C8 in one block RAM, 4 bytes a word, the keys and NTS in flops; opl3s_op: one datapath, 4 steps a slot, the state in one block RAM, one 15-bit adder for the attenuation, one table port, two DSPs: the phase step, the feedback shift; the operator decoded into flops; opl3s_mix: a ring of 4 sums, one 20-bit adder, the term in a flop first. One operator takes three slots: R its reads, C its sums and tables, M the mix. A sample: 38 slots of 4 steps, then host writes go in. Why 4 steps: the card's write window" width="100%" src="../0.doc/lab19-small.png">
</div>

## What you learn

- **Fold a datapath in time:** one adder does four sums, one step each.
- **Move state into block RAM:** what part 7 kept in 120 LUT RAMs fits in two block RAMs.
- **What folding costs:** a multiplexer is about a LUT per bit. Sharing a 4-bit adder costs more than it saves. Share only wide units, or units that need no new multiplexer.
- **Keep the contract:** the same samples, the same register map, the same moment a write takes effect.
- **Meet timing by moving work, not by adding clocks:** decode into flops a step early, add the vibrato a step later, put the mix's term in a flop. Every path fits one 108 MHz clock.

## What moved where

<table>
<tr><th><sub>Part 7</sub></th><th><sub>Part 11</sub></th><th><sub>Why it is smaller</sub></th></tr>
<tr><td><sub>registers by slot: 8 LUT RAMs of 64 words</sub></td><td><sub><a href="../../../2.rtl/1.lib/audio/opl3.CHILI/opl3s_regs.sv"><code>opl3s_regs</code></a>: one block RAM, 192 words of 4 bytes</sub></td><td><sub>no LUT RAM; a byte write per register</sub></td></tr>
<tr><td><sub>phase, envelope, feedback, the last outputs: 5 LUT RAMs</sub></td><td><sub>one block RAM: a phase-and-envelope word and an output word per slot</sub></td><td><sub>whole-word writes: no byte enables</sub></td></tr>
<tr><td><sub>attenuation: 4 adders</sub></td><td><sub>one 15-bit adder, a term a step</sub></td><td><sub>the terms come from flops that are there anyway</sub></td></tr>
<tr><td><sub>mix: 4 adders of 20 bits</sub></td><td><sub><a href="../../../2.rtl/1.lib/audio/opl3.CHILI/opl3s_mix.sv"><code>opl3s_mix</code></a>: a ring of 4 sums past one adder</sub></td><td><sub>a ring needs no multiplexer: the sum it needs is always in front</sub></td></tr>
<tr><td><sub>phase: a barrel shifter, then the multiplier</sub></td><td><sub>f × (MULT × 2 &lt;&lt; block) on the DSP block</sub></td><td><sub>the shift goes into the small operand, 12 bits</sub></td></tr>
<tr><td><sub>feedback: a barrel shifter</sub></td><td><sub>a second DSP: x &gt;&gt;&gt; s is (x × 2<sup>8 − s</sup>) &gt;&gt;&gt; 8</sub></td><td><sub>about 40 logic less; the DSP is there, half used</sub></td></tr>
<tr><td><sub>the operator's channel, pair, drum: logic on the slot number</sub></td><td><sub>the channel in a flop, next to the register offset; the rest decoded from it at R0</sub></td><td><sub>every later step reads flops: the slot number's logic left the 108 MHz paths</sub></td></tr>
</table>

The phase step is part 7's, `(f << block >> 1) × MULT × 2 >> 1`. Shift MULT instead of f, and drop f's lowest bit for block 0 (part 7's `>> 1`): `f × (MULT × 2 << block)` is the same product, times 2, with no shifter in front.

## One slot, 4 steps

[`opl3.sv`](../../../2.rtl/1.lib/audio/opl3.CHILI/opl3.sv) runs 38 slots of 4 steps after each sample strobe. In slot s, operator s is in **R** (its reads), operator s − 1 in **C** (its sums and tables), operator s − 2 in **M** (the mix). Each unit has one job a step:

<table>
<tr><th><sub>Step</sub></th><th><sub>R: register RAM</sub></th><th><sub>R: the math</sub></th><th><sub>C</sub></th><th><sub>M</sub></th></tr>
<tr><td><sub>0</sub></td><td><sub>read 20..80</sub></td><td><sub>read the state</sub></td><td><sub>new level, new phase; att + tremolo; read the log-sine</sub></td><td><sub>add to A</sub></td></tr>
<tr><td><sub>1</sub></td><td><sub>read channel X: A0, B0, C0</sub></td><td><sub>take the word, the state; read the last outputs</sub></td><td><sub>write the state; att + log-sine</sub></td><td><sub>add to B</sub></td></tr>
<tr><td><sub>2</sub></td><td><sub>read channel Y: C0</sub></td><td><sub>env rate, KSL; F-number, vibrato, MULT; the feedback; att = level + TL</sub></td><td><sub>read 2<sup>x</sup>; read the output a sample ago</sub></td><td><sub>add to C; write this output and the last</sub></td></tr>
<tr><td><sub>3</sub></td><td><sub>read E0</sub></td><td><sub>env step; f = F-number ± vibrato, f × M; FM and the drums: the phase; att + KSL; the mix weights</sub></td><td><sub>the output: 2<sup>−att</sup>, its sign</sub></td><td><sub>add to D</sub></td></tr>
</table>

Step 0 also decodes the operator into flops: its channels X and Y, its pair, its drum, its side in the mix. X is the channel the note comes from, Y the one whose C0 routes it: both the operator's own, except in a 4-op pair. **FM** takes the output of the operator 3 slots back; its C3 was two slots ago, so it waits in one flop. **The late side** (part 7: B and D after slot 14, A and C after slot 32) reads the slot's output word, written a sample ago. **The mix** takes each term into a flop first, then adds it a step later: A, B, C and D come 2 steps after slot 37.

**The attenuation** is part 7's sum, `sine + 8 × (level + 4 × TL + KSL + tremolo)`, one term a step in one 15-bit register. It never truncates: the largest is 12 199.

## Why 4 steps, not 60

At 108 MHz a sample has 2176 clocks: 60 a slot if the sweep took the whole sample. It can't. Nuked-OPL3 takes each register write between two samples. The card (part 8) holds a data write until 380 steps after the chip's sample; a write must land before the next sweep reads its register:

<table>
<tr><th><sub>Steps of 544 (part 8)</sub></th><th><sub>Part 7</sub></th><th><sub>Part 11</sub></th></tr>
<tr><td><sub>the sweep</sub></td><td><sub>0..78</sub></td><td><sub>0..154</sub></td></tr>
<tr><td><sub>writes may start</sub></td><td><sub>79..458</sub></td><td><sub>155..534</sub></td></tr>
<tr><td><sub>margin to the next sweep</sub></td><td><sub>85</sub></td><td><sub>9</sub></td></tr>
</table>

4 steps a slot is as slow as the window allows. A longer sweep needs a write log and one sample of delay (see [Tried, not kept](#tried-not-kept)).

**Part 10** (288 steps a sample) takes it with a write window of 124 steps ([`sb_fm_cdc.sv`](../LAB_10---ExactClock/1.gowin/src/sb_fm_cdc.sv)): the sweep takes 155, and 9 are left to the next one, as in part 8.

## Against Nuked-OPL3

Part 7's benches, unchanged: [`tb_opl3_chip`](../LAB_7---Mix/2.sim/tb_opl3_chip.sv) (random writes, A, B, C, D and all 36 operators every sample) and the pin bench with the test tune ([`tb_lab_19_11`](2.sim/tb_lab_19_11.sv)). Both fail at once on a hang: no sample in two sample times. Part 8's, unchanged: [part 8](../LAB_8---eduSOC/README.md)'s card carries this chip.

## Planted bugs

<img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail.

<table>
<tr><th><sub>Bug (a changed copy of the block)</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>FM a slot late: the operator 2 slots back, not 3: <code>opl3s_op.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_opl3_chip</code>: 302 878 output errors, 567 276 operator errors</sub></td></tr>
<tr><td><sub>a 4-op pair's channels X and Y swapped in the decode: <code>opl3_pkg.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_opl3_chip</code>: 358 335 output errors, 1 575 712 operator errors</sub></td></tr>
<tr><td><sub>B and D's late side from slot 16, not 15: <code>opl3_pkg.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_opl3_chip</code>: 56 738 output errors, operators all right</sub></td></tr>
<tr><td><sub>the feedback shifted one place too far: <code>opl3s_op.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_opl3_chip</code>: 257 871 output errors, 495 741 operator errors</sub></td></tr>
<tr><td><sub>the vibrato's sign inverted: <code>opl3s_op.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_opl3_chip</code>: 307 723 output errors, 976 246 operator errors</sub></td></tr>
<tr><td><sub>the mix's last sum (D) clamped into C: <code>opl3s_mix.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_opl3_chip</code>: 164 275 output errors, operators all right</sub></td></tr>
</table>

## Size

The whole chip on the Tang Nano 20K, with its VGM player and I2S:

<table>
<tr><th><sub>Tool</sub></th><th><sub>Part 7</sub></th><th><sub>Part 8 (eduSOC)</sub></th><th><sub>Part 11</sub></th></tr>
<tr><td><sub>Gowin: logic (LUT, ALU)</sub></td><td><sub>2305 (1348, 237)</sub></td><td><sub>13 322 (10 822, 1696)</sub></td><td><sub>1274 (1015, 211)</sub></td></tr>
<tr><td><sub>Gowin: RAM16, registers</sub></td><td><sub>120, 675</sub></td><td><sub>134, 7239</sub></td><td><sub>8, 713</sub></td></tr>
<tr><td><sub>Gowin: block RAMs, DSP</sub></td><td><sub>2, ½</sub></td><td><sub>34, 7½</sub></td><td><sub>4, 1</sub></td></tr>
<tr><td><sub>Gowin: Fmax</sub></td><td><sub>58.6 MHz at 35 ✅</sub></td><td><sub>109.5 MHz at 108 ✅</sub></td><td><sub>118.8 MHz at 108 ✅</sub></td></tr>
<tr><td><sub>Apicula: LUT4, ALU</sub></td><td><sub>2886, 640</sub></td><td><sub>-</sub></td><td><sub>1625, 558</sub></td></tr>
<tr><td><sub>Apicula: DFF, RAM16SDP4</sub></td><td><sub>1354, 110</sub></td><td><sub>-</sub></td><td><sub>785, 8</sub></td></tr>
<tr><td><sub>Apicula: block RAMs, DSP; Fmax</sub></td><td><sub>2, ½; 42.4 MHz at 35 ✅</sub></td><td><sub>-</sub></td><td><sub>4, 1; 73.0 MHz at 108 ❌</sub></td></tr>
</table>

The 8 RAM16 and one block RAM are the board's: the I2S FIFO and the test tune. Part 7's chip had 112 RAM16 and one block RAM, its tables; part 8 with it took 14 843 logic, 246 RAM16, 32 block RAMs.

**Block RAMs.** The chip needs three: registers, state, tables; both tools map three. The register RAM writes a byte at a time, and its write port clocks only when a byte goes in ([`opl3s_sdp.sv`](../../../2.rtl/1.lib/audio/opl3.CHILI/opl3s_sdp.sv)). Without that clock enable, and with `ce` tied to 1 as on this board, Gowin EDA makes one block per byte: 6 for the chip. Yosys does not.

**108 MHz, one clock a path.** The board runs the chip at eduSOC's clock, a step a clock (2176 a sample: 49 632 Hz, as part 8). No path gets more than one clock, so parts 8, 9 and 10 need no multicycle constraint either. What it took:
- **decode into flops:** the sweep keeps the R operator's channel in a flop, as its register offset; at R0 the operator decodes its channels X and Y, pair, drum and mix side from it. Every read address and every choice after reads a flop;
- **the key from that flop:** `opl3s_regs` looks the key up by the channel flop, not by the slot number;
- **the vibrato a step later:** R2 takes F-number, vibrato and MULT into flops; R3 adds them in front of the DSP. A register RAM output and a sum and a DSP did not fit one clock;
- **the mix's term in a flop:** the output, once or twice, waits a step before the adder, and a sum is clamped a step after it.

**Apicula** misses 108 MHz: 73.0 MHz. Its worst path is 19 cells deep, from the reset flop to the register RAM's write data; Gowin EDA builds the same RTL at 118.8 MHz.

## Tried, not kept

A byte-serial chip, one 8-bit adder and 51 clocks a slot, was built to the same benches: bit-exact, 108 MHz on Gowin. Its ideas, each measured; only two came over:

<table>
<tr><th><sub>Idea</sub></th><th><sub>Measured (Gowin, the whole build)</sub></th><th><sub>Here</sub></th></tr>
<tr><td><sub>the whole byte-serial chip</sub></td><td><sub>1562 logic (1135 LUT, 142 ALU, 93 ROM16), 32 RAM16, 3 block RAMs; 108.6 MHz. Apicula 62.1 MHz</sub></td><td><sub>❌ 288 logic and 24 RAM16 more, for one block RAM less</sub></td></tr>
<tr><td><sub>a write log: a sweep longer than the write window, a sample later</sub></td><td><sub>about 177 logic and 20 RAM16, and a sample of delay</sub></td><td><sub>❌ 4 steps fit the window</sub></td></tr>
<tr><td><sub>a step table: a ROM word says what each step does</sub></td><td><sub>about 105 LUTs</sub></td><td><sub>❌ 4 steps: a one-hot step register</sub></td></tr>
<tr><td><sub>a DSP as a shifter: x &gt;&gt; s as (x × 2<sup>k − s</sup>) &gt;&gt; k</sub></td><td><sub>the feedback: about 40 logic less. The exponent: 15 less, but 0.005 ns of slack</sub></td><td><sub>✅ the feedback; ❌ the exponent: the table's block RAM feeds it</sub></td></tr>
<tr><td><sub>one clock for all, 108 MHz, no multicycle path</sub></td><td><sub>its worst path: the register offset and channel from the slot number</sub></td><td><sub>✅ decoded into flops at R0</sub></td></tr>
</table>

What it taught: the adders were never the cost. An ALU is one cell a bit. The operator's own logic (rates, KSL, waveforms, drums, routing) does not fold, and a narrow adder needs a wide multiplexer in front.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-17:

<table>
<tr><th><sub>Check</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>Verilator lint (<code>-Wall</code>): the chip, the board; the chip in part 8's card</sub></td><td><sub>clean</sub></td></tr>
<tr><td><sub>eduBOS5 lint (<code>run-lint.sh</code>), <code>opl3_lab11</code> with <code>opl3_lab7</code>, <code>sb_lab8</code>, <code>sb_lab10</code> and <code>game_lab21</code></sub></td><td><sub>✅ every phase 0 findings</sub></td></tr>
<tr><td><sub><code>tb_opl3_chip</code>, Verilator</sub></td><td><sub>✅ 100 000 samples, 399 998 output checks, 3 600 000 operator checks, 0 errors; rhythm mode in half, a 4-op pair in nearly all, OPL2 mode in half</sub></td></tr>
<tr><td><sub><code>tb_lab_19_11</code>, Verilator, all 9.5 s</sub></td><td><sub>✅ 472 530 samples, 603 register writes; every section 0 differ, as <code>baseline.txt</code>; 472 528 frames at the pins, 0 errors</sub></td></tr>
<tr><td><sub><code>tb_opl3_chip</code> and <code>tb_lab_19_11</code>, JanusHDL <code>--strict --xprop merge</code>: 500 samples; the first 1100</sub></td><td><sub>✅ <code>tb_opl3_chip</code>: 1998 checks, 0 errors; <code>tb_lab_19_11</code>: 1098 frames, 0 errors</sub></td></tr>
<tr><td><sub>part 8's <code>tb_sb_card</code> and <code>tb_lab_19_8</code>, this chip in the card, Verilator and JanusHDL</sub></td><td><sub>✅ <code>tb_sb_card</code>: 150 checks, 0 errors; <code>tb_lab_19_8</code>: 48 615 samples, every section 0 differ, the writes as the reference, 0 errors</sub></td></tr>
<tr><td><sub>part 10's <code>tb_sb_card_10</code> and <code>tb_lab_19_10</code>, Verilator and JanusHDL</sub></td><td><sub>✅ <code>tb_sb_card_10</code>: 196 checks, 0 errors; <code>tb_lab_19_10</code>: 0 errors</sub></td></tr>
<tr><td><sub>formal equivalence (<code>run-leq.sh</code>): the envelope's and the register lanes' rolled code against the code before</sub></td><td><sub>✅ 1896 of 1896 proven</sub></td></tr>
<tr><td><sub>Gowin, timing</sub></td><td><sub>met: 108 MHz, Fmax 118.8 MHz; no latches</sub></td></tr>
<tr><td><sub>Gowin, parts 8 and 10, lab 21, timing, no multicycle path</sub></td><td><sub>met: part 8 109.5 MHz; part 10 113.8 MHz, its OPL3 clock 133.3 MHz; lab 21 113.9 MHz</sub></td></tr>
<tr><td><sub>Apicula, timing</sub></td><td><sub>❌ 108 MHz, Fmax 73.0 MHz</sub></td></tr>
</table>

**Status:** simulated; board test pending.

## Try it yourself

1. Swap steps 0 and 3 of the mix ring. Which bench fails first, and how?
2. Why does FM need one flop of delay here, and part 7 none?
3. Give the sweep 5 steps a slot. Run part 8's bench: what breaks, and when?

## Build and run

Simulation (WSL or Linux; [Verilator](https://verilator.org) 5, `g++`, Python 3):

```sh
bash 2.sim/run-sim.sh                 # lint, tb_opl3_chip, then all 9.5 s in Verilator (20 min)
SIMS=janushdl bash 2.sim/run-sim.sh   # JanusHDL: 500 random samples, the first 1100 samples
```

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                   # -> impl/pnr/lab_19_11.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_19_11.fs

cd ..
bash 3.apicula/run-apicula.sh                         # -> 3.apicula/build/lab_19_11.fs; misses 108 MHz
```

**Licenses:** [`opl3s_regs.sv`](../../../2.rtl/1.lib/audio/opl3.CHILI/opl3s_regs.sv), [`opl3s_op.sv`](../../../2.rtl/1.lib/audio/opl3.CHILI/opl3s_op.sv), [`opl3s_mix.sv`](../../../2.rtl/1.lib/audio/opl3.CHILI/opl3s_mix.sv) the chip's top and its package, [`opl3_pkg.sv`](../../../2.rtl/1.lib/audio/opl3.CHILI/opl3_pkg.sv), derive from opl3_fpga by way of part 7: LGPL-3.0-or-later. [`opl3s_sdp.sv`](../../../2.rtl/1.lib/audio/opl3.CHILI/opl3s_sdp.sv), the board's top, benches and scripts: BSD-3-Clause.

[Next: 20. Videosprites >](../../20.videosprites/README.md)<!-- nav -->

-----------
#### End-of-Document
