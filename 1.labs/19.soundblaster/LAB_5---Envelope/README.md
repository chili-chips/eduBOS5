[< Prev: Soundblaster lab 4: the log-sine and exponent tables](../LAB_4---LogSineExp/README.md) · [Back to **Soundblaster**](../README.md) · [Next: Soundblaster lab 6: the operator, FM, feedback, 4-op, rhythm >](../LAB_6---Operator/README.md)<!-- nav -->

# Soundblaster lab 5: the envelope

A note on a piano starts with a hit, fades, and dies away when the key comes up. The OPL3 gives each of its 36 operators that shape: attack, decay, sustain, release. It also makes high notes a little quieter (KSL), short notes shorter (KSR) and lets a note pulse (tremolo). This step rebuilds all of it as one block. Its first bench found two bugs that upstream and Carlos's fork share. Now every envelope output matches Nuked-OPL3, 1 440 000 of 1 440 000.

<div align="center">
  <img alt="lab_19_5: opl3_env. One note: attack, decay, sustain, release. The four phases: attack (AR) to level 0, decay (DR) to the sustain level SL, sustain (holds with EGT, else RR), release (RR) to silent; key off goes to release, key on restarts the phase. The rate: AR, DR or RR x 4 + ks, ks from block and F-number (all with KSR, else a quarter). The attenuation opl3_wave gets: level + TL x 4 + KSL + tremolo, 0.1875 dB a step. Pipeline p0 to p3, the levels in a 64 x 11 LUT RAM. The tremolo: 210 steps, one every 64 samples, 3.7 Hz, moved once a sample after the last operator. Fixed here: the fast rates' table read backwards, and the tremolo a sample early with a new DAM at once" width="100%" src="../0.doc/lab19-envelope.png">
</div>

## ADSR

The envelope is an attenuation, a level from 0 (loud) to 511 (silent), 0.1875 dB a step. Each operator keeps its phase and level:

<table>
<tr><th><sub>Phase</sub></th><th><sub>Register</sub></th><th><sub>What the level does</sub></th><th><sub>Ends at</sub></th></tr>
<tr><td><sub>attack</sub></td><td><sub>AR (60..75, bits 7..4)</sub></td><td><sub>falls by a part of its distance to 0: fast at first. AR 15: at once</sub></td><td><sub>level 0: decay</sub></td></tr>
<tr><td><sub>decay</sub></td><td><sub>DR (60..75, bits 3..0)</sub></td><td><sub>rises 1, 2 or 4 a step</sub></td><td><sub>the sustain level SL (80..95), 3 dB a step: sustain</sub></td></tr>
<tr><td><sub>sustain</sub></td><td><sub>EGT (20..35, bit 5)</sub></td><td><sub>holds with EGT; without, falls on at RR</sub></td><td><sub>key off: release</sub></td></tr>
<tr><td><sub>release</sub></td><td><sub>RR (80..95, bits 3..0)</sub></td><td><sub>rises to 511, silent</sub></td><td><sub>key on: attack, and the phase starts at 0</sub></td></tr>
</table>

**The rate** is AR, DR or RR × 4 + ks, 0 to 63. ks comes from the note: {block, F-number bit 9}, or bit 8 with NTS (08, bit 6). With KSR (20..35, bit 4) all of it, else a quarter: higher notes end sooner. A chip-wide counter, `eg_timer`, ticks every other sample. Its lowest set bit says which rates step now. The top 4 bits of a rate pick how often, the low 2 how many steps in between. Rates 48 and up step every time, by 1 to 8, from a small table: `eg_incstep`.

**The attenuation** that goes to part 4's `opl3_wave` is a sum of four:

```
env = level + TL x 4 + KSL + tremolo        (11 bits, then x 8 into att)
```

TL (40..55, bits 5..0) is the operator's volume, 0.75 dB a step. KSL (40..55, bits 7..6) makes high notes quieter: a table by F-number's top 4 bits, + block × 8 − 64, times 0, ½, 1 or 2. The tremolo, with AM (20..35, bit 7), adds 0 to 26 (4.8 dB) or, without DAM (BD, bit 7), 0 to 6 (1 dB). Its triangle has 210 steps, one every 64 samples: 3.7 Hz.

## One block for four

Upstream had four modules: `envelope_generator`, `calc_envelope_shift`, `ksl_add_rom` and `tremolo`, with five memories. [`opl3_env.sv`](../0.common/opl3/opl3_env.sv) is one:

- **p0** reads the operator's phase and level, a 64 × 11 LUT RAM, without a clock. It picks the rate and reads KSL's table.
- **p1** works out how far to step, and sums level + TL × 4 and KSL + tremolo.
- **p2** writes the new phase and level back, and tells `opl3_phase` of a key-on.
- **p3** puts out the sum.

The chip-wide timers (`eg_timer`, the tremolo) move once a sample, after the last operator, as Nuked's do. The registers come in as the struct `env_regs_t`, the note as `note_t`, the phase as the enum `eg_gen_e` ([`opl3_regs_pkg.sv`](../0.common/opl3/opl3_regs_pkg.sv)).

**The block alone, against Carlos's.** [opl3-tang20k](https://github.com/carlosbravoa/opl3-tang20k/tree/5688d10) builds opl3_fpga [491a4dc](https://github.com/gtaylormb/opl3_fpga/tree/491a4dc)'s envelope with its own fixes (`FIXES=1`). Both blocks are fed by the same 50-flop input chain (not counted below). Gowin and nextpnr run at 105 MHz; Yosys `synth_gowin` takes the block by itself:

<table>
<tr><th><sub>Tool</sub></th><th><sub>Carlos's: four modules</sub></th><th><sub><code>opl3_env</code></sub></th></tr>
<tr><td><sub>Gowin: LUT, ALU</sub></td><td><sub>184, 92</sub></td><td><sub>186, 77</sub></td></tr>
<tr><td><sub>Gowin: registers, RAM16</sub></td><td><sub>155, 16</sub></td><td><sub>120, 12</sub></td></tr>
<tr><td><sub>Gowin: Fmax</sub></td><td><sub>110.8 MHz ✅</sub></td><td><sub>107.8 MHz ✅</sub></td></tr>
<tr><td><sub>Yosys: LUT, MUX, ALU, flops, RAM16</sub></td><td><sub>318, 121, 81, 172, 16</sub></td><td><sub>223, 63, 91, 132, 12</sub></td></tr>
<tr><td><sub>nextpnr (Apicula): Fmax, seeds 1 to 3</sub></td><td><sub>141.3, 141.3, 139.6 MHz ✅</sub></td><td><sub>140.2, 129.9, 139.4 MHz ✅</sub></td></tr>
<tr><td><sub><code>tb_opl3_env</code>: wrong outputs of 1 440 000</sub></td><td><sub>350 428 ❌</sub></td><td><sub>0 ✅</sub></td></tr>
</table>

As many Gowin LUTs, 15 fewer ALUs, a quarter fewer registers and RAM16s. In Yosys, 30 % fewer LUTs. And it is right.

**Two things that cost Fmax.** nextpnr times an asynchronous reset's clear-to-Q like data. The tremolo's step, its triangle and the shift in one clock made a long path from the reset: 103 to 114 MHz. Now it takes two clocks, one to step and one to load, both after the sample's last operator: 130 to 140 MHz. On Gowin, an array of packed structs (`eg_slot_t`) became 704 flops and no RAM16. An array of plain vectors, cast on read, is 12 RAM16 (`opl3_env.sv:185`). Lab 14's FIFO had the same flaw; it is fixed too.

**The memories.** The envelope's state is one 64 × 11 LUT RAM, in both tools. `check-gowin-ram.py` finds every memory of the chip mapped alike: 2 block RAMs (the tables, the music), the rest LUT RAM. The chip's RAM16 count goes 121 → 125: the envelope 16 → 12, lab 14's FIFO 0 → 8.

## Against Nuked-OPL3

**The envelope alone.** `tb_opl3_env` drives the block with Nuked-OPL3's own registers, per operator, through DPI-C: 40 000 samples of random writes (rates, KSL, KSR, TL, AM, DAM, NTS, key on and off). It checks the envelope and the key-on of all 36 operators every sample: 1 440 000 checks, 0 errors.

**The chip.** The envelope classes are gone. Six sections are now exact:

<table>
<tr><th><sub>Section</sub></th><th><sub>Part 4: differ</sub></th><th><sub>Part 5: differ</sub></th><th><sub>Why</sub></th></tr>
<tr><td><sub>init, feedback</sub></td><td><sub>0, 0</sub></td><td><sub>0, 0</sub></td><td><sub>✅ exact</sub></td></tr>
<tr><td><sub>waveforms, fm-pair, ksl-ksr, vib-trem, 4op</sub></td><td><sub>146, 13, 77, 97, 35</sub></td><td><sub>0, 0, 0, 0, 0</sub></td><td><sub>✅ an envelope step a sample apart: the two bugs below</sub></td></tr>
<tr><td><sub>outputs</sub></td><td><sub>9 517</sub></td><td><sub>8 949</sub></td><td><sub>✅ C and D added in (step 7); the envelope's share gone</sub></td></tr>
<tr><td><sub>rhythm</sub></td><td><sub>30 712</sub></td><td><sub>30 712</sub></td><td><sub>✅ the noise drums (step 6)</sub></td></tr>
<tr><td><sub>opl2</sub></td><td><sub>6 763</sub></td><td><sub>6 763</sub></td><td><sub>✅ the mix (step 7)</sub></td></tr>
<tr><td><sub>sevdalinka</sub></td><td><sub>7 319</sub></td><td><sub>7 046</sub></td><td><sub>✅ the mix (step 7); the envelope's share gone</sub></td></tr>
<tr><td><sub><b>all</b></sub></td><td><sub><b>54 679</b></sub></td><td><sub><b>53 470</b></sub></td><td><sub></sub></td></tr>
</table>

## Two upstream bugs

Both are in opl3_fpga at 93f8bcb and in Carlos's fork. `tb_opl3_env` finds them with the upstream envelope in our block's place:

<table>
<tr><th><sub>Bug</sub></th><th><sub>Wrong outputs of 1 440 000</sub></th></tr>
<tr><td><sub>both, as upstream</sub></td><td><sub>350 428</sub></td></tr>
<tr><td><sub><b>The table read backwards.</b> <code>calc_envelope_shift.sv:66-71</code>: <code>EG_INC_STEP</code> is a packed <code>[3:0][3:0]</code>, listed from index 3 down. So <code>EG_INC_STEP[rate_lo][eg_timer_lo]</code> reads Nuked's <code>eg_incstep</code> with both indices reversed. Rates 48 and up step at the wrong samples. Fixed: <code>{4'b0111, 4'b0101, 4'b0001, 4'b0000}</code></sub></td><td><sub>14 621 left with this fixed</sub></td></tr>
<tr><td><sub><b>The tremolo a sample early.</b> <code>tremolo.sv:62-73</code> steps at operator 0 of sample 63, 127, ...; Nuked at the end of those samples, so from the next one. It also takes a new DAM at the next clock; Nuked, at the sample's end</sub></td><td><sub>12 849 left with the step fixed (the DAM's share); 0 with both</sub></td></tr>
</table>

To see them yourself: wrap upstream's `envelope_generator` to `opl3_env`'s ports and run `tb_opl3_env` on it (`RTL=`).

**A stray phase after the reset.** The chip bench found one more. `opl3_phase` writes its RAM at p2 when `st[2].en` is set. A simulator powers flops up at random; the reset clears `st` only at the first clock edge, and that same edge wrote a random phase. One operator then sat in its negative half: −1, not 0, for 8 samples. On the chip a Gowin flop powers up at 0, so it was a bench artifact. But it hid only by luck in part 4. Now `opl3_phase` reads 0 in the first sample, as `opl3_env` does, and needs no initial value (`opl3_phase.sv:157`).

## Planted bugs

<img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail.

<table>
<tr><th><sub>Bug (<code>RTL=</code> a changed copy of <code>opl3_env.sv</code>)</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>upstream's table order back: <code>inc_step(~rate_lo, ~eg_lo)</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> both benches. <code>tb_opl3_env</code>: 340 546 of 1 440 000 wrong, the first at sample 53, slot 29: 261, want 299. <code>tb_lab_19_5</code> (<code>VSAMPLES=66000</code>): "waveforms: 63640 samples, 146 differ, the first at 1006; the baseline: 63640, 0, -1": part 4's count, back</sub></td></tr>
<tr><td><sub>DAM the wrong way round: <code>(dam == 1'b0)</code>, the deep tremolo when DAM is 0</sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> both benches. <code>tb_opl3_env</code>: 706 828 wrong, the first at sample 256, slot 7: 1, want 0. <code>tb_lab_19_5</code> (<code>VSAMPLES=130000</code>): "vib-trem: 14652 samples, 14199 differ, the first at 115349; the baseline: 26847, 0, -1"</sub></td></tr>
</table>

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.40.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-09, 2026-12-17:

<table>
<tr><th><sub>Check</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>Verilator lint (<code>-Wall</code>): our blocks and the chip's top</sub></td><td><sub>clean</sub></td></tr>
<tr><td><sub>eduBOS5 lint (<code>run-lint.sh</code>), parts 2 to 5: upstream and its <code>.ORIG.</code> copies waived by name</sub></td><td><sub>✅ 0 findings</sub></td></tr>
<tr><td><sub><code>tb_opl3_env</code>, Verilator</sub></td><td><sub>✅ 40 000 samples, 1 440 000 checks, 0 errors</sub></td></tr>
<tr><td><sub><code>tb_lab_19_5</code>, Verilator, all 9.5 s</sub></td><td><sub>✅ 472 530 samples, 603 register writes; every section as <code>baseline.txt</code>; 472 528 frames at the pins, 0 errors; <code>lab19_5.wav</code></sub></td></tr>
<tr><td><sub><code>tb_opl3_env</code> and <code>tb_lab_19_5</code>, JanusHDL <code>--strict --xprop merge</code>: 1000 samples; the first 1100 samples</sub></td><td><sub>✅ 36 000 checks, 0 errors; 1098 frames at the pins, 0 errors. No JanusHDL failure</sub></td></tr>
<tr><td><sub>Gowin, timing</sub></td><td><sub>met: 35 MHz, Fmax 58.5 MHz (part 4: 53.6)</sub></td></tr>
<tr><td><sub>Gowin, resources</sub></td><td><sub>2370 logic: 1321 LUT, 299 ALU (part 4: 2446, 314), 125 RAM16 (121); 779 registers (955), no latches; 2 block RAMs (2), as Apicula; half a DSP block, MULT18X18</sub></td></tr>
<tr><td><sub>Apicula, timing; resources</sub></td><td><sub>met: 35 MHz, Fmax 41.2 MHz (part 4: 40.7, seed 1). 3591 LUT4 (3787), 632 ALU (632), 1583 DFF (1654), 118 RAM16SDP4 (122), 2 block RAMs (2), 1 multiplier 18×18</sub></td></tr>
</table>

**Status:** simulated; board test pending.

**`.ORIG.` files still in use** ([what they are](../README.md#the-steps)): `phase_generator.ORIG.sv`, `operator.ORIG.sv`, `control_operators.ORIG.sv`, `channels.ORIG.sv`.

## Listen

Three WAVs of the whole test tune, stereo, 49 716 Hz: [the RTL](https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_5-rtl.wav), [Nuked-OPL3](https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_5-nuked.wav), and [the difference × 256](https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_5-diff.wav), silent where the two are bit-exact. The difference is silent for the first 3.6 s: init to 4op, now exact. From the outputs section on, the drums and the mix of parts 6 and 7 remain. On the board: `openFPGALoader -b tangnano20k 1.gowin/impl/pnr/lab_19_5.fs`.

## Try it yourself

1. Set AR to 15 and DR to 0 on a note. What shape does the envelope take? Which register makes it a bell?
2. KSR on: play the same instrument two octaves apart. Which note ends sooner, and by how much? (ks grows by 2 an octave.)
3. The tremolo changes the level by at most 26 steps. How many dB is that, and why can you hear it more on a quiet note?

## Build and run

Simulation (WSL or Linux; [Verilator](https://verilator.org) 5, `g++`, Python 3):

```sh
bash 2.sim/run-sim.sh                 # lint, tb_opl3_env, then all 9.5 s in Verilator (6 min)
SIMS=janushdl bash 2.sim/run-sim.sh   # JanusHDL: 1000 samples of the envelope, the first 1100 samples
TRACE=1 bash 2.sim/run-sim.sh         # also lab19_5.csv: every sample of both
RTL=<a changed copy> VSAMPLES=66000 bash 2.sim/run-sim.sh  # plant a bug
```

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                   # -> impl/pnr/lab_19_5.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_19_5.fs

bash 3.apicula/run-apicula.sh                         # -> 3.apicula/build/lab_19_5.fs
```

**Licenses:** [`opl3_env.sv`](../0.common/opl3/opl3_env.sv) and the `.ORIG.` copies derive from opl3_fpga: LGPL-3.0-or-later. The board's top, benches and scripts: BSD-3-Clause.

[Next: Soundblaster lab 6: the operator, FM, feedback, 4-op, rhythm >](../LAB_6---Operator/README.md)<!-- nav -->

-----------
#### End-of-Document
