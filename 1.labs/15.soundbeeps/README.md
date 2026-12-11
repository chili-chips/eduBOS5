[< Prev: 14. I2S master](../14.I2S_master/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# Soundbeeps: oscillators and a first synth (planned)

In [08.TetriSaraj-Bare](../08.TetriSaraj-Bare#the-sound-in-clocks) and [14.I2S_master](../14.I2S_master) the CPU computed every sample. Here the hardware makes the tones, and the CPU only says which note, how loud, and when: the start of a synthesizer, out of the Tang Nano 20K's on-board DAC and amplifier (MAX98357A).

**Hardware:**
- **oscillator:** a phase accumulator, one register and one adder: each sample adds a step to the phase, and the step sets the pitch: f = step × sample rate / 2<sup>32</sup>, so a 32-bit phase at 24 kHz tunes to 0.000006 Hz;
- **waveforms from the phase:** the saw is the phase itself, the square its top bit, the triangle the phase folded, a pulse the phase compared with a width;
- **aliasing:** a square wave's sharp edges hold harmonics far above half the sample rate (12 kHz at eduSOC's 24 kHz); sampled, they fold back as tones that are not in the music. Lab 8's square wave has them: hear it in its `.wav` files, find them in the spectrum, then tame them (band-limited waves, a filter, a higher rate);
- **the sine, two ways:**
  - a table in block RAM: a quarter of a period is enough, symmetry gives the rest;
  - **CORDIC:** rotate a vector step by step, by shifts and adds only: no table, no multiplier, one more bit of accuracy per step; pipelined, one step per stage, a new sine every clock;
  - then compare them: LUTs, block RAM, clocks, and the error against the true sine;
- **envelope:** ADSR (attack, decay, sustain, release): how a note starts and dies;
- **mixer:** several voices added, scaled by the FPGA's multipliers, clipped (saturated) instead of wrapped.

**Software:** a note table (each semitone is 2<sup>1/12</sup> above the last: compute the steps), then a tune and chords by writing pitch and envelope registers.

**Measured:** lab 8's software synth spends 359 of the CPU's 4480 clocks on each sample ([the table](../08.TetriSaraj-Bare/README.md#the-sound-in-clocks)). Here `osc_step()`, `wave_square()`, `env_step()`, `vca()`, `mix()` and `i2s_out()` become hardware, and the note's length is counted by it: the CPU's share drops to the sequencer's work once a note. `synth_clocks` measures it again.

**Hear it in simulation:** the bench writes a `.wav` file of the mixer's output; its note check ([`wav_notes.py`](../../5.sim/0.models/wav_notes.py)) measures each note's pitch in cents, as eduSOC's melody check does. The speaker model: [`i2s_wav.sv`](../../5.sim/0.models/i2s_wav.sv).

**The real-life concept:** DDS (direct digital synthesis): the same phase accumulator is in every signal generator and software radio. CORDIC (Volder, 1959, for an aircraft's navigation computer) computed the sines of the first pocket scientific calculator, the HP-35 (1972). And digital signal processing: sample rate, fixed-point numbers, overflow and clipping.

[Next: 16. Sound math, minus: subtractive synthesis >](../16.soundmath-minus/README.md): from these waves to instruments.<!-- nav -->

-----------
#### End-of-Document
