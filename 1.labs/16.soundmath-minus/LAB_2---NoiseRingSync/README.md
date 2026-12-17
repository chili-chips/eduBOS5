[< Prev: Sound math, minus lab 1: the filter](../LAB_1---Filter/README.md) · [Back to **Sound math, minus**](../README.md) · [Next: Sound math, minus lab 3: the wah, and the mix >](../LAB_3---WahAndMix/README.md)<!-- nav -->

# Sound math, minus lab 2: noise, ring modulation, hard sync

A hi-hat needs noise. A bell and a growling lead need two voices working together. All three are a few gates each.

<div align="center">
  <img alt="Noise, and one voice steering another. The LFSR: 23 bits, shifts left; bit 22 xor bit 17 comes in at bit 0. The sample takes 8 bits, spread out as the SID's: 20, 18, 14, 11, 9, 5, 2, 0. 2^23 - 1 = 8 388 607 states before it repeats. 400 noise samples from the seed. From the chip, the first bar: voice 1, the bass, a pulse at A2, the master, dashed lines at its periods; voice 2, a saw set to C4, hard-synced: it starts again with each of the bass's periods; voice 3, a triangle at C5, ring-modulated: its sign flips while voice 2 is in its upper half" width="100%" src="../0.doc/lab16-steer.png">
</div>

## Noise

The noise comes from a 23-bit **LFSR**, a linear-feedback shift register. Each step it shifts left and takes in bit 22 xor bit 17. It visits all 2<sup>23</sup> − 1 = 8 388 607 states except zero before it repeats. At the hi-hat's pitch (C8, 16 steps a period) that takes 2 minutes.

The sample takes 8 of its bits, spread out as in the SID; neighboring bits would only repeat a step later. As in the SID, the LFSR steps each time the voice's phase passes a 16th of a turn. So the note's step sets the noise's color.

The same trick makes the noise of the Commodore 64 and the NES, the scrambling of Wi-Fi and PCIe, and the test patterns of every SerDes.

## Ring modulation

The voice's wave is multiplied by ±1, the sign of the voice before it (its phase's top bit). Out come the sum and the difference of the two pitches: a bell, or a robot.

## Hard sync

When the voice before wraps into a new period, this voice's phase starts again at 0. The pair sounds at the master's pitch, with the slave's color. Move the slave's step and the color changes, not the note.

The SID wires it the same way: voice v follows voice v − 1, and voice 0 follows the last. Both effects read the voice before as it was when the sample began, so the order in which the voices are computed does not matter.

## Try it yourself

1. Give the LFSR the taps of a 15-bit one (x<sup>15</sup> + x<sup>14</sup> + 1). How much shorter is its period? Can you hear it repeat?
2. Move the synced saw's note (`bar()` in `lab_16_pkg`) up and down. The pitch heard stays; what changes?

## Build and run

This step uses lab 16's chip: [build and run it](../README.md#run-it). `tb_noise` checks the LFSR over its whole period.

[Next: Sound math, minus lab 3: the wah, and the mix >](../LAB_3---WahAndMix/README.md)<!-- nav -->

-----------
#### End-of-Document
