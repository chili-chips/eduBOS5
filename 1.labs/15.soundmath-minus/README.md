[Back to **eduBOS5**](../../README.md)

# Sound math, minus: subtractive synthesis (planned)

From beeps ([14.I2S_master](../14.I2S_master)) to instruments: the building blocks of a synthesizer, in hardware, out of the Tang Nano 20K's on-board DAC and amplifier (MAX98357A).

**Hardware:**
- **oscillator:** a phase accumulator, one adder: its step sets the pitch, to a fraction of a hertz;
- **waveforms:** sine from a table, square, triangle, saw from the phase itself;
- **envelope:** ADSR (attack, decay, sustain, release): how a note starts and dies;
- **mixer:** several voices added, scaled by the FPGA's multipliers, clipped instead of wrapped;
- **filter:** a simple low-pass that takes the edge off a square wave.

## Subtractive synthesis and the SID

These blocks make a **subtractive** synthesizer: start from a waveform rich in harmonics (a saw or a pulse buzzes with all of them), then *take away* with the filter what you don't want, and shape the loudness with the envelope. Oscillator, filter, envelope: the recipe of the analog synthesizers of the '70s, and still of most synthesizers today.

Its most famous chip is the **SID** (MOS 6581, 1982), the sound of the Commodore 64. It is this lab on one chip:

| SID | This lab |
|---|---|
| 3 voices, each with its own oscillator | phase accumulators, as many as fit |
| saw, triangle, pulse (with a width you can change), noise | waveforms from the phase; noise from an LFSR: a shift register with feedback, a cousin of [lab 0](../0.GPIO-LED-PushButton)'s moving one |
| an ADSR envelope per voice | the ADSR |
| one filter for all voices: low-, band- or high-pass, with resonance | the low-pass, then the others as an exercise |
| ring modulation, hard sync: one voice steering another | an exercise: what happens when one oscillator resets another? |

The SID's filter is analog, and it varies from chip to chip: two C64s don't sound quite the same. Ours is digital, so every board sounds alike. What the SID did with three voices and a few registers is why C64 music is still played, and composed, today.

The next lab takes the opposite road: [additive synthesis](../16.soundmath-plus), where a sound is built up from sines instead of carved out of a buzz.

**Software:** a note table, playing chords and a tune by writing pitch and envelope registers; a bass line and a lead, SID style.

**Hear it in simulation:** the bench writes a `.wav` file of the mixer's output: tune the envelope by ear before the board. The speaker model: [`i2s_wav.sv`](../../4.sim/0.models/i2s_wav.sv).

**The real-life concept:** digital signal processing: sample rate, fixed-point numbers, overflow and clipping, aliasing. Oscillators and envelopes are inside the Yamaha chip of [18.soundblaster](../18.soundblaster) too, built without multipliers.

-----------
#### End-of-Document
