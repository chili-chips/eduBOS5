[< Prev: Sound math, plus lab 1: partials](../LAB_1---Partials/README.md) · [Back to **Sound math, plus**](../README.md) · [Next: Sound math, plus lab 3: an envelope per partial, and a bell >](../LAB_3---Envelopes/README.md)<!-- nav -->

# Sound math, plus lab 2: drawbars

In 1935 Laurens Hammond built an additive synthesizer out of spinning metal wheels. Each **tone wheel** makes one sine; nine **drawbars** mix them. Here the drawbars are partial gains.

## Nine bars, nine ratios

The names are organ-pipe lengths: 8' is the note, 16' an octave below, 4' an octave above.

| Bar | 16' | 5⅓' | 8' | 4' | 2⅔' | 2' | 1⅗' | 1⅓' | 1' |
|---|---|---|---|---|---|---|---|---|---|
| ratio to the note | ½ | 1½ | 1 | 2 | 3 | 4 | 5 | 6 | 8 |
| ratio × 1024 | 512 | 1536 | 1024 | 2048 | 3072 | 4096 | 5120 | 6144 | 8192 |

Each bar goes from 0 (in) to 8 (out). A registration is written as nine digits, 16' first: `88 8000 000` is three bars out. A level's gain is 3 a step, so all nine at 8 add to 216 of 255: never clipped.

<div align="center">
  <img alt="Three registrations and their spectra from the chip. JAZZ, 88 8000 000: the 16', 5 1/3' and 8' bars out; their three partials at 164.8, 494.4 and 329.6 Hz on their marks, the rest absent. FULL, 88 8888 888: all nine on their marks. HOLLOW, 00 8080 800: 8', 2 2/3', 1 3/5': the 1st, 3rd and 5th harmonics, a clarinet" width="100%" src="../0.doc/lab17-drawbars.png">
</div>

## The player and its presets

[`drawbar_player`](../1.gowin/src/drawbar_player.sv) stands in for the CPU, as lab 16's `sid_player` does. It sets the 32 partials of a preset, then plays the tune, a note at a time. The presets are a ROM of 9 × 32 words, as a program would hold them; [`lab_17_pkg`](../1.gowin/src/lab_17_pkg.sv) computes it when the chip is built (`voicing`).

| S1 | Preset | Partials |
|---|---|---|
| power-up | `JAZZ` | drawbars 88 8000 000 |
| 1 | `FULL` | 88 8888 888 |
| 2 | `HOLLOW` | 00 8080 800: odd harmonics only |
| 3 | `SQUARE` | odd harmonics 1 to 15 at 160/k |
| 4 | `SQUARE15` | lab 15's square, from the phase: one partial, `wave` square |
| 5 | `SAW` | harmonics 1 to 16 at 100/k |
| 6 | `SAW15` | lab 15's saw, from the phase |
| 7 | `PLUCK` | harmonics 1 to 8, the high ones die first ([lab 3](../LAB_3---Envelopes/README.md)) |
| 8 | `BELL` | Risset's bell ([lab 3](../LAB_3---Envelopes/README.md)) |

**S2** is Hammond's **percussion**: with each note, the 2⅔' partial (the third harmonic) is struck and dies in 250 ms. It takes partial 31, so it works with every preset: a click of brightness at the start of each note. LED4 shows it.

## From the phase, or from sines

`SQUARE15` and `SAW15` keep the first harmonic of `SQUARE` and `SAW` the same height (4/π × 126 = 160, 2/π × 157 = 100). Switch between them and listen.

<div align="center">
  <img alt="The chip's sound, four rows: lab 15's square from the phase, and the square from 8 odd harmonics; lab 15's saw, and the saw from 16 harmonics. Left: three periods of each. Right: the spectra, 0 to 12 kHz in dB. Lab 15's have harmonics all the way up, and aliases between them, the grass of tones folded back from above half the rate. The additive ones stop at their last partial, clean between the harmonics" width="100%" src="../0.doc/lab17-compare.png">
</div>

From the phase, every harmonic is there, up to half the sample rate and past it. Those past it fold back as tones that are not in the note (**aliasing**, lab 15). Built from sines, the sound stops at its last partial: no aliases, but a duller top.

The additive saw falls where lab 15's rises: all its gains are positive. It sounds the same. The ear hears how loud each harmonic is, not its phase.

## The bench

[`tb_lab_17`](../2.sim/tb_lab_17.sv) plays the chip from its pins: power-up, then S1 after every second note through all nine presets, then S2. Each sample against the model, exactly. For each steady note it writes the spectrum checks: each partial at its gain within 0.5 dB (it is within 0.01), a drawbar at 0 absent, lab 15's square and saw against the Fourier series within 1 dB. The largest peak between the harmonics: under −60 dB for the additive sounds, printed for lab 15's.

## Try it yourself

1. Find a registration for a flute (hint: 8' and 4' only) and one for a full church organ. Change `BARS_HOLLOW` in `lab_17_pkg`.
2. Hammond's tone wheels are not quite in tune: its fifths are a little off. Detune the 5⅓' partial by 1 Hz. What do you hear?
3. **Bold:** the Leslie speaker spins and the sound wobbles. Move every partial's detune up and down a little, 6 times a second.

## Build and run

This step uses lab 17's chip: [build and run it](../README.md#run-it).

[Next: Sound math, plus lab 3: an envelope per partial, and a bell >](../LAB_3---Envelopes/README.md)<!-- nav -->

-----------
#### End-of-Document
