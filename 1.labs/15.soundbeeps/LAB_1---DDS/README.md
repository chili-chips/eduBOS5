[< Prev: 15. Soundbeeps: oscillators and a first synth](../README.md) · [Back to **Soundbeeps**](../README.md) · [Next: Soundbeeps lab 2: sine-wave generators >](../LAB_2---SineGenerators/README.md)<!-- nav -->

# Soundbeeps lab 1: DDS, oscillators and waves

A number that adds a step each sample: any pitch, and the waveforms come off its bits.

## The oscillator: a phase that adds a step

<div align="center">
  <img alt="One phase, six waveforms. phase += step each sample; f = step x 24 107.14 / 2^32; A4: step 78 391 106, 440.00 Hz; the finest step 0.0000056 Hz. The phase rises a step a sample and wraps at a turn. Square: the top bit. Saw: the phase itself. Triangle: the phase folded. Pulse: the phase below a width (64 of 256). Sine (table): a quarter from a table, mirrored. Sine (CORDIC): 16 shift-and-add turns" width="100%" src="../0.doc/lab15-waves.png">
</div>

A voice keeps a 32-bit **phase**. Each sample it adds a **step**; the phase wraps at 2<sup>32</sup>, a full turn. The step sets the pitch:

f = step × 24 107.14 / 2<sup>32</sup>

A4, 440 Hz, is step 78 391 106. One step more is 0.0000056 Hz higher: any note is in tune. Lab 14 needed a remainder trick for this; here the phase carries the remainder by itself.

The waveforms are read off the phase's top bits, with almost no logic:

| Wave | From the phase | Harmonics |
|---|---|---|
| square | the top bit: ±32767 | odd ones, 1/n |
| saw | the phase itself | all, 1/n |
| triangle | the phase folded at half a turn | odd ones, 1/n² |
| pulse | the top byte below `width` | depends on the width |
| sine | a table, or CORDIC (below) | none |

The **note table** holds only the top octave, C9 to B9: twelve steps, each 2<sup>1/12</sup> above the one before. An octave lower is half the step: one shift right. C9 to B9 are above 12 kHz, so they are never played; they keep the most bits for the shifts.

## Aliasing

<div align="center">
  <img alt="Aliasing: lab 08's square wave in its spectrum. The first note of song 1, E4 at 329.63 Hz, a square wave at 24 107 samples a second. Green marks: the odd harmonics below 12 053 Hz. Red marks: where the 37th to the 159th land, folded back, for example 37 x 329.63 = 12 196 Hz sounds at 11 911 Hz. Every peak on a red mark is an alias. Taming it: a sine has no harmonics, a low-pass before they fold (lab 16), band-limited waves, a higher rate" width="100%" src="../0.doc/lab15-alias.png">
</div>

A sampled signal can hold tones only up to half the rate: 12 053 Hz here. A square wave's harmonics go on forever. Those above 12 053 Hz do not vanish: they fold back below it, at tones that are not in the music. The drawing shows lab 8's first note, E4: between its true harmonics stand the folded ones. The sine has no harmonics, so nothing folds; that is why the lab starts with a sine.

## Build and run

This step's chip is lab 15's with no CORDIC: [`lab_15_1`](1.gowin/src/lab_15_1.sv) fixes lab_15's parameters (`CORDIC_NONE`, `ROTATE` 0). S1 steps through the waveforms; "sine (CORDIC)" plays the table's sine.

```sh
cd 1.gowin && gw_sh ../../1.gowin/run-gowin.tcl   # -> impl/pnr/lab_15_1.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_15_1.fs

bash ../3.apicula/run-apicula.sh                  # open tools: -> ../3.apicula/build/lab_15_1.fs
```

Gowin: timing met, Fmax 127.2 MHz; 1450 logic (1263 LUT, 187 ALU), 1679 registers, 1 block RAM, 2 DSP blocks. Apicula (seed 1): met, 117.9 MHz; 1765 LUT4, 362 ALU, 1341 DFF.

The benches are lab 15's, in [`2.sim`](../2.sim): [run them](../README.md#run-it).

[Next: Soundbeeps lab 2: sine-wave generators >](../LAB_2---SineGenerators/README.md)<!-- nav -->

-----------
#### End-of-Document
