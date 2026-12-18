[< Prev: Soundblaster lab 3: the phase generator, vibrato](../LAB_3---PhaseGen/README.md) · [Back to **Soundblaster**](../README.md) · [Next: Soundblaster lab 5: the envelope >](../LAB_5---Envelope/README.md)<!-- nav -->

# Soundblaster lab 4: the log-sine and exponent tables

The OPL3 makes 36 sines a sample, each at its own loudness. That is 36 multiplies, and Yamaha's chip has no multiplier. It cheats with logarithms: a product becomes a sum, and one table turns the sum back. This step rebuilds that trick. Both tables now share one ROM, read in turn, and every one of its 16 777 216 inputs matches Nuked-OPL3.

<div align="center">
  <img alt="lab_19_4: opl3_wave. p3: where the phase reads: a quarter wave, mirrored in the 2nd quarter, twice as fast for waveforms 4 and 5, the log-saw for 6 and 7; mute and neg from the phase's top bits. One ROM of 1024 x 12 bits, one port: log-sine at 0..255, exponent at 256..511, log-saw at 512..1023. p4: att = the word + envelope x 8; att's low byte reads the exponent. p5: (exp x 2) shifted right by att's top bits, 0 past 12. p6: out, 13 bits, inverted when negative. The ROM's port takes turns: op k's waveform, op k's exponent, op k+1's waveform. Below, the 8 waveforms, one turn each" width="100%" src="../0.doc/lab19-tables.png">
</div>

## Gain without a multiplier

An operator's output is sin(phase) × gain. In logs, a product is a sum:

```
att = -log2(sin(phase)) x 256  +  envelope x 8     an attenuation: bigger is quieter
out ~ 4096 x 2^(-att / 256)                         back from the log domain
```

The unit is 1/256 of an octave, 0.0235 dB. The envelope's step is 8 of them, 0.1875 dB. Two tables do the rest:

<table>
<tr><th><sub>Table</sub></th><th><sub>Words</sub></th><th><sub>Holds</sub></th><th><sub>Why so small</sub></th></tr>
<tr><td><sub>log-sine</sub></td><td><sub>256 × 12 bits</sub></td><td><sub>−log2(sin x) × 256, a quarter wave: 2137 .. 0</sub></td><td><sub>the other three quarters mirror it, or flip its sign</sub></td></tr>
<tr><td><sub>exponent</sub></td><td><sub>256 × 11 bits</sub></td><td><sub>2<sup>x/256</sup> × 1024, for att's low byte: 2042 .. 1024</sub></td><td><sub>att's high bits are whole octaves: a shift right</sub></td></tr>
</table>

So `out = (exp[att & 255] × 2) >> (att >> 8)`. A shift of 12 or more leaves 0: silence. The formulas come from "OPLx decapsulated" (Gambrell, Niemitalo), who read the ROMs off the chip's die. [`make_tables.py`](../0.common/make_tables.py) computes them; the result matches Nuked-OPL3's `logsinrom` and `exprom` bit for bit.

## The 8 waveforms

Register E0..F5 picks a waveform per operator. All eight are the same table, read another way:

<table>
<tr><th><sub>ws</sub></th><th><sub>Waveform</sub></th><th><sub>How the phase reads</sub></th></tr>
<tr><td><sub>0</sub></td><td><sub>sine</sub></td><td><sub>quarter by quarter; the second half negative</sub></td></tr>
<tr><td><sub>1</sub></td><td><sub>half-sine</sub></td><td><sub>the second half muted</sub></td></tr>
<tr><td><sub>2</sub></td><td><sub>abs-sine</sub></td><td><sub>both halves positive</sub></td></tr>
<tr><td><sub>3</sub></td><td><sub>pulse-sine</sub></td><td><sub>each half: its first quarter, then mute</sub></td></tr>
<tr><td><sub>4</sub></td><td><sub>sine at twice the pitch</sub></td><td><sub>a whole sine in the first half; the second muted. OPL3 only</sub></td></tr>
<tr><td><sub>5</sub></td><td><sub>abs-sine at twice the pitch</sub></td><td><sub>the same, both humps positive. OPL3 only</sub></td></tr>
<tr><td><sub>6</sub></td><td><sub>square</sub></td><td><sub>no table: full level. OPL3 only</sub></td></tr>
<tr><td><sub>7</sub></td><td><sub>log-saw</sub></td><td><sub>no sine: the attenuation grows with the phase, phase × 8. OPL3 only</sub></td></tr>
</table>

A mute is an attenuation of 4096: 16 octaves down, so 0. A negative part inverts every bit. Silence on a negative half is then −1, not 0, as on the chip.

## One ROM, shared in time

Upstream had a ROM for each table: two block RAMs. Waveforms 6 and 7 were logic, a mux in front of the adder.

**One port, two reads:** the operator sweep starts an operator every 2 clocks. An operator reads its waveform at p3 and its exponent at p4. The next operator's p3 is 2 clocks after this one's, so the port is free: waveform, exponent, waveform, exponent. One ROM, one block RAM.

**The log-saw in the ROM too:** a third table, 512 words of x × 8, holds waveform 7. Waveform 6 reads its word 0. Now every waveform is one read and one add: no mux, and 10 flops fewer. The block RAM has room: 1024 × 12 of its 18 Kbit.

All of it is [`opl3_wave.sv`](../0.common/opl3/opl3_wave.sv): p3 to p6 of upstream's `phase_generator`, with its two table files. The waveform comes in as the enum `wave_e`, the envelope as `env_t` ([`opl3_regs_pkg.sv`](../0.common/opl3/opl3_regs_pkg.sv)). The ROM's contents are an include, [`opl3-tables.INIT.vh`](../0.common/opl3-tables.INIT.vh), as the music's.

**The block alone, against Carlos's.** Upstream targets Xilinx LUT6, so its sizes are no fair yardstick here. [opl3-tang20k](https://github.com/carlosbravoa/opl3-tang20k/tree/5688d10) targets this board. It builds p3 to p6 of opl3_fpga [491a4dc](https://github.com/gtaylormb/opl3_fpga/tree/491a4dc) as they are, with both table files. Both blocks are fed by the same 25-flop input chain (not counted below). Gowin and nextpnr run at 105 MHz; Yosys `synth_gowin` takes the block by itself:

<table>
<tr><th><sub>Tool</sub></th><th><sub>Carlos's: p3 to p6, two tables</sub></th><th><sub><code>opl3_wave</code></sub></th></tr>
<tr><td><sub>Gowin: LUT, ALU</sub></td><td><sub>107, 13</sub></td><td><sub>93, 13</sub></td></tr>
<tr><td><sub>Gowin: registers, block RAM</sub></td><td><sub>43, 2</sub></td><td><sub>33, 1</sub></td></tr>
<tr><td><sub>Gowin: Fmax</sub></td><td><sub>130.1 MHz ✅</sub></td><td><sub>124.7 MHz ✅</sub></td></tr>
<tr><td><sub>Yosys: LUT, MUX, ALU, flops, block RAM</sub></td><td><sub>152, 73, 27, 43, 2</sub></td><td><sub>109, 27, 17, 33, 1</sub></td></tr>
<tr><td><sub>nextpnr (Apicula): Fmax</sub></td><td><sub>129.6 MHz ✅</sub></td><td><sub>143.1 MHz ✅</sub></td></tr>
</table>

Ours has 13 % fewer Gowin LUTs, a quarter fewer flops and half the block RAMs. In Yosys it has 28 % fewer LUTs. The address mux costs Gowin 5 MHz; nextpnr gains 13 MHz.

**The memories: one rule, both tools.** A memory up to 64 words deep goes to LUT RAM, however wide; a deeper one to block RAM. Before, Gowin and Yosys each chose by their own cost: Gowin 5 block RAMs, Apicula 4. Now both build the same:

<table>
<tr><th><sub>Memory</sub></th><th><sub>Words × bits</sub></th><th><sub>Before: Gowin, Yosys</sub></th><th><sub>Now, both</sub></th></tr>
<tr><td><sub>the music ROM (<code>vgm_player.sv</code>)</sub></td><td><sub>1024 × 18</sub></td><td><sub>block RAM, block RAM</sub></td><td><sub>block RAM</sub></td></tr>
<tr><td><sub>the tables (<code>opl3_wave.sv</code>)</sub></td><td><sub>1024 × 12</sub></td><td><sub>block RAM, block RAM</sub></td><td><sub>block RAM</sub></td></tr>
<tr><td><sub>the operator registers (<code>control_operators.ORIG.sv</code>)</sub></td><td><sub>64 × 32</sub></td><td><sub>block RAM, block RAM</sub></td><td><sub>LUT RAM</sub></td></tr>
<tr><td><sub>the feedback (<code>operator.ORIG.sv</code>)</sub></td><td><sub>64 × 26</sub></td><td><sub>block RAM, block RAM</sub></td><td><sub>LUT RAM</sub></td></tr>
<tr><td><sub>the phase accumulators (<code>opl3_phase.sv</code>)</sub></td><td><sub>64 × 19</sub></td><td><sub>block RAM, LUT RAM</sub></td><td><sub>LUT RAM</sub></td></tr>
<tr><td><sub>nine more: channel registers, envelopes, the I2S FIFO</sub></td><td><sub>8 to 64 words</sub></td><td><sub>LUT RAM, LUT RAM</sub></td><td><sub>LUT RAM</sub></td></tr>
</table>

The cost: 80 more RAM16 on Gowin (121; Apicula: 122 of 648 sites), and Fmax 57.7 → 53.6 MHz, still well above 35. Two block RAMs of 46 stay in use. The RTL asks for LUT RAM in both tools' words: `(* ram_style = "distributed" *)` for Yosys and `/* synthesis syn_ramstyle = "distributed_ram" */` for Gowin. Without the comment, Gowin takes a block RAM even for a read without a clock.

**Measure it fairly:** the input chain shifts only on an enable pin. A plain shift chain flattered Carlos's block: Gowin found its input flops were just the chain's next stage and merged them, 23 flops "free".

## Against Nuked-OPL3: nothing moves

The tables were right before; this step keeps them right. Every section's count is part 3's:

<table>
<tr><th><sub>Section</sub></th><th><sub>Part 3: differ</sub></th><th><sub>Part 4: differ</sub></th><th><sub>Why</sub></th></tr>
<tr><td><sub>init, feedback</sub></td><td><sub>0, 0</sub></td><td><sub>0, 0</sub></td><td><sub>✅ exact</sub></td></tr>
<tr><td><sub>waveforms</sub></td><td><sub>146</sub></td><td><sub>146</sub></td><td><sub>✅ an envelope step, one sample apart (step 5)</sub></td></tr>
<tr><td><sub>fm-pair, ksl-ksr, 4op</sub></td><td><sub>13, 77, 35</sub></td><td><sub>13, 77, 35</sub></td><td><sub>✅ the same</sub></td></tr>
<tr><td><sub>vib-trem</sub></td><td><sub>97</sub></td><td><sub>97</sub></td><td><sub>✅ tremolo steps (step 5)</sub></td></tr>
<tr><td><sub>outputs</sub></td><td><sub>9 517</sub></td><td><sub>9 517</sub></td><td><sub>✅ C and D added in (step 7)</sub></td></tr>
<tr><td><sub>rhythm</sub></td><td><sub>30 712</sub></td><td><sub>30 712</sub></td><td><sub>✅ the noise drums (step 6)</sub></td></tr>
<tr><td><sub>opl2, sevdalinka</sub></td><td><sub>6 763, 7 319</sub></td><td><sub>6 763, 7 319</sub></td><td><sub>✅ the mix (step 7); the classes above, summed</sub></td></tr>
<tr><td><sub><b>all</b></sub></td><td><sub><b>54 679</b></sub></td><td><sub><b>54 679</b></sub></td><td><sub></sub></td></tr>
</table>

**What this rules out:** `tb_opl3_wave` feeds the block every input there is: 8 waveforms × 1024 phases × 2048 envelopes. Each output is checked against Nuked-OPL3's own `envelope_sin[ws](phase, envelope)`, its tables and its math, through DPI-C. All 16 777 216 match. So none of the 54 679 differences above comes from the tables or the waveforms. They are the envelope, the drums and the mix: steps 5 to 7.

**A stray sample after the reset:** the chip bench found one more thing. Upstream's operator sweep (`control_operators.sv`) had no reset. In simulation the flops power up at random. A sweep that started before the reset ran on through it. Its extra sample came 741 clocks before the next, not 704, and the I2S FIFO ran dry once: a click. The sweep now stops in a reset. The bench, too, listens only after the reset: before it, `done` was power-up noise and ended the test at 1 µs.

## Planted bugs

<img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail.

<table>
<tr><th><sub>Bug (<code>RTL=</code> a changed copy of <code>opl3_wave.sv</code>, <code>VSAMPLES=66000</code>)</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>waveforms 4 and 5 mirrored one word off: <code>~{phase_p3[6:0], 1'b0}</code> for <code>{~phase_p3[6:0], 1'b0}</code>. Nuked's <code>(phase ^ 0xff) &lt;&lt; 1</code> is not <code>~(phase &lt;&lt; 1)</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> both benches. <code>tb_opl3_wave</code>: 78 360 of 16 777 216 outputs wrong, the first at ws 4, phase 135. <code>tb_lab_19_4</code>: "waveforms: 63640 samples, 3624 differ, the first at 1006; the baseline: 63640, 146, 1006"</sub></td></tr>
<tr><td><sub>silence on a negative half is 0, not −1: <code>neg_p5 &amp; ~quiet_p5</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> both benches. <code>tb_opl3_wave</code>: 3 128 918 outputs wrong, the first at ws 0, phase 512: 0, want −1. <code>tb_lab_19_4</code>: "waveforms: 63640 samples, 31506 differ, the first at 1006; the baseline: 63640, 146, 1006". Half the waveforms section: every silent operator on a negative half</sub></td></tr>
</table>

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.39.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-09, 2026-12-17:

<table>
<tr><th><sub>Check</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>Verilator lint (<code>-Wall</code>): our blocks and the chip's top; upstream's, and its four changed files, not linted</sub></td><td><sub>clean</sub></td></tr>
<tr><td><sub><code>tb_opl3_wave</code>, Verilator</sub></td><td><sub>✅ every input: 16 777 216, 0 errors</sub></td></tr>
<tr><td><sub><code>tb_lab_19_4</code>, Verilator, all 9.5 s</sub></td><td><sub>✅ 472 530 samples, 603 register writes; every section as <code>baseline.txt</code>; 472 528 frames at the pins, 0 errors; <code>lab19_4.wav</code></sub></td></tr>
<tr><td><sub><code>tb_opl3_wave</code> and <code>tb_lab_19_4</code>, JanusHDL <code>--strict --xprop merge</code>: 65 536 random inputs; the first 1100 samples</sub></td><td><sub>✅ 65 536, 0 errors; as the baseline so far, 1098 frames at the pins, 0 errors. No JanusHDL failure</sub></td></tr>
<tr><td><sub>Gowin, timing</sub></td><td><sub>met: 35 MHz, Fmax 53.6 MHz (part 3: 55.9). The critical path is upstream's sweep; part 6 replaces it</sub></td></tr>
<tr><td><sub>Gowin, resources</sub></td><td><sub>2446 LUT, 314 of them ALU, 121 RAM16 (part 3: 2480, 313, 121); 955 registers (965), no latches; 2 block RAMs (3), as Apicula; half a DSP block, MULT18X18</sub></td></tr>
<tr><td><sub>Apicula, timing; resources</sub></td><td><sub>met: 35 MHz, Fmax 40.7 MHz (part 3: 39.7, seed 1). 3787 LUT4 (3658), 632 ALU (642), 1654 DFF (1664), 122 RAM16SDP4 (122), 2 block RAMs (3), 1 multiplier 18×18</sub></td></tr>
</table>

**Status:** simulated; board test pending.

**`.ORIG.` files still in use** ([what they are](../README.md#the-steps)): `phase_generator.ORIG.sv`, `operator.ORIG.sv` (in `1.gowin/src/`), `control_operators.ORIG.sv`, `channels.ORIG.sv`.

## Listen

Three WAVs of the whole test tune, stereo, 49 716 Hz: [the RTL](https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_4-rtl.wav), [Nuked-OPL3](https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_4-nuked.wav), and [the difference × 256](https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_4-diff.wav), silent where the two are bit-exact. The same samples as part 3, by design: the tables were right before. On the board: `openFPGALoader -b tangnano20k 1.gowin/impl/pnr/lab_19_4.fs`.

## Try it yourself

1. Waveform 6 reads the log-saw's word 0, which holds 0. What would it play if that word held 2048?
2. The exponent table holds 2<sup>x/256</sup> for one octave only. Why is that enough for 16 octaves?
3. Count the ROM's reads in a sample: 36 operators, two each. How many clocks of the 704 is the port busy? Could it serve a second table user, for instance part 5's envelope?

## Build and run

Simulation (WSL or Linux; [Verilator](https://verilator.org) 5, `g++`, Python 3):

```sh
bash 2.sim/run-sim.sh                 # lint, tb_opl3_wave, then all 9.5 s in Verilator (6 min)
SIMS=janushdl bash 2.sim/run-sim.sh   # JanusHDL: 65 536 random inputs, the first 1100 samples
TRACE=1 bash 2.sim/run-sim.sh         # also lab19_4.csv: every sample of both
RTL=<a changed copy> VSAMPLES=66000 bash 2.sim/run-sim.sh  # plant a bug
python3 ../0.common/make_tables.py    # the ROM's contents, after a change to the tables
```

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                   # -> impl/pnr/lab_19_4.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_19_4.fs

bash 3.apicula/run-apicula.sh                         # -> 3.apicula/build/lab_19_4.fs
```

**Licenses:** [`opl3_wave.sv`](../0.common/opl3/opl3_wave.sv) and the `.ORIG.` copies derive from opl3_fpga: LGPL-3.0-or-later. The tables' generator, the board's top, benches and scripts: BSD-3-Clause.

[Next: Soundblaster lab 5: the envelope >](../LAB_5---Envelope/README.md)<!-- nav -->

-----------
#### End-of-Document
