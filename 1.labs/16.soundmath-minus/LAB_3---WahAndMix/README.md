[< Prev: Sound math, minus lab 2: noise, ring modulation, hard sync](../LAB_2---NoiseRingSync/README.md) · [Back to **Sound math, minus**](../README.md) · [Next: 17. Sound math, plus: additive synthesis >](../../17.soundmath-plus/README.md)<!-- nav -->

# Sound math, minus lab 3: the wah, and the mix

A filter that moves while a note holds is the wah. This step sweeps the cutoff, then shows how the filter joins lab 15's voices.

## The wah

<div align="center">
  <img alt="The wah: a cutoff that moves while a note holds. The cutoff over the bench's samples, up and down between 240 and 2440 Hz. Two moments of the lead, a saw: with the cutoff low, the output is nearly a sine; with it high, the saw's edge comes back. The saw's own pitch does not move; the pitch heard bends by up to 23 cents while the cutoff crosses the note, as the filter's phase there moves with it" width="100%" src="../0.doc/lab16-wah.png">
</div>

The player moves the cutoff a step each sample, from 240 Hz to 2440 Hz and back in about 1.3 s. With the cutoff low, the low-pass leaves little more than the saw's first harmonic, and the sound is dark. With it high, the saw's edge comes back, bright. It is the sound of a wah pedal, and of every synth bass since the Minimoog.

A moving filter also bends the pitch a little. As the cutoff crosses the note, the filter's phase at that frequency moves too, and a moving phase is a small change of frequency. Measured on the tune: the saw going in is exact (0.00 cents), while the first note coming out is 23 cents sharp. The filter's phase predicts 21.

## One voice at a time, and one filter

Lab 15's [`synth_voices`](../../../2.rtl/1.lib/synth/synth_voices.sv) gains a parameter, `SUBTRACTIVE`. With it, each voice also keeps its LFSR and its wrap bit. A voice marked `filt` adds into the **wet** sum, the others into the **dry** one.

After the last voice, the wet sum goes to the filter (`f_start`, `f_x`). Its output comes back (`f_y`), is added to the dry sum, and is clipped. That costs about 17 clocks on top of lab 15's 98 a sample. Lab 15 sets `SUBTRACTIVE = 0`: the same voices, no filter.

## Try it yourself

1. **Bold:** add a second filter for the dry voices, or make a 24 dB low-pass from two state-variable filters in a row. How many clocks a sample, and how many multipliers?

## Build and run

This step uses lab 16's chip: [build and run it](../README.md#run-it).

[Next: 17. Sound math, plus: additive synthesis >](../../17.soundmath-plus/README.md)<!-- nav -->

-----------
#### End-of-Document
