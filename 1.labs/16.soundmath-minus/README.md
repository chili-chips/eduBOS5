[< Prev: 15. Soundbeeps: oscillators and a first synth](../15.soundbeeps/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# Sound math, minus: subtractive synthesis (planned)

From beeps ([15.soundbeeps](../15.soundbeeps)) to instruments: its oscillators, envelopes and mixer, plus the block that shapes the sound.

**Hardware:**
- **filter:** a low-pass that takes the edge off a square wave; then a state-variable filter: low-, band- and high-pass at once, with a cutoff and a resonance the CPU can sweep;
- **noise:** an LFSR, a shift register with feedback;
- **one voice steering another:** ring modulation and hard sync.

## Subtractive synthesis and the SID

With lab 15's blocks, these make a **subtractive** synthesizer: start from a waveform rich in harmonics (a saw or a pulse buzzes with all of them), then *take away* with the filter what you don't want, and shape the loudness with the envelope. Oscillator, filter, envelope: the recipe of the analog synthesizers of the '70s, and still of most synthesizers today.

Its most famous chip is the **SID** (MOS 6581, 1982), the sound of the Commodore 64. It is this lab on one chip:

| SID | This lab |
|---|---|
| 3 voices, each with its own oscillator | phase accumulators, as many as fit |
| saw, triangle, pulse (with a width you can change), noise | waveforms from the phase; noise from an LFSR: a shift register with feedback, a cousin of [lab 0](../00.GPIO-LED-PushButton)'s moving one |
| an ADSR envelope per voice | the ADSR |
| one filter for all voices: low-, band- or high-pass, with resonance | the state-variable filter |
| ring modulation, hard sync: one voice steering another | the same; and an exercise: what happens when one oscillator resets another? |

The SID's filter is analog, and it varies from chip to chip: two C64s don't sound quite the same. Ours is digital, so every board sounds alike. What the SID did with three voices and a few registers is why C64 music is still played, and composed, today.

The next lab takes the opposite road: [additive synthesis](../17.soundmath-plus), where a sound is built up from sines instead of carved out of a buzz.

**Software:** a filter sweep (the cutoff moved while a note holds: the classic "wah"); a bass line and a lead, SID style.

**Hear it in simulation:** the bench writes a `.wav` file of the mixer's output: tune the filter by ear before the board. The speaker model: [`i2s_wav.sv`](../../5.sim/0.models/i2s_wav.sv).

**The real-life concept:** digital filters: a few multiplies and adds per sample, feedback, and why a filter with too much resonance becomes an oscillator; aliasing. Oscillators and envelopes are inside the Yamaha chip of [19.soundblaster](../19.soundblaster) too, built without multipliers.

[Next: 17. Sound math, plus: additive synthesis >](../17.soundmath-plus/README.md)<!-- nav -->

-----------
#### End-of-Document
