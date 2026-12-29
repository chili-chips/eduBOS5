[< Prev: Soundbeeps lab 6: the mixer and chords](../LAB_6---MixerAndChords/README.md) · [Back to **Soundbeeps**](../README.md) · [Next: 16. Sound math, minus: subtractive synthesis >](../../16.soundmath-minus/README.md)<!-- nav -->

# Soundbeeps lab 7: effects and tricks of the trade

A voice placed between two speakers, wobbles in pitch and loudness, and the tricks DDS designers use.

An effect changes a sound after the voice makes it, or changes the voice slowly while it plays. The chip has one, the stereo pan. The others are a short step from what the lab already has:

<table>
<tr><th><sub>Effect</sub></th><th><sub>What it does</sub></th><th><sub>Hardware</sub></th><th><sub>Where</sub></th></tr>
<tr><td><sub><b>pan</b></sub></td><td><sub>places a voice between the speakers</sub></td><td><sub>a rotation: <code>cordic_rotate</code></sub></td><td><sub>this chip</sub></td></tr>
<tr><td><sub><b>tremolo</b></sub></td><td><sub>loudness wobbles, a few times a second</sub></td><td><sub>slow AM: a voice at 5 Hz times the level</sub></td><td><sub>a step from here</sub></td></tr>
<tr><td><sub><b>vibrato</b></sub></td><td><sub>pitch wobbles</sub></td><td><sub>slow FM: the step ± a little</sub></td><td><sub>a step from here</sub></td></tr>
<tr><td><sub><b>wah</b></sub></td><td><sub>a vowel that opens and closes</sub></td><td><sub>a band-pass filter, swept</sub></td><td><sub><a href="../../16.soundmath-minus/README.md">lab 16</a></sub></td></tr>
<tr><td><sub><b>echo</b></sub></td><td><sub>the sound again, later and softer</sub></td><td><sub>a delay line: 300 ms, 8 block RAMs</sub></td><td><sub><a href="../../18.soundsprites/LAB_4---Effects/README.md">lab 18</a></sub></td></tr>
<tr><td><sub><b>chorus</b></sub></td><td><sub>one voice sounds like several</sub></td><td><sub>a short delay that moves: 1 block RAM</sub></td><td><sub><a href="../../18.soundsprites/LAB_4---Effects/README.md">lab 18</a></sub></td></tr>
<tr><td><sub><b>reverb</b></sub></td><td><sub>a room around the sound</sub></td><td><sub>six delays, fed back: 4 block RAMs</sub></td><td><sub><a href="../../18.soundsprites/LAB_4---Effects/README.md">lab 18</a></sub></td></tr>
</table>

## Stereo pan: a turn between two speakers

Turn the voice's sample s by its pan angle θ, from 0° (left) to 90° (right): left = s cos θ, right = s sin θ. That is the constant-power pan law: left² + right² = s², so a voice sounds as loud anywhere between the speakers. In the middle, each side gets 0.71 (−3 dB), not 0.5. The chip runs [`cordic_rotate`](../LAB_4---CordicFolded/README.md#cordic-does-more-than-sines) a second time for each voice, at `S_PAN`: its drawing has the pan law. The tune stays in the middle; the chord spreads out: voice 1 at 22.5°, voice 2 at 45°, voice 3 at 67.5°. lab15.wav is stereo now: listen with headphones. The board's amplifier plays the left channel.

## Modulation: FM, PM, AM, for both sines

<div align="center">
  <img alt="Modulation: change the pitch, the phase or the loudness while it plays. The chain: step, + FM, phase +=, + PM, the sine (table or CORDIC), x AM, the voice. FM, add to the step: vibrato, a slide; the same for both. PM, add to the phase: FM synthesis as the DX7 did it; the same for both, CORDIC takes 20 bits of the phase. AM, multiply the output: tremolo, the envelope, ring modulation; the table needs a multiplier, CORDIC none: start x at A x X0. I and Q, cos and sin of one phase: a radio's mixer; the table needs a second read a quarter turn on, CORDIC gives both. Rotate a vector (I, Q) by the phase: a modem's mixer; the table needs 4 multipliers, CORDIC one rotation" width="100%" src="../0.doc/lab15-modulation.png">
</div>

**Modulation** changes the pitch, the phase or the loudness while a note plays. All three fit the chain the voice already has:

```
step --(+ FM)--> phase += step --(+ PM)--> sine: table or CORDIC --(x AM)--> the voice
```

<table>
<tr><th><sub>Modulation</sub></th><th><sub>What it is for</sub></th><th><sub>The table</sub></th><th><sub>CORDIC</sub></th></tr>
<tr><td><sub><b>FM</b>: add to the step</sub></td><td><sub>vibrato (the pitch wobbles at 5 Hz), a slide from note to note</sub></td><td><sub>the same: both only see the phase</sub></td><td><sub>the same</sub></td></tr>
<tr><td><sub><b>PM</b>: add to the phase</sub></td><td><sub>"FM synthesis" as the Yamaha DX7 did it: one sine's output added to another's phase</sub></td><td><sub>the same; it reads 10 bits of the phase, so a PM smaller than a 1024th of a turn is lost</sub></td><td><sub>the same; it reads 20 bits</sub></td></tr>
<tr><td><sub><b>AM</b>: multiply the output</sub></td><td><sub>tremolo, the envelope (the VCA), ring modulation</sub></td><td><sub>a multiplier, a DSP block (<code>S_VCA</code>)</sub></td><td><sub>none: start x at A, and y ends as A sin. This chip does it: <a href="../LAB_4---CordicFolded/README.md#cordic-does-more-than-sines">lab 4</a></sub></td></tr>
<tr><td><sub><b>I and Q</b>: the cosine with the sine</sub></td><td><sub>a radio's mixer: move a signal to another frequency, single sideband</sub></td><td><sub>a second read, a quarter turn on (the block RAM's second port)</sub></td><td><sub>free: x ends as the cosine, y as the sine</sub></td></tr>
<tr><td><sub><b>rotate a vector</b> (I, Q) by the phase</sub></td><td><sub>a modem's mixer: I cos − Q sin</sub></td><td><sub>4 multipliers</sub></td><td><sub>one rotation: start at (I, Q), not (X0, 0). This chip turns each voice to its pan</sub></td></tr>
</table>

FM and PM are the same for both sines: they change the phase before the sine sees it, and the phase accumulator does not care how the phase becomes a value. Lab 16's hard sync works on the phase too: it sets it back to 0. The difference shows at the other end. A table only looks a value up, so anything more takes multipliers. CORDIC turns a vector: it gives the cosine with the sine, and it scales or turns any vector it starts from, by shifts and adds. That is why radios and modems use it: one CORDIC is a complete mixer. Its price is time, 17 clocks a turn against the table's 2.

This is a taste of FM. [Lab 19](../../19.soundblaster/README.md)'s OPL3 makes it the whole instrument: operators that modulate each other, feedback, 4-operator voices.

## Tremolo and vibrato: slow AM and FM

Both are [Modulation](#modulation-fm-pm-am-for-both-sines) at a rate too slow to hear as a tone. The modulator is a **LFO**, a low-frequency oscillator: one more DDS phase, stepping slowly. 5 Hz is a step of 890 808.

- **Tremolo**: the LFO's sine times the level, so the loudness rises and falls 5 times a second. That is AM, the same multiply as `S_VCA`, or the start length of `cordic_rotate`.
- **Vibrato**: the LFO's sine added to the step, so the pitch rises and falls. A singer's vibrato swings about ±20 cents: the step × 2<sup>±20/1200</sup>, ±1.16 %. That is FM, slow.

## Wah: a swept filter

A **band-pass filter** lets a narrow band of tones through. Move its centre up and down, by a pedal or by an LFO (auto-wah), and the sound says "wah". [Lab 16](../../16.soundmath-minus/README.md) builds a state-variable filter and sweeps it from 240 to 2440 Hz.

## Echo, chorus and reverb: a memory of the past

These need the sound's past: a **delay line**, a memory written with each sample and read some samples behind. [Lab 18](../../18.soundsprites/LAB_4---Effects/README.md) builds them, its delay lines in block RAM.

## Tricks of the trade: CORDIC

Labs 3 and 4 made the lab's own sines lean. These are what DSP and DDS designers reach for next, the tricks behind datasheet numbers. The tricks for tables are in [lab 18](../../18.soundsprites/LAB_5---TableTricks/README.md), whose wave tables need them; these are CORDIC's. None of them is in the chip: each is a few lines of [`tricks.py`](../2.sim/tricks.py), measured the same way as [Accuracy](../LAB_4---CordicFolded/README.md#accuracy-how-clean-a-sine), a 1502 Hz tone and a million samples. Try one in the RTL: they are small.

<table>
<tr><th><sub>Sine</sub></th><th><sub>Memory</sub></th><th><sub>SINAD, dB</sub></th><th><sub>SFDR, dB</sub></th><th><sub>Largest error</sub></th></tr>
<tr><td><sub>CORDIC, 16 steps (the lab's)</sub></td><td><sub>none</sub></td><td><sub>92.1</sub></td><td><sub>104.9</sub></td><td><sub>2.5</sub></td></tr>
<tr><td><sub>CORDIC, 8 steps</sub></td><td><sub>none</sub></td><td><sub>47.0</sub></td><td><sub>56.2</sub></td><td><sub>256</sub></td></tr>
<tr><td><sub>CORDIC, <b>8 steps + one multiply</b></sub></td><td><sub>none, 1 multiplier</sub></td><td><sub>95.4</sub></td><td><sub>108.2</sub></td><td><sub>1.7</sub></td></tr>
</table>

**What "radix" means.** The radix is how many values one digit can take: 10 in decimal, 2 in binary. Hardware that works a digit at a time goes faster in a bigger radix, because it needs fewer digits. Multiply 13 × 11:

- **Radix 2**: 11 is 1011, four digits, so four steps: each adds 13 or 0, shifted one place more.
- **Radix 4**: 11 is 23 in base 4 (2 · 4 + 3), two digits, so two steps: each adds 0, 13, 26 or 39, shifted two places more.

Half the steps, but each step must make 3 · 13, an extra adder. Booth's trick rewrites the digits to −2 to 2, so every multiple is a shift and a sign. Fast multipliers mostly work in radix 4 this way (Booth radix 4).

**Radix-4 CORDIC.** The lab's CORDIC is radix 2: each step chooses up or down, one bit of angle a step, 16 steps. A radix-4 step chooses from −2, −1, 0, 1, 2 turns by atan(4<sup>−i</sup>): two bits a step, 8 steps. The catch: a step that chooses 0 does not stretch the vector, so the gain now depends on the choices, not a constant to pay in advance. And choosing among five needs a look at several bits of z, not only its sign. That is the price of half the steps.

**Half the steps, then one multiply.** After 8 steps the angle left, z, is below half a degree (atan 2<sup>−7</sup> = 0.45°). For so small an angle, sin z ≈ z and cos z ≈ 1, so the last rotation is y + x · z: one multiply in place of the 8 remaining steps. 8 steps alone give 47 dB; 8 steps and the multiply give 95.4 dB, better than all 16 steps (92.1). A DSP block finishes the CORDIC's work in one clock. For the cosine too: a second multiply, x − y · z.

**Carry-save: no ripple.** Each CORDIC step adds 20 bits (x, y) or 21 (z), and an add is slow because a carry may ripple from bit 0 to the top. Carry chains ran through this lab's slow paths in the timing reports. Carry-save keeps x and y each as two numbers, the sum bits and the carry bits, and adds a third number with a row of full adders: every bit at once, nothing ripples. A step then takes the same time at 20 bits as at 8. One real carry-propagate add at the end gives the result. The catch: the turn's direction needs the sign of z, and a carry-save number does not know its sign until that last add. So it goes with the next trick.

**Directions straight from the angle.** z exists only to say "up" or "down" at each step. Past the first steps, atan(2<sup>−i</sup>) is 2<sup>−i</sup> to within the angle's last bit, so with the angle in radians (one multiply by 2π), its own bits, after a small recoding (0 to −1), are the remaining directions. No z adder, no wait for a sign: every direction is known at the start, and x and y can run carry-save, or all steps at once.

**A table first, CORDIC after.** A 16-entry table holds sin and cos of the angle's top 4 bits within the quarter. Start the vector there, and the angle left is under 5.6°: CORDIC skips its first four steps (45° to 7.1°), and the constant gain changes with them. Big systems mix the two this way: a table where it is cheap, shifts and adds where it is not.

**Vectoring: CORDIC backwards.** Rotation turns a vector by an angle. Vectoring turns a vector until y is 0 and reports the angle it took: z = atan2(y, x), and x = the length. That is a phase detector and a magnitude meter, by shifts and adds: an FM radio's demodulator follows how the angle changes. [Try it yourself](../README.md#try-it-yourself), 8.

## Build and run

This step's chip is lab 15's own, in [`1.gowin`](../1.gowin): `cordic_rotate` for AM and the pan. [Run it](../README.md#run-it) builds and simulates it.

```sh
python3 ../2.sim/tricks.py   # the tricks of the trade, measured
```

[Next: 16. Sound math, minus: subtractive synthesis >](../../16.soundmath-minus/README.md)<!-- nav -->

-----------
#### End-of-Document
