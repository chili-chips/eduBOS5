[< Prev: Soundblaster lab 2: the host bus, registers, timers](../LAB_2---HostRegsTimers/README.md) · [Back to **Soundblaster**](../README.md) · [Next: Soundblaster lab 4: the log-sine and exponent tables >](../LAB_4---LogSineExp/README.md)<!-- nav -->

# Soundblaster lab 3: the phase generator, vibrato

Every operator is a sine wave, and every sine needs a phase: where in its turn it is now. This step rebuilds the counter that moves it. It is one adder, 36 times a sample. Small, yet rebuilding it found a bug that made every note one step late, and the golden model now agrees with the RTL in 9 samples out of 10 where it agreed in 6.

<div align="center">
  <img alt="lab_19_3: opl3_phase. p0: vib from F-number's top 3 bits, 0 at vibrato steps 0 and 4, half on the slopes, half again when DVB is 0; f = F-number plus or minus vib. p1: base = (f shifted left by block) shifted right by 1; step = base x MULT_X2 / 2, a 17 x 5 multiply. p2: acc = acc + step, or 0 + step after a key-on, as Nuked (upstream: 0, one step short); the phase is acc bits 18..9. acc_ram: 64 x 19 bits, LUT RAM, read at p1. The phase goes on to upstream's phase_generator. The vibrato: 8 steps of 1024 samples, 0, +1/2, +1, +1/2, 0, -1/2, -1, -1/2" width="100%" src="../0.doc/lab19-phase.png">
</div>

## A phase is a counter that wraps

An operator reads a sine table with 1024 steps a turn. Each sample, its phase moves on by a step. A bigger step means a higher note. The step comes from three registers:

<table>
<tr><th><sub>Register</sub></th><th><sub>Bits</sub></th><th><sub>What it does to the step</sub></th></tr>
<tr><td><sub>F-number, A0..A8 and B0..B8</sub></td><td><sub>10</sub></td><td><sub>the note inside its octave</sub></td></tr>
<tr><td><sub>block, B0..B8</sub></td><td><sub>3</sub></td><td><sub>the octave: × 2 per block</sub></td></tr>
<tr><td><sub>MULT, 20..35</sub></td><td><sub>4</sub></td><td><sub>× ½, 1, 2 .. 10, 10, 12, 12, 15, 15: an operator a harmonic of another</sub></td></tr>
</table>

The math, as Nuked-OPL3 writes it:

```
base  = (F-number << block) >> 1
step  = (base x MULT_X2) >> 1          MULT_X2: 1, 2, 4, 6 .. 20, 20, 24, 24, 30, 30
acc   = acc + step                      19 bits; a key-on: 0 + step
phase = acc >> 9                        the top 10 bits
```

A' at 440 Hz is F-number 580 in block 4: a step of 4640, a phase of 9 sine steps a sample, 49 716 samples a second. Check: 49 716 × 4640 / 2<sup>19</sup> = 440 Hz.

## Vibrato

Vibrato bends the pitch up and down, 6.1 times a second. The OPL3 does it on F-number. A triangle of 8 steps, each 1024 samples long, adds 0, +½, +1, +½, 0, −½, −1, −½ of F-number's top 3 bits. BD's DVB bit picks the depth: 14 cents, or half of it, 7. An operator with VIB set follows it.

One counter of samples drives it, 13 bits: its top 3 are the step. Nuked-OPL3 calls it `timer`; tremolo, in step 5, can share it.

## One block for three

Upstream spread the phase over three files. `opl3_phase` does it all, in our style:

<table>
<tr><th><sub>Upstream</sub></th><th><sub>Now</sub></th></tr>
<tr><td><sub><code>calc_phase_inc.sv</code>: F-number, vibrato, block shift, a 19 × 5 multiply</sub></td><td><sub><code>opl3_phase</code>, p0 and p1: a 17 × 5 multiply, half a DSP block on Gowin</sub></td></tr>
<tr><td><sub><code>vibrato.sv</code>: the triangle, its own counter</sub></td><td><sub><code>opl3_phase</code>, p0. One adder for + and −</sub></td></tr>
<tr><td><sub><code>phase_generator.sv</code>: a 64 × 20 RAM, an adder, a 20-bit register before the write</sub></td><td><sub><code>opl3_phase</code>, p2: 64 × 19 bits of LUT RAM, written straight from the adder</sub></td></tr>
</table>

The registers it reads come in as one struct, `pitch_t`; the operator as `op_id_t`. Both live in [`opl3_regs_pkg.sv`](../0.common/opl3/opl3_regs_pkg.sv). The rest of upstream's `phase_generator` (rhythm, modulation, waveform, tables) stays for steps 4 and 6. Its copy, `phase_generator.ORIG.sv`, and `operator.ORIG.sv` change a few lines, marked in their headers.

**The pace stays upstream's for now:** the sweep starts an operator every 2 clocks. At 105 MHz a slot has 58 clocks, and one adder could do all of this in turn. That needs a sweep that spreads over the whole sample, so it waits for step 7. Until then, register writes land between two sweeps, as Nuked-OPL3 expects them.

**The block alone, against Carlos's.** Upstream targets Xilinx LUT6, so its sizes are no fair yardstick here. [opl3-tang20k](https://github.com/carlosbravoa/opl3-tang20k/tree/5688d10) targets this board. Its phase path is Carlos's own `calc_phase_inc.sv` (the vibrato on F-number, as Nuked-OPL3) and the accumulator of opl3_fpga [491a4dc](https://github.com/gtaylormb/opl3_fpga/tree/491a4dc). Both blocks are fed by the same 27-flop input chain (not counted below). It shifts only on an enable pin. Gowin and nextpnr run at 105 MHz; Yosys `synth_gowin` takes the block by itself:

<table>
<tr><th><sub>Tool</sub></th><th><sub>Carlos's</sub></th><th><sub><code>opl3_phase</code></sub></th></tr>
<tr><td><sub>Gowin: LUT, ALU</sub></td><td><sub>145, 58</sub></td><td><sub>127, 45</sub></td></tr>
<tr><td><sub>Gowin: registers; the RAM; DSP</sub></td><td><sub>152; 20 RAM16; 1 (MULTALU36X18)</sub></td><td><sub>60; 20 RAM16; ½ (MULT18X18)</sub></td></tr>
<tr><td><sub>Gowin: Fmax</sub></td><td><sub>120.8 MHz ✅</sub></td><td><sub>179.6 MHz ✅</sub></td></tr>
<tr><td><sub>Yosys: LUT, MUX, ALU, flops, RAM16SDP4</sub></td><td><sub>296, 176, 54, 176, 20</sub></td><td><sub>151, 28, 47, 84, 20</sub></td></tr>
<tr><td><sub>nextpnr (Apicula): Fmax</sub></td><td><sub>132.5 MHz ✅</sub></td><td><sub>118.8 MHz ✅ (seeds 1 to 3: 119 to 125)</sub></td></tr>
</table>

Carlos's RAM has two banks of 32 words, each with two output stages: 76 flops. Ours is one RAM of 64 words.

**Two changes, made in part 4:**
- **p0 split.** The vibrato add and the octave shift sat in one clock, and nextpnr reached only 89.5 MHz. The shift moved to p1, before the multiply ([`opl3_phase.sv:131`](../0.common/opl3/opl3_phase.sv#L131)). It also saved 35 LUTs and 45 MUXes in Yosys.
- **LUT RAM.** The accumulators are 64 × 19 bits, a small memory. Gowin put them in a block RAM, Yosys in 20 RAM16. Now both use LUT RAM ([`opl3_phase.sv:147`](../0.common/opl3/opl3_phase.sv#L147)). The rule is in the [lab README](../README.md).

## Against Nuked-OPL3: the key-on bug

At a key-on the phase starts again. Nuked-OPL3 sets it to 0 and adds the step, in the same sample. Upstream set it to 0 and stopped there. So after every key-on, upstream's phase was one step behind, for as long as the note played.

One step behind looks just like one sample late. Part 1 measured the lag between the two models and found the RTL's left one sample behind (`LAG_L` 0, `LAG_R` −1). That was this bug. With the fix the RTL is in step, and the bench takes `LAG_L` 1, `LAG_R` 0: Nuked makes A a sample after B, as its slot order does.

<table>
<tr><th><sub>Section</sub></th><th><sub>Part 2: differ</sub></th><th><sub>Part 3: differ</sub></th><th><sub>Why</sub></th></tr>
<tr><td><sub>waveforms</sub></td><td><sub>748</sub></td><td><sub>146</sub></td><td><sub>✅ left: an envelope step, one sample apart (step 5)</sub></td></tr>
<tr><td><sub>fm-pair</sub></td><td><sub>74</sub></td><td><sub>13</sub></td><td><sub>✅</sub></td></tr>
<tr><td><sub>feedback</sub></td><td><sub>2 805</sub></td><td><sub>0</sub></td><td><sub>✅ strong feedback was chaos from a one-step start; now exact</sub></td></tr>
<tr><td><sub>ksl-ksr</sub></td><td><sub>140</sub></td><td><sub>77</sub></td><td><sub>✅ |d| ≤ 1</sub></td></tr>
<tr><td><sub>vib-trem</sub></td><td><sub>769</sub></td><td><sub>97</sub></td><td><sub>✅ tremolo steps (step 5)</sub></td></tr>
<tr><td><sub>4op</sub></td><td><sub>337</sub></td><td><sub>35</sub></td><td><sub>✅</sub></td></tr>
<tr><td><sub>outputs</sub></td><td><sub>12 445</sub></td><td><sub>9 517</sub></td><td><sub>✅ C and D, added in by upstream (step 7); against A + C: 568</sub></td></tr>
<tr><td><sub>rhythm</sub></td><td><sub>31 740</sub></td><td><sub>30 712</sub></td><td><sub>✅ the noise drums (step 6)</sub></td></tr>
<tr><td><sub>opl2</sub></td><td><sub>6 825</sub></td><td><sub>6 763</sub></td><td><sub>✅ the right side, the mix (step 7)</sub></td></tr>
<tr><td><sub>sevdalinka</sub></td><td><sub>139 414</sub></td><td><sub>7 319</sub></td><td><sub>✅ 59 % of the song differed; now 3 %</sub></td></tr>
<tr><td><sub><b>all</b></sub></td><td><sub><b>195 297</b></sub></td><td><sub><b>54 679</b></sub></td><td><sub>init: 0 in both</sub></td></tr>
</table>

Every count went down; none went up. [`baseline.txt`](2.sim/baseline.txt) holds the new ones.

**A second bench**, `tb_opl3_phase`, checks the block alone against Nuked-OPL3's `OPL3_PhaseGenerate`, retyped in SystemVerilog: 36 operators a sample, random registers, all 16 MULTs and 8 blocks, DVB and key-ons at random, 20 000 samples. The music never plays some of these.

## Planted bugs

<img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail.

<table>
<tr><th><sub>Bug (<code>RTL=</code> a changed copy, <code>VSAMPLES=143000</code>)</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>DVB the wrong way round: <code>if (dvb == 1'b1)</code> in <code>opl3_phase.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> both benches. <code>tb_opl3_phase</code>: 264 515 of 720 000 phases wrong, the first at sample 1025, as the vibrato's first step begins. <code>tb_lab_19_3</code>: "vib-trem: 26847 samples, 22593 differ, the first at 115391; the baseline: 26847, 97, 115391"</sub></td></tr>
<tr><td><sub>MULT b plays × 11, not × 10: <code>4'hb: return 5'd22;</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_opl3_phase</code> only: 157 893 of 720 000 phases wrong, the first at sample 1. <code>tb_lab_19_3</code> passes: the music uses MULT 0 to 3, never b. The second bench is there for such cases</sub></td></tr>
<tr><td><sub>an older version: upstream's key-on, the phase to 0 and no step (part 2's RTL)</sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> at this bench's lags the left differs in 425 485 samples, not 23 920 (part 2's and part 3's lag tables)</sub></td></tr>
</table>

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.39.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-09, 2026-12-17:

<table>
<tr><th><sub>Check</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>Verilator lint (<code>-Wall</code>): our blocks and the chip's top; upstream's, and its four changed files, not linted</sub></td><td><sub>clean</sub></td></tr>
<tr><td><sub><code>tb_opl3_phase</code>, Verilator</sub></td><td><sub>✅ 20 000 samples, 720 000 phases, 0 errors</sub></td></tr>
<tr><td><sub><code>tb_lab_19_3</code>, Verilator, all 9.5 s</sub></td><td><sub>✅ 472 530 samples, 603 register writes; every section as <code>baseline.txt</code>; 472 528 frames at the pins, 0 errors; <code>lab19_3.wav</code></sub></td></tr>
<tr><td><sub><code>tb_lab_19_3</code>, JanusHDL <code>--strict --xprop merge</code>, the first 1100 samples</sub></td><td><sub>✅ as the baseline so far; 1098 frames at the pins, 0 errors</sub></td></tr>
<tr><td><sub>Gowin, timing</sub></td><td><sub>met: 35 MHz, Fmax 55.9 MHz (part 2: 58.6)</sub></td></tr>
<tr><td><sub>Gowin, resources</sub></td><td><sub>2480 LUT, 313 of them ALU, 121 RAM16 (part 2: 2049, 316, 73); 965 registers (929), no latches; 3 block RAMs, as Apicula; half a DSP block, MULT18X18 (part 2: one, MULTALU36X18) (since part 4: no initial values, no latches, small memories in LUT RAM). The whole chip's LUTs move by a few dozen from one small change to the next: the block alone, above, is the fair measure</sub></td></tr>
<tr><td><sub>Apicula, timing; resources</sub></td><td><sub>met: 35 MHz, Fmax 39.7 MHz (part 2: 41.7, seed 1). 3658 LUT4 (3281), 642 ALU (644), 1664 DFF (1551), 122 RAM16SDP4 (94), 3 block RAMs, 1 multiplier 18×18</sub></td></tr>
</table>

**Status:** simulated; board test pending.

**`.ORIG.` files still in use** ([what they are](../README.md#the-steps)): `phase_generator.ORIG.sv`, `operator.ORIG.sv` (both in `1.gowin/src/`), `control_operators.ORIG.sv`, `channels.ORIG.sv`.

## Listen

Three WAVs of the whole test tune, stereo, 49 716 Hz: [the RTL](https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_3-rtl.wav), [Nuked-OPL3](https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_3-nuked.wav), and [the difference × 256](https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_3-diff.wav), silent where the two are bit-exact. The difference drops by three quarters: after a key-on the phase no longer runs a step behind Nuked's. You can't hear that shift; the difference can. What is left: ticks at envelope steps, the drums, the mix. On the board: `openFPGALoader -b tangnano20k 1.gowin/impl/pnr/lab_19_3.fs`.

## Try it yourself

1. Play A' with MULT 0, then 1, then 2. Which octaves do you hear? Why does MULT 0 sound an octave below MULT 1?
2. Set the bench's `LAG_L` back to 0 and run it. Which sections grow, and by how much? That is what a one-sample lag costs.
3. The music uses MULT 0 to 3 only. Add a section to `make_vgm.py` that plays one note with all 16. Does the planted MULT b bug now fail `tb_lab_19_3` too?

## Build and run

Simulation (WSL or Linux; [Verilator](https://verilator.org) 5, `g++`, Python 3):

```sh
bash 2.sim/run-sim.sh                 # lint, tb_opl3_phase, then all 9.5 s in Verilator (6 min)
SIMS=janushdl bash 2.sim/run-sim.sh   # JanusHDL, the first 1100 samples
TRACE=1 bash 2.sim/run-sim.sh         # also lab19_3.csv: every sample of both
RTL=<a changed copy> VSAMPLES=143000 bash 2.sim/run-sim.sh  # plant a bug
```

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                   # -> impl/pnr/lab_19_3.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_19_3.fs

bash 3.apicula/run-apicula.sh                         # -> 3.apicula/build/lab_19_3.fs
```

**Licenses:** [`opl3_phase.sv`](../0.common/opl3/opl3_phase.sv) and the `.ORIG.` copies `operator.ORIG.sv` and `phase_generator.ORIG.sv` derive from opl3_fpga: LGPL-3.0-or-later. The board's top, benches and scripts: BSD-3-Clause.

[Next: Soundblaster lab 4: the log-sine and exponent tables >](../LAB_4---LogSineExp/README.md)<!-- nav -->

-----------
#### End-of-Document
