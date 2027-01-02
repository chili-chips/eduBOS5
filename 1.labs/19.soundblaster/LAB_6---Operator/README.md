[< Prev: Soundblaster lab 5: the envelope](../LAB_5---Envelope/README.md) · [Back to **Soundblaster**](../README.md) · [Next: Soundblaster lab 7: the channels, the mix, 49.716 kHz >](../LAB_7---Mix/README.md)<!-- nav -->

# Soundblaster lab 6: the operator, FM, feedback, 4-op, rhythm

Parts 3 to 5 built an operator's pieces: the phase, the tables, the envelope. This step joins them into one operator and wires 36 of them the way the chip does. One operator bends another's phase (FM), feeds its own output back, pairs into 4-op voices, and in rhythm mode three channels become five drums. Every operator output now matches Nuked-OPL3, 720 000 of 720 000, and the drums' left side is exact on the chip.

<div align="center">
  <img alt="lab_19_6: opl3_operator. One operator: opl3_phase, opl3_rhythm (a drum's phase), + the modulation, opl3_wave with opl3_env's attenuation, a 13-bit signed output. Pipeline p0 key, connection, feedback sum; p1 the shift and the source; p2 + modulation; p3 to p6 opl3_wave. Three modulation sources: none (a carrier alone, the hi-hat, snare, tom, cymbal), feedback (out[n-1] + out[n-2]) >> (9 - FB), FM from the operator 3 slots before. The feedback RAM: 2 x 32 x 13. The six connections: 2-op FM and AM, 4-op 0,0 / 0,1 / 1,0 / 1,1. Rhythm mode: bass drum, hi-hat, snare, tom-tom, cymbal from channels 6, 7, 8; the noise a 23-bit LFSR. Fixed here: the noise, a drum's key, the cymbal's bits outside rhythm mode, OPL2 waveforms masked at the write" width="100%" src="../0.doc/lab19-operator.png">
</div>

## One operator

[`opl3_operator.sv`](../0.common/opl3/opl3_operator.sv) is the datapath all 36 operators share in turn, a new one every 2 clocks:

- **p0** the key, where the modulation comes from, and the feedback's two outputs, from a LUT RAM without a clock.
- **p1** the feedback's shift, and the source picked.
- **p2** the phase (part 3) or a drum's ([`opl3_rhythm.sv`](../0.common/opl3/opl3_rhythm.sv)), + the modulation.
- **p3 to p6** part 4's `opl3_wave`, with part 5's `opl3_env`: log-sine, + the envelope, exponent, sign.

The registers come in as the struct `op_regs_t`: the note, the envelope, the waveform and the channel's `ch_regs_t` (key, FB, CNT). The source is the enum `mod_src_e` ([`opl3_regs_pkg.sv`](../../../2.rtl/1.lib/audio/opl3.CHILI/opl3_regs_pkg.sv)).

## FM, feedback, the connections

An operator's modulation is one of three:

<table>
<tr><th><sub>Source</sub></th><th><sub>Who</sub></th><th><sub>The value</sub></th></tr>
<tr><td><sub>none</sub></td><td><sub>a carrier alone (CNT 1); the hi-hat, snare, tom-tom and cymbal</sub></td><td><sub>0</sub></td></tr>
<tr><td><sub>feedback</sub></td><td><sub>a channel's first operator</sub></td><td><sub>(out[n−1] + out[n−2]) >> (9 − FB); FB 0: none</sub></td></tr>
<tr><td><sub>FM</sub></td><td><sub>a second operator with CNT 0; the 4-op chains</sub></td><td><sub>the output of the operator 3 slots before</sub></td></tr>
</table>

**FM needs no memory.** The operator 3 slots before finishes (p6) as this one starts (p0): its output is on the wire.

**The feedback** needs the last two outputs of each of the 18 first operators. Upstream kept two outputs for all 36 operators: 26 bits each, in 2 banks × 18 words. Here they sit in two 32 × 13 LUT RAMs: even samples write one, odd samples the other. The sum needs no order, so both are read as they are. The second operator of a channel writes the first's output: at its p0, that output is on the wire.

**The connections.** CNT (C0..C8, bit 0) picks FM or added for a 2-op channel. Register 104 pairs channels c and c + 3 (0 and 3, 1 and 4, 2 and 5, both banks) into a 4-op voice; the two CNT bits pick one of four chains:

<table>
<tr><th><sub>CNT c, c + 3</sub></th><th><sub>Chain (→ FM, + added)</sub></th></tr>
<tr><td><sub>0, 0</sub></td><td><sub>1 → 2 → 3 → 4</sub></td></tr>
<tr><td><sub>0, 1</sub></td><td><sub>1 → 2, + 3 → 4</sub></td></tr>
<tr><td><sub>1, 0</sub></td><td><sub>1, + 2 → 3 → 4</sub></td></tr>
<tr><td><sub>1, 1</sub></td><td><sub>1, + 2 → 3, + 4</sub></td></tr>
</table>

## Rhythm mode

BD bit 5 turns channels 6, 7 and 8 of bank 0 into five drums, keyed by BD bits 4..0. The bass drum is a normal FM pair. The other four use only one operator each, and their phases come from two operators' phase bits and a noise source:

<table>
<tr><th><sub>Drum</sub></th><th><sub>Operator</sub></th><th><sub>Its phase</sub></th></tr>
<tr><td><sub>hi-hat</sub></td><td><sub>13 (7, first)</sub></td><td><sub>an XOR of hi-hat bits 2, 3, 7 and cymbal bits 3, 5, then 0x34 or 0xD0 by the noise</sub></td></tr>
<tr><td><sub>snare</sub></td><td><sub>16 (7, second)</sub></td><td><sub>hi-hat bit 8, and bit 8 XOR the noise</sub></td></tr>
<tr><td><sub>tom-tom</sub></td><td><sub>14 (8, first)</sub></td><td><sub>its own phase, no modulation</sub></td></tr>
<tr><td><sub>cymbal</sub></td><td><sub>17 (8, second)</sub></td><td><sub>the same XOR, then 0x80</sub></td></tr>
</table>

**The noise** is Nuked's 23-bit LFSR (taps 14 and 0, start 1). It steps every slot, 36 times a sample, and the drums read it before the step.

## Against Nuked-OPL3

**The operator alone.** `tb_opl3_op` gives a second Nuked chip random register writes (every operator register, A0, B0, C0, BD, 104). Each sample it drives Nuked's registers, slot by slot, into `opl3_operator` and checks each slot's output against Nuked's. That checks the phase, envelope, waveform, FM, feedback, 4-op chains and drums together. 20 000 samples: 720 000 checks, 0 errors; 342 970 of them loud, 11 486 from the noise drums, 119 748 in 4-op pairs.

**The chip.** The drums' left side is exact now:

<table>
<tr><th><sub>Section</sub></th><th><sub>Part 5: differ</sub></th><th><sub>Part 6: differ</sub></th><th><sub>Why</sub></th></tr>
<tr><td><sub>init to 4op (7 sections)</sub></td><td><sub>0</sub></td><td><sub>0</sub></td><td><sub>✅ exact</sub></td></tr>
<tr><td><sub>outputs</sub></td><td><sub>8 949</sub></td><td><sub>8 949</sub></td><td><sub>outputs C and D, both sides (step 7)</sub></td></tr>
<tr><td><sub>rhythm</sub></td><td><sub>30 712</sub></td><td><sub>25 755</sub></td><td><sub>✅ left side 0. Right side only: Nuked's mix delay (below, step 7)</sub></td></tr>
<tr><td><sub>opl2</sub></td><td><sub>6 763</sub></td><td><sub>6 763</sub></td><td><sub>right side only: Nuked's mix delay (step 7)</sub></td></tr>
<tr><td><sub>sevdalinka</sub></td><td><sub>7 046</sub></td><td><sub>7 046</sub></td><td><sub>right side only: Nuked's mix delay (step 7)</sub></td></tr>
<tr><td><sub><b>all</b></sub></td><td><sub><b>53 470</b></sub></td><td><sub><b>48 513</b></sub></td><td><sub></sub></td></tr>
</table>

**What is left is the mix's, not the operators'.** Nuked mixes the right side (B, D) after slots 0 to 14 (`OPL_QUIRK_CHANNELSAMPLEDELAY`, [`opl3.c:1111`](../0.common/nuked-opl3/opl3.c)), as the real chip does. Slots 15 to 17 are the carriers of channels 6, 7 and 8: the bass drum, snare and cymbal in rhythm mode. They reach the right side a sample late, and so does all of bank 1. Our mix, still upstream's `channels.sv`, takes every operator from the same sample. A run with the quirk off in Nuked (`-DOPL_QUIRK_CHANNELSAMPLEDELAY=0`) shows it: rhythm, opl2 and sevdalinka all go to 0. Only outputs is left, and it is the mix's too.

## Fixed here

Upstream differs from Nuked in four places. `tb_opl3_op` checks the first three; the chip bench's opl2 section the fourth (its left side is exact):

<table>
<tr><th><sub>Upstream (opl3_fpga at 93f8bcb)</sub></th><th><sub>Nuked, and ours</sub></th></tr>
<tr><td><sub><b>The noise.</b> <code>calc_rhythm_phase.sv</code>: a Galois LFSR, 0x800302, one step a sample</sub></td><td><sub>a 23-bit Fibonacci LFSR (bit 14 XOR bit 0), one step a slot</sub></td></tr>
<tr><td><sub><b>A drum's key.</b> <code>operator.sv</code>: in rhythm mode BD's bit alone keys a drum</sub></td><td><sub>BD's bit OR the channel's own key (B6..B8, bit 5)</sub></td></tr>
<tr><td><sub><b>The cymbal's bits.</b> kept from operator 17 always</sub></td><td><sub>only in rhythm mode; the hi-hat's always</sub></td></tr>
<tr><td><sub><b>OPL2 waveforms.</b> <code>phase_generator.sv</code>: WS bit 2 masked on every read, by the current NEW bit</sub></td><td><sub>masked once, when E0..F5 is written</sub></td></tr>
</table>

## Planted bugs

<img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail.

<table>
<tr><th><sub>Bug (a changed copy of the block)</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>the noise steps once a sample, as upstream's: <code>opl3_rhythm.sv</code>, step only at operator 0</sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_opl3_op</code>: 4 545 of 720 000 wrong, the first at sample 114, slot 13 (the hi-hat): 2, want 0</sub></td></tr>
<tr><td><sub>4-op CNT 0, 1: the third operator still gets FM (<code>mod_src</code> returns <code>MOD_PREV</code>)</sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_opl3_op</code>: 10 952 wrong, the first at sample 161, slot 8: −1, want 0</sub></td></tr>
</table>

## Size

Gowin EDA and Apicula, the whole chip on the Tang Nano 20K:

<table>
<tr><th><sub>Tool</sub></th><th><sub>Upstream (part 1)</sub></th><th><sub>Part 5</sub></th><th><sub>Part 6</sub></th></tr>
<tr><td><sub>Gowin: logic (LUT, ALU)</sub></td><td><sub>1931 (333 ALU)</sub></td><td><sub>2396 (1347, 299)</sub></td><td><sub>2281 (1334, 299)</sub></td></tr>
<tr><td><sub>Gowin: RAM16, registers</sub></td><td><sub>57, 931</sub></td><td><sub>125, 778</sub></td><td><sub>108, 734</sub></td></tr>
<tr><td><sub>Gowin: block RAMs; Fmax at 35 MHz</sub></td><td><sub>6; 61.1 MHz</sub></td><td><sub>2; 53.4 MHz</sub></td><td><sub>2; 54.1 MHz ✅</sub></td></tr>
<tr><td><sub>Apicula: LUT4, ALU</sub></td><td><sub>3185, 616</sub></td><td><sub>3591, 632</sub></td><td><sub>3382, 638</sub></td></tr>
<tr><td><sub>Apicula: DFF, RAM16SDP4</sub></td><td><sub>1411, 82</sub></td><td><sub>1583, 118</sub></td><td><sub>1406, 106</sub></td></tr>
<tr><td><sub>Apicula: block RAMs; Fmax at 35 MHz</sub></td><td><sub>5; 38.3 MHz</sub></td><td><sub>2; 41.2 MHz</sub></td><td><sub>2; 42.2 MHz ✅</sub></td></tr>
</table>

Against part 5: Gowin 115 logic, 17 RAM16 and 44 registers fewer; Apicula 209 LUT4 and 177 flops fewer. Four upstream files go (`operator`, `phase_generator`, `calc_rhythm_phase`, `mem_byte_write`), with their delay lines, and the feedback RAM, 26 bits for each of 36 operators, becomes two 32 × 13 for the 18 that feed back. Against upstream: 197 Gowin registers fewer and 4 block RAMs fewer; more LUTs, because every memory up to 64 words is LUT RAM now (step 2's rule). The critical paths are upstream's still: the sweep in Gowin (`control_operators.sv`), the mix in Apicula (`channels.sv`). Part 7 replaces both.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-17:

<table>
<tr><th><sub>Check</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>Verilator lint (<code>-Wall</code>): our blocks and the chip's top</sub></td><td><sub>clean</sub></td></tr>
<tr><td><sub>eduBOS5 lint (<code>run-lint.sh</code>), parts 2 to 6 and lab 16's bonus: upstream as is waived by path, its changed copies checked in full</sub></td><td><sub>✅ 0 findings</sub></td></tr>
<tr><td><sub>LintCrux, lab 16's bonus (the OPL3 labs hold upstream's files: not in LintCrux)</sub></td><td><sub>✅ 0 findings</sub></td></tr>
<tr><td><sub><code>tb_opl3_op</code>, Verilator</sub></td><td><sub>✅ 20 000 samples, 720 000 checks, 0 errors</sub></td></tr>
<tr><td><sub><code>tb_lab_19_6</code>, Verilator, all 9.5 s</sub></td><td><sub>✅ 472 530 samples, 603 register writes; every section as <code>baseline.txt</code>; 472 528 frames at the pins, 0 errors; <code>lab19_6.wav</code></sub></td></tr>
<tr><td><sub><code>tb_opl3_op</code> and <code>tb_lab_19_6</code>, JanusHDL <code>--strict --xprop merge</code>: 500 samples; the first 1100 samples</sub></td><td><sub>✅ 18 000 checks, 0 errors; 1098 frames at the pins, 0 errors. No JanusHDL failure</sub></td></tr>
<tr><td><sub>Gowin, timing</sub></td><td><sub>met: 35 MHz, Fmax 54.1 MHz (part 5: 53.4)</sub></td></tr>
<tr><td><sub>Gowin, resources</sub></td><td><sub>2281 logic: 1334 LUT, 299 ALU (part 5: 2396, 1347, 299), 108 RAM16 (125); 734 registers (778), no latches; 2 block RAMs (2), as Apicula; half a DSP block, MULT18X18</sub></td></tr>
<tr><td><sub>Apicula, timing; resources</sub></td><td><sub>met: 35 MHz, Fmax 42.2 MHz (part 5: 41.2). 3382 LUT4 (3591), 638 ALU (632), 1406 DFF (1583), 106 RAM16SDP4 (118), 2 block RAMs (2), 1 multiplier 18×18</sub></td></tr>
</table>

**Status:** simulated; board test pending.

**Upstream's changed files in use** ([what they are](../README.md#the-steps)): `control_operators.sv` (the sweep and the channel and operator register memories; this part's copy) and `channels.sv` (the mix). 7 more upstream files as is.

## Listen

Three videos of the whole test tune, stereo, 49 716 Hz. The RTL:

https://github.com/user-attachments/assets/4cd5a2f9-3f17-4931-8c2a-f865cf02ae1b

Nuked-OPL3, the golden model:

https://github.com/user-attachments/assets/dd3ffcba-ffb3-4d85-abfa-3bab0165ca2b

The difference × 256, silent where the two are bit-exact:

https://github.com/user-attachments/assets/c5922389-bd91-4e50-b42c-54c319f68c45

The difference is silent for the first 3.6 s. In the rhythm section (3.9 to 4.6 s) it is on the right side only; what is left is the mix of part 7. On the board: `openFPGALoader -b tangnano20k 1.gowin/impl/pnr/lab_19_6.fs`.

## Try it yourself

1. Set FB to 7 on a sine. What does the sound turn into, and why does the average of two outputs keep it from screaming?
2. Pair channels 0 and 3 (104 bit 0) and try all four CNT pairs. Which one sounds like two instruments at once?
3. Turn rhythm mode on and key only the hi-hat. Then change channel 8's F-number: why does the hi-hat change, though it is in channel 7?

## Build and run

Simulation (WSL or Linux; [Verilator](https://verilator.org) 5, `g++`, Python 3):

```sh
bash 2.sim/run-sim.sh                 # lint, tb_opl3_op, then all 9.5 s in Verilator (7 min)
SIMS=janushdl bash 2.sim/run-sim.sh   # JanusHDL: 500 samples of the operator, the first 1100 samples
TRACE=1 bash 2.sim/run-sim.sh         # also lab19_6.csv: every sample of both
```

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                   # -> impl/pnr/lab_19_6.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_19_6.fs

cd ..
bash 3.apicula/run-apicula.sh                         # -> 3.apicula/build/lab_19_6.fs
```

**Licenses:** [`opl3_operator.sv`](../0.common/opl3/opl3_operator.sv), [`opl3_rhythm.sv`](../0.common/opl3/opl3_rhythm.sv) and the changed copies derive from opl3_fpga: LGPL-3.0-or-later. The board's top, benches and scripts: BSD-3-Clause.

[Next: Soundblaster lab 7: the channels, the mix, 49.716 kHz >](../LAB_7---Mix/README.md)<!-- nav -->

-----------
#### End-of-Document
