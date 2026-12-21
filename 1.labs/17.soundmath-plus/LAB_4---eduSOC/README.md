[< Prev: Sound math, plus lab 3: an envelope per partial, and a bell](../LAB_3---Envelopes/README.md) · [Back to **Sound math, plus**](../README.md) · [Next: 18. Soundsprites: wave tables >](../../18.soundsprites/README.md)<!-- nav -->

# Sound math, plus lab 4: eduSOC, the CPU as the player

In eduSOC the CPU sets the partials and plays the notes. The hardware adds the sines, every sample.

## The registers

eduSOC's [`synth_audio`](../../../2.rtl/1.lib/synth/synth_audio.sv) holds lab 15's voices and lab 16's filter; now also `synth_additive`, with 4 voices of its own. The two sums are added and clipped. `csr.synth` ([`csr.rdl`](../../../6.build/csr_build/csr.rdl), through the PeakRDL flow) gains:

| Register | Fields |
|---|---|
| `ratio` | `ratio` (× 1024, 16 bits), `detune` (× 256, signed, 16 bits: 1 Hz is 696) |
| `tone` | `gain` (0 to 255), `voice` (the additive voice it follows, 0 to 3), `wave` (4 a sine; lab 15's square or saw to compare) |
| `partial` | `num` (0 to 31): a write sets that partial from `ratio`, `tone`, and the envelope in `rise` and `fall` |
| `play` | `add`: the note goes to the additive voice; `step` and `length` as for lab 15's voices |
| `status` | `add_busy`: a bit an additive voice, 1 while its key is down |

The envelope's registers are lab 15's, so a partial is set as a note is: its fields, then one write. A partial never set stays silent.

[`voices.h`](../../../4.sw/drivers/voices.h) adds `hw_envelope(attack, decay, sustain, release)`, `hw_partial(p, voice, ratio, detune, gain, wave)`, `HW_ADD` for `hw_play`, and `hw_add_busy()`.

## organ.c

[`organ.c`](../../../4.sw/examples/organ.c) plays the tune's first line three times on additive voice 0: drawbars 88 8000 000, then 00 8080 800, then Risset's bell. Then a chord, A minor, on three additive voices, nine drawbars each: 27 partials.

```c
drawbars(0, 0, "88 8000 000");             // partials 0 to 8 follow additive voice 0
hw_play(0 | HW_ADD, hw_step(64), samples);  // E4, its partials start together
```

The registration is a string, as organists write it; `drawbars()` turns each digit into a gain.

```sh
cd 6.build && make load APP=organ    # on the board
cd 5.sim && make soc-organ           # in simulation: organ.wav
```

## What the partials cost the CPU

[`synth_clocks.c`](../../../4.sw/examples/synth_clocks.c) also adds nine sines in software (`additive_step()` in [`synth.h`](../../../4.sw/examples/synth.h)): a quarter sine table, a phase, a step and a gain each, as one drawbar note. On the eduSOC bench:

| Work | Clocks | How often |
|---|---|---|
| a sample of nine partials, software: `additive_step()` | 739 | each sample |
| `hw_partial()`: one partial to the hardware | 30 | each partial, when the sound changes |
| a sample of 32 partials, hardware | 0 | |

Nine sines in software take **16%** of the CPU's 4480 clocks a sample; 32 would take about 2630, **59%**, before the CPU does anything else. The hardware takes 0: the CPU writes each partial once, 30 clocks, so a whole 32-partial sound costs it 960 clocks, once, when the sound changes.

## The bench

The eduSOC bench ([`tb_soc`](../../../5.sim/2.soc-rtl/tb_soc.sv), `check_organ`) runs `organ.c` and measures the first note's spectrum from the speaker's samples: the 16', 5⅓' and 8' partials of E4 at their gain, within 3%; the other six drawbars absent, under 1% of it.

## Try it yourself

1. Play the chord with a different registration on each note.
2. Strike the bell on three additive voices at once, a fifth apart. How many partials does that take? Is 32 enough?
3. **Bold:** move one drawbar while a note holds: a `hw_partial()` every 10 ms. Can you hear the steps? How would you make them smooth?

## Build and run

The eduSOC bench: `cd 5.sim && make soc-organ`; the board: `cd 6.build && make load APP=organ`. Lab 17's own chip: [build and run it](../README.md#run-it).

[Next: 18. Soundsprites: wave tables >](../../18.soundsprites/README.md)<!-- nav -->

-----------
#### End-of-Document
