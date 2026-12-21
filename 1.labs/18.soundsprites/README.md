[< Prev: Sound math, plus lab 4: eduSOC, the CPU as the player](../17.soundmath-plus/LAB_4---eduSOC/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: 19. Soundblaster >](../19.soundblaster/README.md)<!-- nav -->

# Soundsprites: wave tables (planned)

A sprite is a small picture the hardware places anywhere on the screen ([20.videosprites](../20.videosprites)). A soundsprite is a small recording the hardware plays at any pitch, any time, any volume: a wave table. The recordings live in the SDRAM ([12.SDRAM](../12.SDRAM)): 64 Mbit is minutes of sound.

**Hardware:**
- **a voice:** an address counter into the recording, with a fractional step: step 1.0 plays it as recorded, 2.0 an octave higher, 0.5 an octave lower;
- **interpolation:** between two samples, a straight line (linear), so a slow step doesn't sound like stairs;
- **loops:** a start and an end point: the attack plays once, the middle repeats for as long as the note is held;
- **fetch ahead:** each voice reads its samples from the SDRAM into a small FIFO before they are due; the SDRAM's bandwidth sets how many voices can play;
- **mixer:** the voices added, with volume and clipping, as in [16.soundmath-minus](../16.soundmath-minus).

**Software:** instruments loaded from the microSD card ([13.solid-storage](../13.solid-storage)) into the SDRAM; a tracker player: MOD files, the song format of the Amiga, whose Paula chip played four such voices in 1985.

**Effects from memory:** with the SDRAM, a voice's past is cheap to keep. Lab 15 described them; this lab builds them. Each needs a **delay line**: a memory written with each sample and read D samples behind.

- **Echo**: out = x + g · x[n − D]. 300 ms is D = 7232 samples, 113 Kbit: 7 of the chip's 46 block RAMs. Feed the output back, y = x + g · y[n − D], and it repeats, each time softer. A g of ½ or ¼ is a shift, not a multiply. For longer delays: [lab 12](../12.SDRAM/README.md)'s SDRAM, 8 MB, holds 174 s.
- **Chorus**: a short delay, 10 to 30 ms, that an LFO moves slowly back and forth, added to the dry sound. The copy is a little late and a little off pitch, so one voice sounds like several players. 30 ms is 723 samples: one block RAM. The delay moves by fractions of a sample, so its read draws a line between two samples, `sine_interp`'s trick.
- **Reverb**: a room sends back thousands of echoes. Schroeder's reverb (1962) fakes them with six delays: four fed back in parallel, 29.7 to 43.7 ms, and two all-pass ones after, 5.0 and 1.7 ms. 158 ms in all, 3816 samples: 61 Kbit, 4 block RAMs.

**Tricks for tables:** a wave table is a sine table grown up, so lab 15's tricks for tables live here (its CORDIC tricks: [lab 15, step 7](../15.soundbeeps/LAB_7---EffectsAndTricks/README.md#tricks-of-the-trade-cordic)). Measured by lab 15's [`tricks.py`](../15.soundbeeps/2.sim/tricks.py), on its 256-entry sine:

<table>
<tr><th><sub>Sine</sub></th><th><sub>Memory</sub></th><th><sub>SINAD, dB</sub></th><th><sub>SFDR, dB</sub></th><th><sub>Largest error</sub></th></tr>
<tr><td><sub>the table (<code>sine_rom</code>)</sub></td><td><sub>256 × 15</sub></td><td><sub>55.0</sub></td><td><sub>60.2</sub></td><td><sub>101</sub></td></tr>
<tr><td><sub>the table, <b>phase dithered</b></sub></td><td><sub>256 × 15</sub></td><td><sub>52.0</sub></td><td><sub><b>98.5</b></sub></td><td><sub>300</sub></td></tr>
<tr><td><sub>a table of 4096 a quarter, brute force</sub></td><td><sub>4096 × 15</sub></td><td><sub>79.1</sub></td><td><sub>84.3</sub></td><td><sub>6.8</sub></td></tr>
<tr><td><sub><b>coarse and fine</b>: the same 4096, from two tables</sub></td><td><sub>256 × 15 + 256 × 8</sub></td><td><sub>78.2</sub></td><td><sub>84.3</sub></td><td><sub>8.2</sub></td></tr>
<tr><td><sub>the table + <b>a Taylor step</b></sub></td><td><sub>256 × 15, 1 multiplier</sub></td><td><sub>94.7</sub></td><td><sub>113.8</sub></td><td><sub>1.1</sub></td></tr>
</table>

**Phase dithering: trade spurs for noise.** The table's error repeats with the waveform, so it comes out as spurs: faint extra tones that the ear picks out. Add a little noise to the phase before its low bits are dropped, up to one entry, and the error no longer repeats. It spreads into a flat hiss instead. The largest spur falls from 60.2 to 98.5 dB below the tone; the total noise rises a little (SINAD 55.0 to 52.0), and one sample can now be 300 off instead of 101. Spurs are what a listener or a radio receiver notices; a hiss 52 dB down mostly is not. The noise costs an LFSR, lab 16's noise generator, and one adder in front of the table.

**Coarse and fine tables (Sunderland).** A bigger table is purer ([lab 15](../15.soundbeeps/LAB_3---BetterTable/README.md): 4096 a quarter gives 79 dB) but costs 16 times the memory. Split the 12-bit address into three 4-bit parts, a, b and c, from coarse to fine:

sin(a + b + c) ≈ sin(a + b) + cos(a) · sin(c)

The first term needs only a and b: a table of 256. The second needs only a and c: another 256, and since sin(c) is tiny, its entries fit in 8 bits. One adder joins them. 5.75 Kbit instead of 60 Kbit, for 78.2 dB instead of 79.1. The dropped part, b's share in the second term, is the small price. Sunderland's DDS chip of 1984 did this, when memory on a chip was dear.

**A Taylor step.** Between two entries, the sine moves as fast as its slope, and a sine's slope is its cosine:

sin(t + d) ≈ sin t + d · cos t

The cosine is the same table, a quarter of a turn on: a second read, which a block RAM's second port gives for free. d is the phase's next 10 bits, and d · cos t is one multiply. 94.7 dB from lab 15's own 256 entries: as clean as `sine_interp`'s line (95.7), but the table stays plain, 15 bits a row, with no slope stored beside each point.

**Store sin − x.** Over the first quarter the sine rises from 0 to 32767, and a straight line from 0 to 32767 is free: it is the address itself, shifted 7 bits (128 an entry). Store only the difference, sin − x: it runs from 37 to 6897, which fits in 13 bits instead of 15. One adder puts x back, and the numbers come out the same, exactly. The idea carries: store only the error of any cheap guess. The better the guess, the fewer bits the table needs.

**An eighth of a wave.** Within 0° to 45°, sin(90° − t) = cos t: a sine table and a cosine table over 0° to 45° cover the quarter between them. For one sine this saves nothing, since two eighths are one quarter. It pays when sin and cos are wanted together (a radio's I and Q, this lab's pan): each angle reads each table once, then swaps or negates. And the smaller angle range helps the other tricks: a Taylor step or sin − x works better over 45° than over 90°.

**History:** the Amiga (Paula, 1985), the Gravis UltraSound (1992) and the Sound Blaster AWE32 (EMU8000, 1994) all played sound this way, and so do most sound chips and software synthesizers since.

**Hear it in simulation:** the `.wav` file of each run; a short recording played at three pitches, checked by the bench's FFT note check.

**The real-life concept:** resampling and interpolation; aliasing when a sample is played too high; memory bandwidth as a budget shared by many voices.

[Next: 19. Soundblaster >](../19.soundblaster/README.md)<!-- nav -->

-----------
#### End-of-Document
