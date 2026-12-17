[< Prev: Soundbeeps lab 5: the envelopes](../LAB_5---Envelopes/README.md) · [Back to **Soundbeeps**](../README.md) · [Next: Soundbeeps lab 7: effects and tricks of the trade >](../LAB_7---EffectsAndTricks/README.md)<!-- nav -->

# Soundbeeps lab 6: the mixer and chords

Four voices on one data path, the clocks they really need, and chords.

## The mix

The waveform times the envelope is the **VCA** (the voltage-controlled amplifier of analog synths); times the voice's level, then the voices are added. Four voices at full swing reach 4 × 32767: past a 16-bit sample. The mixer **clips** the sum to ±32767. Wrapped instead, 32768 would become −32768: from the top of the wave to the bottom in one sample, a crack.

## Four voices, one data path

The four voices sound together; the hardware makes them one after the other. A sample lasts 4480 clocks and a voice needs 24, so one data path serves all four: one oscillator adder, one table, one CORDIC, two multipliers (the FPGA's DSP blocks), one envelope. Each voice keeps only its numbers: its note (`cfg_r`) and its state (phase, level, stage, the samples left).

<table>
<tr><th><sub>Step</sub></th><th><sub>Clocks</sub></th><th><sub>What happens</sub></th></tr>
<tr><td><sub><code>S_LOAD</code></sub></td><td><sub>1</sub></td><td><sub>the voice's note and state into working registers</sub></td></tr>
<tr><td><sub><code>S_PREP</code></sub></td><td><sub>1</sub></td><td><sub>the phase to the waveforms; the envelope's next levels (<code>env_prep</code>)</sub></td></tr>
<tr><td><sub><code>S_PICK</code></sub></td><td><sub>1</sub></td><td><sub>the stage picks one (<code>env_pick</code>); the state back; the CORDIC starts</sub></td></tr>
<tr><td><sub><code>S_WAIT</code></sub></td><td><sub>18</sub></td><td><sub>the sines: 18 clocks counted, the pipelined CORDIC's latency</sub></td></tr>
<tr><td><sub><code>S_VCA</code>, <code>S_LEVEL</code>, <code>S_MIX</code></sub></td><td><sub>3</sub></td><td><sub>× envelope, × level, + sum</sub></td></tr>
</table>

The next section finds that the 18 was never a requirement, and adds two steps, `S_SINE` and `S_PAN`.

After the fourth voice, `S_OUT` clips the sum: the sample is ready 98 clocks after the I2S master asked for it. This is time-multiplexing, as in the chips of the 1980s: the OPL2's eighteen operators share one data path the same way (the SID still built its three voices side by side). It is folding (lab 4, [parallel or sequential](../LAB_4---CordicFolded/README.md#parallel-or-sequential-area-against-throughput)) one level up: four voices folded onto one data path, because a sample has time for many more.

## A requirement, not a number: the voices' clocks

**Where the 24 clocks come from.** They are not a requirement. They are six steps of one clock, plus a wait for the slowest sine, which was the pipelined CORDIC's 18 clocks. The first version wrote that 18 into the sequencer: `S_WAIT` counted 18 clocks, whatever the sine. The rolled CORDIC happened to fit it; the serial one, 380 clocks, would have been read long before its sine was out. A number from one implementation had become a spec. The real requirement is the sample: **4480 clocks for all the voices**, 1120 a voice. Now `S_WAIT` waits for the sine's `done`: a voice takes 24 clocks with the rolled CORDIC, 386 with the serial one, and four of those, 1544 clocks, still fit in a sample. Specify the requirement (a sample every 4480 clocks), not one part's latency.

**The first sample sets the clock.** No sample can be late at power-up: the frames are ours to start. The first version of the I2S master ran its frames from reset, whether or not a sample was there; with the serial CORDIC, whose first sample takes about 1550 clocks, its first frame went out empty, and `tb_lab_15` caught it. Now the master waits: BCLK and the frames start when the FIFO holds its first sample, and that frame carries it. After that, the frames run on their own: every 4480 clocks, never shifted. The requirement is throughput: a sample every 4480 clocks, on average. The FIFO absorbs a late sample now and then, never a steady shortfall. The serial CORDIC makes one every 1550 clocks.

<div align="center">
  <img alt="Four voices at once: a chord. One sample is 4480 clocks at 108 MHz; the 4 voices take 218 of them, the rest idle, room for 82 voices at 54 clocks each, 186 at 24 without the pan. Each voice: LOAD, PREP, PICK, SINE, WAIT for the sine (23), VCA, LEVEL, PAN, PANW for the pan (23), MIX; then OUT, left and right clipped. A chord: voice 1 A3 220 Hz, voice 2 C4 261.63 Hz, voice 3 E4 329.63 Hz at level 96, voice 0 A4 440 Hz at level 160; the sample, left and right, the 4 panned and added, flat where a side passes +-32767. The player gives voices 1, 2, 3 and 0 a note each in four clocks; all four start at the next sample's edge" width="100%" src="../0.doc/lab15-voices.png">
</div>

**The sample budget: room for more than 4 voices.** The I2S master wants a sample every frame: 64 bit clocks of 70 clocks each, **4480 clocks** at 108 MHz. That is the whole requirement. Everything the synth does for one sample must fit in it: a voice takes 6 clocks of steps plus its wait for the sine, and the sample 2 more (`S_IDLE` to `S_LOAD`, `S_OUT`; lab 16 adds about 17 for the filter).

<table>
<tr><th><sub>The sine</sub></th><th><sub>Clocks a voice</sub></th><th><sub>4 voices use</sub></th><th><sub>Voices that fit in 4480</sub></th></tr>
<tr><td><sub>the table, its wait cut to its 2 clocks</sub></td><td><sub>8</sub></td><td><sub>34 (1%)</sub></td><td><sub>559</sub></td></tr>
<tr><td><sub>the rolled CORDIC; the pipelined one, or the table, counted</sub></td><td><sub>24</sub></td><td><sub>98 (2%)</sub></td><td><sub>186</sub></td></tr>
<tr><td><sub>the serial CORDIC</sub></td><td><sub>386</sub></td><td><sub>1546 (35%)</sub></td><td><sub>11</sub></td></tr>
<tr><td><sub><b><code>cordic_rotate</code></b>, twice a voice: the sine with AM, then the pan (this chip)</sub></td><td><sub>54</sub></td><td><sub>218 (5%)</sub></td><td><sub>82</sub></td></tr>
</table>

So yes: the 4-voice limit is not the clock's. Four voices leave 95% of each sample idle; the data path could make 82, or 186 without the pan. Polyphony is set by `VOICES` in [`synth_pkg`](../../../2.rtl/1.lib/synth/synth_pkg.sv), and what grows with it is not time but:

- **the voices' numbers:** about 240 bits each (`cfg_r`, `vs`), in registers. 16 voices are 3840 flops; 186 would be 45 Kbit, three block RAMs, read one voice at a time, as the data path already works.
- **the mix:** `sum` is 20 bits, room for 16 voices at full swing; more voices need more bits, and each a lower level, or the mix clips more often.
- **the player:** someone must give each voice its notes: the tune, or the CPU (`hw_play`), and the voice allocation above.
- **the sine:** with the serial CORDIC, 11 voices are the most; with the table, hundreds. The slower the shared part, the fewer the channels: the same trade, seen from the other side.

The OPL2 (1985) made exactly this trade: at 3.58 MHz, 72 clocks a sample for its 18 operators, 4 clocks each. At 108 MHz our budget is 1120 clocks a voice.

## Chords: polyphony

**Polyphony** is several notes at once. Each note needs its own voice: its own phase (its pitch) and its own envelope (its own start and end). Four voices play a chord of up to four notes; a fifth note at the same time needs a voice to give one up.

<table>
<tr><th><sub>Kind</sub></th><th><sub>Notes at once</sub></th><th><sub>For example</sub></th></tr>
<tr><td><sub>monophonic</sub></td><td><sub>1</sub></td><td><sub>Minimoog (1970), lab 8's tune line alone</sub></td></tr>
<tr><td><sub>polyphonic</sub></td><td><sub>a voice each</sub></td><td><sub>SID: 3 (1982); Prophet-5: 5 (1978); OPL2: 9 (1985); this lab: 4</sub></td></tr>
</table>

**How a chord starts.** The tune is a list of steps: a voice, a note, how long the key is down, and how long until the next step (`tune` in [`lab_15_pkg`](../1.gowin/src/lab_15_pkg.sv)). A step with `after` 0 goes straight on to the next, so the A minor chord, A3, C4 and E4 on voices 1 to 3 and A4 on voice 0, is four `play`s in four clocks. `synth_voices` only notes each order (`start_r`) and takes it when it next makes the voice, so all four notes start at the same sample.

**Which voice.** Here the tune names the voice of each note. In eduSOC the CPU chooses: `hw_play(voice, step, samples)`, with `status.busy` showing which voices still sound. A keyboard player's synth does the same work in software: **voice allocation**, a free voice for each new key, and **voice stealing** when none is free (most often the oldest or the quietest note).

**Room in the mix.** Each voice has its own level: the tune at 160 of 256, the chord's voices at 96. Together they reach 160 + 3 × 96 = 448 of 256: the sum can pass a sample's range, and then the mixer clips it (the flat tops in the drawing). A synth with more voices gives each less room, or lets the player turn them down.

## Build and run

Every step's chip has the four voices and the chords: build [lab 4's](../LAB_4---CordicFolded/README.md#build-and-run), or lab 15's own, below, for the 54-clock voices.

[Next: Soundbeeps lab 7: effects and tricks of the trade >](../LAB_7---EffectsAndTricks/README.md)<!-- nav -->

-----------
#### End-of-Document
