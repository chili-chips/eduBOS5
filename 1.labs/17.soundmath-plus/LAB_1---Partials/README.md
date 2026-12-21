[< Prev: 17. Sound math, plus: additive synthesis](../README.md) · [Back to **Sound math, plus**](../README.md) · [Next: Sound math, plus lab 2: drawbars >](../LAB_2---Drawbars/README.md)<!-- nav -->

# Sound math, plus lab 1: partials

Fourier says every repeating sound is a sum of sines. So build one: a sine at each **partial**, each with its own pitch and loudness, added up.

## One datapath, 32 partials

Lab 15 made a sine from a phase and a table. Here the same phase accumulator and the same table ([`sine_rom`](../../../2.rtl/1.lib/synth/sine_rom.sv)) serve 32 partials, one after the other, within each sample. Each partial keeps its settings and its state in two small memories:

| Memory | Words | A word |
|---|---|---|
| `cfg_ram` | 32 × 101 bits | the voice it follows, the ratio, a detune, the gain, the envelope |
| `state_ram` | 32 × 57 bits | the phase, the envelope's level and stage |

Each partial takes 7 clocks in [`synth_additive`](../../../2.rtl/1.lib/synth/synth_additive.sv):

| Step | What it does |
|---|---|
| `S_LOAD` | reads partial p's two words (a partial never set is skipped) |
| `S_RATIO` | the note's step × the ratio (a DSP multiply); the envelope's first half |
| `S_STEP` | step = that / 1024 + detune × 256; at half the sample rate or above: muted |
| `S_PICK` | the envelope's second half; the new phase and level written back |
| `S_VCA` | the sine × the envelope |
| `S_GAIN` | × the gain, 0 to 255 (a DSP multiply) |
| `S_MIX` | + the sum; the next partial |

After partial 31, `S_OUT` clips the sum to ±32767: one sample.

## How many partials?

A sample at 24 107 Hz leaves 108 MHz / 24 107 Hz = **4480 clocks**. At 7 a partial there is room for 640. We take **32**:

- **The music:** Hammond's nine drawbars for a 3-note chord are 27 partials; Risset's bell is 11.
- **The ear:** a partial above half the sample rate (12 053 Hz) would fold back as a wrong tone, so it is muted. A 440 Hz note has 27 harmonics below that line; the high ones are faint anyway.
- **The memory:** 32 words is LUT RAM in every tool (up to 64 on Gowin), no block RAM.

The bench counts it: **228 clocks** a sample with all 32 on, 5% of the 4480.

## A square from its harmonics

A square wave is its odd harmonics, harmonic k at 1/k: 1, 1/3, 1/5 ... The `SQUARE` preset gives partials 0 to 7 the ratios 1, 3, 5 ... 15 and the gains 160/k.

<div align="center">
  <img alt="A square built from sines. Two periods of A4: harmonic 1 alone, a sine; 1 + 3; 1 + 3 + 5 + 7; harmonics 1 to 15, the chip's own samples, nearly square with an overshoot at each edge (Gibbs: about 9 percent of the jump). Beside it, the measured level of each harmonic 1 to 15: the odd ones on the 1/k line, the even ones absent" width="100%" src="../0.doc/lab17-square.png">
</div>

The more harmonics, the squarer it gets. But next to each edge the sum overshoots by about 9% of the jump, and more harmonics only make the overshoot narrower: the **Gibbs phenomenon**. Lab 15's square, made from the phase, has no overshoot. Its harmonics go on past half the sample rate and fold back instead. That is [lab 2](../LAB_2---Drawbars/README.md)'s comparison.

## The bench

[`tb_additive`](../2.sim/tb_additive.sv) drives the engine alone and checks every sample and every partial's state against [`additive_model`](../2.sim/additive_model.sv):

- the clocks a sample, with all 32 partials on: under 300;
- the square: each odd harmonic's level against its gain, within 0.1 dB; the even ones absent; the peak (Gibbs) within 1%;
- half the rate: 28 × A4 (12 320 Hz) is muted, 27 × A4 (11 880 Hz) sounds.

The levels come from the sound itself: [`wav_partials.py`](../../../5.sim/0.models/wav_partials.py) takes a Fourier transform at each partial's frequency.

## Try it yourself

1. Give the square 16 odd harmonics instead of 8 (`voicing` in [`lab_17_pkg`](../1.gowin/src/lab_17_pkg.sv)). Does the overshoot shrink? Where does it move?
2. A triangle is its odd harmonics at 1/k², every other one upside down. The gains here are never negative, so build it with all of them the right way up. It looks nothing like a triangle. Does it sound like one?
3. How many partials would a 220 Hz note need to reach 12 kHz? How many clocks would that take?

## Build and run

This step uses lab 17's chip: [build and run it](../README.md#run-it).

[Next: Sound math, plus lab 2: drawbars >](../LAB_2---Drawbars/README.md)<!-- nav -->

-----------
#### End-of-Document
