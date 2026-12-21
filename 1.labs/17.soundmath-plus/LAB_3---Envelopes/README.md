[< Prev: Sound math, plus lab 2: drawbars](../LAB_2---Drawbars/README.md) · [Back to **Sound math, plus**](../README.md) · [Next: Sound math, plus lab 4: eduSOC, the CPU as the player >](../LAB_4---eduSOC/README.md)<!-- nav -->

# Sound math, plus lab 3: an envelope per partial, and a bell

An organ holds its sound. A plucked string or a bell does not: its high partials die first, and that is how the ear knows it was struck. So each partial gets an envelope of its own.

## One envelope a partial

Lab 15's ADSR, from [`synth_pkg`](../../../2.rtl/1.lib/synth/synth_pkg.sv), serves every partial: the same `env_prep` and `env_pick`, a level and a stage in each partial's `state_ram` word. Only the length is the note's, so a partial's envelope is attack, decay, sustain, release (`part_env_t`). The note's key goes down and up for all partials of its voice at once; each then moves at its own pace.

Two kinds in this lab:

| Envelope | Attack | Decay | Sustain | Release |
|---|---|---|---|---|
| organ | 5 ms | none | full | 10 ms |
| struck | at once | to 0, at the partial's own pace | 0 | the same as the decay |

`PLUCK` gives harmonic k a decay k times as fast: the first lasts 1.5 s, the eighth 0.19 s. The note starts bright and turns mellow, as a guitar string does.

## Risset's bell

In 1969 Jean-Claude Risset made a bell from 11 sines at Bell Labs. Its partials are **inharmonic**: not whole multiples of the lowest one. Two pairs sit 1 and 1.7 Hz apart, so they **beat**: the slow shimmer of a real bell. Each partial is struck at once and dies at its own pace; the high ones go first.

<div align="center">
  <img alt="Risset's bell from tb_additive, A4: the samples over 1.24 s, a strike that fades. Below, each partial's level over time, partials 4 to 10, each a straight line down to 0, the high ones first; ticks where each envelope reaches 0. Beside it the table: k, ratio, Hz at A4, gain, gone after: 0.56 246.2 Hz 17 2.00 s; 0.56 + 1 Hz 247.2 Hz 11 1.79 s; 0.92 404.8 Hz 17 1.30 s; 0.92 + 1.7 Hz 406.5 Hz 30 1.10 s; 1.19 523.8 Hz 44 0.65 s; 1.7 748.1 Hz 28 0.70 s; 2 880 Hz 24 0.50 s; 2.74 1205.7 Hz 22 0.40 s; 3 1320 Hz 22 0.30 s; 3.76 1654.3 Hz 17 0.20 s; 4.07 1790.9 Hz 22 0.15 s" width="100%" src="../0.doc/lab17-bell.png">
</div>

The numbers are Risset's, as Dodge and Jerse list them in *Computer Music* (1985): a ratio, a loudness and a length for each partial. [`lab_17_pkg`](../1.gowin/src/lab_17_pkg.sv) turns them into partials (`bell`):

- the ratio × 1024 (0.56 is 573);
- a detune of 1 Hz is 696: the step of 1 Hz, 2<sup>32</sup> / 24 107, / 256;
- the gain is the loudness × 16.5;
- the decay is 2<sup>22</sup> / (the length × 2 s × 24 107): partial 4 lasts 0.65 s.

## The bench

[`tb_additive`](../2.sim/tb_additive.sv) strikes the bell at A4 and checks it three ways:

- **on the chip:** each partial's envelope reaches 0 when its decay says, within 2 samples;
- **the peaks:** each partial at its own frequency in the sound; each beating pair as one peak, between its two;
- **the decays, in the sound:** each of partials 4 to 10 fades out on time, within 1%. [`wav_partials.py`](../../../5.sim/0.models/wav_partials.py) follows the partial's level, draws the straight line through 3/4 and 1/4 of its peak and finds where it reaches 0.

## Try it yourself

1. Strike the bell an octave lower (A3). Does it sound like a bigger bell?
2. Take the detune off both pairs. What is gone?
3. Give `PLUCK` the same decay for all eight harmonics. Does it still sound plucked?
4. **Bold:** a gong. Risset made one too: a few partials whose decays are much longer than their attacks. Find the numbers and build it.

## Build and run

This step uses lab 17's chip: [build and run it](../README.md#run-it).

[Next: Sound math, plus lab 4: eduSOC, the CPU as the player >](../LAB_4---eduSOC/README.md)<!-- nav -->

-----------
#### End-of-Document
