[< Prev: Sound math, minus lab 3: the wah, and the mix](../16.soundmath-minus/LAB_3---WahAndMix/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: 18. Soundsprites: wave tables >](../18.soundsprites/README.md)<!-- nav -->

# Sound math, plus: additive synthesis (planned)

[16.soundmath-minus](../16.soundmath-minus) carved a sound out of a buzz. This lab builds one up instead: add sine waves, each at its own pitch and loudness, until it sounds like an instrument.

**The math:** Fourier: every repeating sound is a sum of sines. A note at 220 Hz is 220 Hz plus some 440, some 660, some 880 Hz: its **harmonics**. How loud each one is gives the sound its colour (timbre). Add only the odd ones, at 1/3, 1/5, 1/7 of the first, and a square wave appears, with the little overshoot at each edge that never goes away (the Gibbs ripple).

**Hardware:**
- **one sine table, many partials:** the phase accumulator of [15.soundbeeps](../15.soundbeeps), time-shared: one datapath computes partial after partial within each sample, as the Yamaha chip of [19.soundblaster](../19.soundblaster) does with its operators;
- **a gain per partial:** a multiply (DSP block) and an add into the sum;
- **an envelope per partial:** in real instruments the high harmonics die first; that is what makes a struck note sound struck.

**Software:**
- drawbars, as on a Hammond organ (a 1935 additive synthesizer made of spinning tone wheels): nine levels, one per harmonic;
- a square and a saw built from their harmonics, side by side with the ones lab 15 makes from the phase, to hear the difference;
- a bell: partials that are *not* whole multiples of the note (inharmonic).

**Hear it in simulation:** the `.wav` file of each run, and its spectrum: the bench's note check ([`wav_notes.py`](../../5.sim/0.models/wav_notes.py)) already finds the pitch with an FFT; here it also reads the level of each harmonic and checks it against the drawbars.

**The real-life concept:** spectrum and timbre; the FFT; time-sharing one datapath over many channels; how many partials fit in one sample period at 108 MHz.

[Next: 18. Soundsprites: wave tables >](../18.soundsprites/README.md): instead of computing each wave, play a recorded one.<!-- nav -->

-----------
#### End-of-Document
