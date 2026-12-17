[< Prev: 14. I2S master](../14.I2S_master/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# Soundbeeps: oscillators and a first synth

In [lab 8](../08.TetriSaraj-Bare/README.md#the-sound-in-clocks) and [lab 14](../14.I2S_master/README.md) the CPU or a counter made every sample. Here hardware makes the tones, and the player only says which note, how loud and how long. That is a synthesizer.

**What you'll build:** a chip with four voices. Each voice has an oscillator, six waveforms, an envelope and a place between two speakers; the voices are added, in stereo, and sent over lab 14's I2S master to the board's speaker. A tune player stands in for the CPU: it plays the first line of *Što ću, majko* (lab 8's first song), then four chords. S1 changes the waveform, S2 the envelope.

```
power-up: sine (table), pluck: 11 notes, each within 0.35 cents of its pitch
then chords: 4 voices added, clipped at +-32767, never wrapped
```

**Where it lives:** the phase accumulator is DDS (direct digital synthesis), inside every signal generator, software radio and synthesizer chip. CORDIC (Volder, 1959, for a bomber's navigation computer) computed the sines of the first pocket scientific calculator, the HP-35 (1972).

<div align="center">
  <img alt="Block diagram of lab_15. The 27 MHz oscillator feeds fpga_pll, 108 MHz. S1 and S2 go through button_press to the waveform and pluck or organ. tune_player, in the CPU's place, holds the tune and the note table and says play. synth_voices: 4 voices, one after the other, 54 clocks each: cfg and state per voice, phase += step, square, saw, triangle, pulse, sine_rom, cordic_rotate (the envelope times the sine, then the pan), times the envelope, times the level, the pan and the mix, left and right, clipped to +-32767. The samples go to lab 14's i2s_master (FIFO 32 samples, 24 107 Hz) and on pins 56, 55, 54, 51 to the MAX98357A and the speaker. In eduSOC the CPU is the player: csr.synth, voices.h, beeps.c" width="100%" src="0.doc/lab15-blocks.png">
</div>

## How it works

The lab comes in two parts.

- **[Part 1: a first sound](#part-1-a-first-sound)** takes the quickest way to each piece: a plain table, a pipelined CORDIC, a fixed count of clocks a voice. It works, and it is what you would build first.
- **[Part 2: engineering is constant improvement](#part-2-engineering-is-constant-improvement)** asks each piece what it really needs, and does better: half a step, a straight line, a folded CORDIC, a requirement in place of a number, one CORDIC for four jobs.

The chip on the board is Part 2's.

### Part 1: a first sound

#### The oscillator: a phase that adds a step

<div align="center">
  <img alt="One phase, six waveforms. phase += step each sample; f = step x 24 107.14 / 2^32; A4: step 78 391 571, 440.00 Hz; the finest step 0.0000056 Hz. The phase rises a step a sample and wraps at a turn. Square: the top bit. Saw: the phase itself. Triangle: the phase folded. Pulse: the phase below a width (64 of 256). Sine (table): a quarter from a table, mirrored. Sine (CORDIC): 16 shift-and-add turns" width="100%" src="0.doc/lab15-waves.png">
</div>

A voice keeps a 32-bit **phase**. Each sample it adds a **step**; the phase wraps at 2<sup>32</sup>, a full turn. The step sets the pitch:

f = step × 24 107.14 / 2<sup>32</sup>

A4, 440 Hz, is step 78 391 571. One step more is 0.0000056 Hz higher: any note is in tune. Lab 14 needed a remainder trick for this; here the phase carries the remainder by itself.

The waveforms are read off the phase's top bits, with almost no logic:

| Wave | From the phase | Harmonics |
|---|---|---|
| square | the top bit: ±32767 | odd ones, 1/n |
| saw | the phase itself | all, 1/n |
| triangle | the phase folded at half a turn | odd ones, 1/n² |
| pulse | the top byte below `width` | depends on the width |
| sine | a table, or CORDIC (below) | none |

The **note table** holds only the top octave, C9 to B9: twelve steps, each 2<sup>1/12</sup> above the one before. An octave lower is half the step: one shift right. C9 to B9 are above 12 kHz, so they are never played; they keep the most bits for the shifts.

#### Aliasing

<div align="center">
  <img alt="Aliasing: lab 08's square wave in its spectrum. The first note of song 1, E4 at 329.63 Hz, a square wave at 24 107 samples a second. Green marks: the odd harmonics below 12 053 Hz. Red marks: where the 37th to the 159th land, folded back, for example 37 x 329.63 = 12 196 Hz sounds at 11 911 Hz. Every peak on a red mark is an alias. Taming it: a sine has no harmonics, a low-pass before they fold (lab 16), band-limited waves, a higher rate" width="100%" src="0.doc/lab15-alias.png">
</div>

A sampled signal can hold tones only up to half the rate: 12 053 Hz here. A square wave's harmonics go on forever. Those above 12 053 Hz do not vanish: they fold back below it, at tones that are not in the music. The drawing shows lab 8's first note, E4: between its true harmonics stand the folded ones. The sine has no harmonics, so nothing folds; that is why the lab starts with a sine.

#### The sine, two ways

There are two ways to a sine: **look it up** in a memory, or **compute it**.

**A table:** [`sine_rom`](../../2.rtl/1.lib/synth/sine_rom.sv) holds a quarter period, 256 entries of 15 bits; the other three quarters are the same numbers mirrored and negated. The phase's top 10 bits pick the entry: bit 9 the sign, bit 8 the mirror, bits 7 to 0 the address. The table sits in one block RAM; its script, [`sine_rom.py`](../../2.rtl/1.lib/synth/sine_rom.py), writes it.

**How a table answers in 2 clocks.** A table is not searched. The phase's bits *are* the address: the block RAM's decoder turns 8 address bits into one of 256 row selects at once, and that row's 15 bits come out. A table of 256 entries or of 16 384 answers in the same one read; software is the same, where `sine[i]` is one load, not a loop. Clock 1 is that read, clock 2 the sign. What a bigger table costs is memory, not time.

**A sample, not a wave.** In this lab "a sine" always means one sine sample: one 16-bit value, the sine of one phase. The table does not hold a wave that is played out entry by entry. Its 256 entries, mirrored and negated, give **1024 points a period**, and the phase's top 10 bits pick one of them for each sample. How many samples a period a voice plays depends on its note: 24 107 / 440 = 54.8 for A4. So each sample jumps about 19 of the 1024 points, and lands on different points from one period to the next. The step between points is the table's error: up to 101 where the sine is steepest. `sine_interp` and CORDIC read 20 bits of the phase: 2<sup>20</sup> positions a period.

**CORDIC, pipelined:** [`cordic_sine`](../../2.rtl/1.lib/synth/cordic_sine.sv) starts with a vector (X0, 0) and turns it toward the angle in 16 steps. Step i turns by ±atan(2<sup>−i</sup>): 45°, 26.6°, 14.0° and so on, up or down by the angle still left. A turn by atan(2<sup>−i</sup>) is a shift and an add:

```systemverilog
if (z[i] >= 0) begin  // turn up
  x[i+1] <= x[i] - (y[i] >>> i);
  y[i+1] <= y[i] + (x[i] >>> i);
  z[i+1] <= z[i] - cordic_atan(i);
end
```

Each turn also stretches the vector a little; X0 = 1 / 1.6468 pays for all 16 in advance. After the last, y is the sine. One stage a step: 16 stages, a new sine sample every clock, 18 clocks late. No table, no multiplier, one more bit of accuracy a step.

Both work. S1 lets you hear both, and to the ear they are the same. Each was the first idea that worked; Part 2 shows what each costs, and how to do better.

#### The envelope

<div align="center">
  <img alt="How a note starts and dies: ADSR. The envelopes of lab_15's two sounds, by synth_pkg's rules: the pluck goes up in 3 ms, down toward 0 over 400 ms, and its key goes up at 285 ms (release, a few ms); the organ goes up in 10 ms, is held, and its key goes up at 611 ms, 50 ms down. From tb_lab_15: the first note's first 10 ms, the attack in 72 samples; a chord of 4 voices, flat where the sum passes +-32767. Attack: up by attack_step a sample to full. Decay: down by decay_step to the sustain level. Sustain: held while the key is down. Release: down by release_step to 0. The level is 22 bits; the top 16 multiply the waveform. A sum past +-32767 is clipped; wrapped, it would jump to the other side, a loud crack" width="100%" src="0.doc/lab15-adsr.png">
</div>

A tone that starts and stops at full loudness clicks. An **envelope** shapes it, four stages long:

| Stage | What the level does | Set by |
|---|---|---|
| **A**ttack | up to full, a step a sample | `attack_step` |
| **D**ecay | down to the sustain level | `decay_step` |
| **S**ustain | held while the key is down | `sustain_level`, `length` |
| **R**elease | the key is up: down to 0 | `release_step` |

A pluck has a short attack and no sustain: it dies away by itself. An organ holds full loudness until the key goes up. A new note starts its attack from the level it has now, so a note played over another does not click.

##### How the hardware makes it

<div align="center">
  <img alt="The envelope in hardware. The stages, as stage holds them: IDLE, play, ATTACK, full, DECAY, at sustain, SUSTAIN; key up from ATTACK, DECAY or SUSTAIN to RELEASE; RELEASE at 0 to IDLE; play again goes up from the level now. Key up: the player's stop, or left, the samples the key is down, reaching 0. Each voice keeps level (22 bits), stage, key, left (24 bits). Two clocks a sample in synth_voices: S_PREP, env_prep, every next level at once: level + attack_step, level - decay_step, level - release_step, the sustain level, and the key; registered; S_PICK, env_pick, the stage chooses one; the state written back, the level's top 16 bits times the wave. From a time to a step: step = 2^22 / (t x 24107): pluck attack 3 ms 58254, pluck decay 400 ms 435, organ attack 10 ms 17399, organ release 50 ms 3480" width="100%" src="0.doc/lab15-envelope.png">
</div>

The envelope is a number and a small state machine for each voice, brought one sample on each time the voice is made. A voice keeps four things (`voice_state_t` in [`synth_pkg`](../../2.rtl/1.lib/synth/synth_pkg.sv)):

<table>
<tr><th><sub>Field</sub></th><th><sub>Bits</sub></th><th><sub>What it is</sub></th></tr>
<tr><td><sub><code>level</code></sub></td><td><sub>22</sub></td><td><sub>the loudness now: 0 to 4 194 303 (<code>ENV_MAX</code>, full)</sub></td></tr>
<tr><td><sub><code>stage</code></sub></td><td><sub>3</sub></td><td><sub>IDLE, ATTACK, DECAY, SUSTAIN, RELEASE</sub></td></tr>
<tr><td><sub><code>key</code></sub></td><td><sub>1</sub></td><td><sub>the key is down</sub></td></tr>
<tr><td><sub><code>left</code></sub></td><td><sub>24</sub></td><td><sub>samples left with the key down, from the note's <code>length</code></sub></td></tr>
</table>

Each sample, in two clocks:

1. **`env_prep`** (`S_PREP`) handles the key: `play` sets ATTACK, the key down and `left` to the length; a stop, or `left` at its last sample, lifts the key and sets RELEASE; otherwise `left` counts down. In the same clock three adders compute every level the stage might want: level + `attack_step`, level − `decay_step`, level − `release_step`. Their 23rd bit says "past full" or "below 0".
2. **`env_pick`** (`S_PICK`) lets the stage choose one: ATTACK takes the sum, or full and DECAY once it passes the top; DECAY goes down until the sustain level, then SUSTAIN; RELEASE goes down to 0, then IDLE. The new state goes back into the voice.

Computing all three and choosing afterwards is quicker than choosing first: the adders work while the stage is still being read. One clock was still too short for add, compare and choose in a row at 108 MHz, so a register splits them.

The steps come from times. A full swing, 2<sup>22</sup>, in t seconds at 24 107 samples a second needs step = 2<sup>22</sup> / (t × 24 107): the pluck's 3 ms attack is 58 254, its 400 ms decay 435 ([`lab_15_pkg`](1.gowin/src/lab_15_pkg.sv)). The level moves in straight lines. Analog envelopes follow an RC curve, fast first, then slower; a straight line sounds close, and costs only an adder.

The level's top 16 bits then multiply the waveform.

#### The mix

The waveform times the envelope is the **VCA** (the voltage-controlled amplifier of analog synths); times the voice's level, then the voices are added. Four voices at full swing reach 4 × 32767: past a 16-bit sample. The mixer **clips** the sum to ±32767. Wrapped instead, 32768 would become −32768: from the top of the wave to the bottom in one sample, a crack.

#### Four voices, one data path

The four voices sound together; the hardware makes them one after the other. A sample lasts 4480 clocks and a voice needs 24, so one data path serves all four: one oscillator adder, one table, one CORDIC, two multipliers (the FPGA's DSP blocks), one envelope. Each voice keeps only its numbers: its note (`cfg_r`) and its state (phase, level, stage, the samples left).

<table>
<tr><th><sub>Step</sub></th><th><sub>Clocks</sub></th><th><sub>What happens</sub></th></tr>
<tr><td><sub><code>S_LOAD</code></sub></td><td><sub>1</sub></td><td><sub>the voice's note and state into working registers</sub></td></tr>
<tr><td><sub><code>S_PREP</code></sub></td><td><sub>1</sub></td><td><sub>the phase to the waveforms; the envelope's next levels (<code>env_prep</code>)</sub></td></tr>
<tr><td><sub><code>S_PICK</code></sub></td><td><sub>1</sub></td><td><sub>the stage picks one (<code>env_pick</code>); the state back; the CORDIC starts</sub></td></tr>
<tr><td><sub><code>S_WAIT</code></sub></td><td><sub>18</sub></td><td><sub>the sines: 18 clocks counted, the pipelined CORDIC's latency</sub></td></tr>
<tr><td><sub><code>S_VCA</code>, <code>S_LEVEL</code>, <code>S_MIX</code></sub></td><td><sub>3</sub></td><td><sub>× envelope, × level, + sum</sub></td></tr>
</table>

Part 2 finds that the 18 was never a requirement, and adds two steps, `S_SINE` and `S_PAN`: see [A requirement, not a number](#a-requirement-not-a-number-the-voices-clocks).

After the fourth voice, `S_OUT` clips the sum: the sample is ready 98 clocks after the I2S master asked for it. This is time-multiplexing, as in the chips of the 1980s: the OPL2's eighteen operators share one data path the same way (the SID still built its three voices side by side). It is folding ([Part 2](#parallel-or-sequential-area-against-throughput)) one level up: four voices folded onto one data path, because a sample has time for many more.

#### Chords: polyphony

**Polyphony** is several notes at once. Each note needs its own voice: its own phase (its pitch) and its own envelope (its own start and end). Four voices play a chord of up to four notes; a fifth note at the same time needs a voice to give one up.

<table>
<tr><th><sub>Kind</sub></th><th><sub>Notes at once</sub></th><th><sub>For example</sub></th></tr>
<tr><td><sub>monophonic</sub></td><td><sub>1</sub></td><td><sub>Minimoog (1970), lab 8's tune line alone</sub></td></tr>
<tr><td><sub>polyphonic</sub></td><td><sub>a voice each</sub></td><td><sub>SID: 3 (1982); Prophet-5: 5 (1978); OPL2: 9 (1985); this lab: 4</sub></td></tr>
</table>

**How a chord starts.** The tune is a list of steps: a voice, a note, how long the key is down, and how long until the next step (`tune` in [`lab_15_pkg`](1.gowin/src/lab_15_pkg.sv)). A step with `after` 0 goes straight on to the next, so the A minor chord, A3, C4 and E4 on voices 1 to 3 and A4 on voice 0, is four `play`s in four clocks. `synth_voices` only notes each order (`start_r`) and takes it when it next makes the voice, so all four notes start at the same sample.

**Which voice.** Here the tune names the voice of each note. In eduSOC the CPU chooses: `hw_play(voice, step, samples)`, with `status.busy` showing which voices still sound. A keyboard player's synth does the same work in software: **voice allocation**, a free voice for each new key, and **voice stealing** when none is free (most often the oldest or the quietest note).

**Room in the mix.** Each voice has its own level: the tune at 160 of 256, the chord's voices at 96. Together they reach 160 + 3 × 96 = 448 of 256: the sum can pass a sample's range, and then the mixer clips it (the flat tops in the drawing). A synth with more voices gives each less room, or lets the player turn them down.

### Part 2: engineering is constant improvement

Part 1 works, and each piece of it was the first idea that did. Here each piece is asked what it really needs. The answers are the everyday tools of DSP design: an offset, interpolation, folding, a requirement written down, and one algorithm doing four jobs. The sine now comes five ways, from all memory to all logic, and from a sine sample every clock to one every 379 clocks:

<div align="center">
  <img alt="The sine, five ways: look it up, or compute it. CORDIC turns a vector toward the angle by shifts and adds: start at (X0, 0), X0 = 1/1.6468, turn by +-atan(2^-i): 45, 26.6, 14.0, 7.1 degrees. One stage: if z >= 0 turn up, else down: x' = x -+ (y >>> i), y' = y +- (x >>> i), z' = z -+ atan(2^-i). Pipelined: 16 stages, a sine sample every clock. Rolled: one stage used 16 times, every 17 clocks. Serial: one stage a bit wide, used 16 x 21 times, every 379 clocks. The error against round(32767 sin) over the first quarter turn, from tb_sine: the table up to 101 where the sine is steepest, CORDIC within 2, the table and a line within 1. sine_rom: 24 LUT, 16 ALU, 17 FF, 1 block RAM; every clock, 2 clocks; error 101, RMS 41.05. sine_interp: 34 LUT, 53 ALU, 54 FF, 1 block RAM, 1 DSP; every clock, 3 clocks; error 1, RMS 0.47. cordic_sine: 814 LUT, 1727 ALU, 895 FF, +1137 logic and +889 FF in lab_15; every clock, 18 clocks. Rolled: 341 LUT, 137 ALU, 82 MUX, 102 FF, +461 logic, +90 FF; every 17 clocks, 18 clocks. Serial: 175 LUT, 48 ALU, 66 MUX, 99 FF, +169 logic, +91 FF; every 379 clocks, 380 clocks. All three CORDICs: error 2, RMS 0.64" width="100%" src="0.doc/lab15-cordic.png">
</div>

#### A better table

**Half a step in: entry i is sin(2π (i + ½) / 1024), not sin(2π i / 1024).** No entry lands on 0° or 90°. Every entry sits in the middle of its 1024th of a turn. That buys two things:

- **The mirror is one row of inverters.** The second quarter is the first, read backwards. With entries in the middle, entry i mirrors to 255 − i, which is `~i`: no adder. With entries on the grid, the mirror of i is 256 − i: a subtractor, and an entry 256, sin(90°), that needs a 257th row (a 512-deep block). The cheap mirror, `~i`, on a grid table is off by a step at every quarter. The table can't tell, the spectrum can: 50.6 dB SINAD instead of 55.0, its largest spur 54.2 dB below instead of 60.2.
- **No lag.** The phase's lower 22 bits are dropped, so the real phase lies anywhere in its step. On the grid, the table answers for the step's start: on average half a step late, and up to 201 off where the sine is steepest. In the middle, it answers for the average: up to 101 off, either way.

<table>
<tr><th><sub>Entries (1024 a period)</sub></th><th><sub>Rows</sub></th><th><sub>Mirror</sub></th><th><sub>SINAD, dB</sub></th><th><sub>Largest spur, dB below</sub></th><th><sub>Largest error</sub></th></tr>
<tr><td><sub><b>in the middle, i + ½</b> (sine_rom)</sub></td><td><sub>256</sub></td><td><sub><code>~i</code>, free</sub></td><td><sub>55.0</sub></td><td><sub>60.2</sub></td><td><sub>101</sub></td></tr>
<tr><td><sub>on the grid, i</sub></td><td><sub>257</sub></td><td><sub>256 − i, a subtractor</sub></td><td><sub>55.0</sub></td><td><sub>60.2</sub></td><td><sub>201: half a step late</sub></td></tr>
<tr><td><sub>on the grid, mirrored cheaply</sub></td><td><sub>256</sub></td><td><sub><code>~i</code>: wrong by a step</sub></td><td><sub>50.6</sub></td><td><sub>54.2</sub></td><td><sub>201</sub></td></tr>
</table>

The purity is the same for the first two: half a step late is the same tone, only delayed. The gain is hardware: a power-of-two table and no adder in the address. A phase that must match another (two voices in quadrature, a sine against its cosine) also wants the lag gone. Negation needs no such care: the third and fourth quarters are the first two, negated, so all three tables cancel every even harmonic and have no DC.

In the code, the offset is the `+ 0.5` in [`sine_rom.py`](../../2.rtl/1.lib/synth/sine_rom.py), and the free mirror is one line of [`sine_rom`](../../2.rtl/1.lib/synth/sine_rom.sv):

```python
values = [round(32767 * math.sin(2 * math.pi * (i + 0.5) / (4 * N))) for i in range(N)]
```

```systemverilog
assign addr = phase[8] ? ~phase[7:0] : phase[7:0];  // the second quarter: read backwards
```

Entry 0 is 101, not 0, and entry 255 is 32767: sin(2π × 255.5 / 1024) rounds to it. [`sine_interp`](../../2.rtl/1.lib/synth/sine_interp.sv) does the opposite, on purpose: a line needs both its ends, so its points sit on the grid, sin(2π j / 1024), and the 257th, sin 90°, lives in entry 255's slope. Its mirror is still `~j`, with the way along the line reversed: 1024 − f.

<div align="center">
  <img alt="A table answers in one read, whatever its size. The phase's top 10 bits: bit 9 the sign, bit 8 the mirror, bits 7 to 0 the address, 0 to 255. A decoder turns 8 bits into 256 row selects, each an AND of the 8 bits or their inverses; exactly one is 1. Row 163, 27629, is lit and read: clock 1 the row read, q; clock 2 the sign, plus or minus q: the sine. One read, 256 rows or 16 384; in software sine[i] is one load, not a loop. What accuracy costs a table, each 4 times the entries 12 dB more: 256 a quarter (sine_rom) 55.0 dB, 1 block RAM, largest error 101; 1024: 67.1 dB, 1 block RAM, 25.6; 4096: 79.1 dB, 4 block RAMs, 6.8; 16 384, CORDIC's accuracy: 90.4 dB, 14 of the chip's 46 block RAMs, 2.1; 65 536: 97.0 dB, 960 Kbit, more than the chip's 828, 0.9; 256 and a line (sine_interp): 95.7 dB, 1 block RAM and 1 multiplier, 1.0. A line between two points t(j) and t(j + 1): sine = t(j) + d(j) x f / 1024, d(j) = t(j + 1) - t(j) in the same entry. Memory or math: the error left is the curve between two points, at most 0.15" width="100%" src="0.doc/lab15-lookup.png">
</div>

**And memory is what accuracy costs a table.** Each 4 times the entries give 2 more bits, 12 dB (measured by [`sine_spectrum.py`](2.sim/sine_spectrum.py); block RAMs by Yosys):

<table>
<tr><th><sub>Entries a quarter</sub></th><th><sub>Bits</sub></th><th><sub>Block RAMs (18 Kbit)</sub></th><th><sub>Largest error</sub></th><th><sub>SINAD</sub></th></tr>
<tr><td><sub><b>256</b> (<code>sine_rom</code>)</sub></td><td><sub>4 Kbit</sub></td><td><sub>1</sub></td><td><sub>101</sub></td><td><sub>55.0 dB</sub></td></tr>
<tr><td><sub>1024</sub></td><td><sub>15 Kbit</sub></td><td><sub>1</sub></td><td><sub>25.6</sub></td><td><sub>67.1</sub></td></tr>
<tr><td><sub>4096</sub></td><td><sub>60 Kbit</sub></td><td><sub>4</sub></td><td><sub>6.8</sub></td><td><sub>79.1</sub></td></tr>
<tr><td><sub>16 384: CORDIC's accuracy</sub></td><td><sub>240 Kbit</sub></td><td><sub>14 of the chip's 46</sub></td><td><sub>2.1</sub></td><td><sub>90.4</sub></td></tr>
<tr><td><sub>65 536</sub></td><td><sub>960 Kbit</sub></td><td><sub>does not fit: the chip has 828 Kbit</sub></td><td><sub>0.9</sub></td><td><sub>97.0</sub></td></tr>
<tr><td><sub><b>256 and a line</b> (<code>sine_interp</code>)</sub></td><td><sub>6 Kbit</sub></td><td><sub>1, and 1 multiplier</sub></td><td><sub>1.0</sub></td><td><sub>95.7</sub></td></tr>
</table>

**A table and a line:** [`sine_interp`](../../2.rtl/1.lib/synth/sine_interp.sv) keeps 256 entries, but draws a straight line between two of them. Its entry j holds a point, t(j), and the slope to the next, d(j) = t(j + 1) − t(j), so one read gives both ends of the line. The phase's low 10 bits, f, say how far along:

```systemverilog
e    <= entry(j);                          // 1: the ROM: {d, t}
dx   <= e[22:15] * f1;                     // 2: d x f, one multiplier
sine <= t2 + 16'((dx + 19'd512) >> 10);    // 3: t + d x f / 1024 (and the sign)
```

The error falls from 101 to 1, better than CORDIC, for one multiplier (a DSP block) and a clock. A little math beats a lot of memory: matching it by brute force takes 64 times the table.

#### CORDIC, folded: rolled and serial

**CORDIC, rolled:** [`cordic_sine_rolled`](../../2.rtl/1.lib/synth/cordic_sine_rolled.sv) builds the step once and runs it 16 times, a step a clock. A counter `i` says which step it is; x, y and z go back into the same step:

```systemverilog
if (turn == 1'b1) begin  // up while z >= 0
  x <= add_sub(x, y >>> i, up);
  y <= add_sub(y, x >>> i, ~up);
  z <= add_sub_z(z, cordic_atan(int'(i)), up);
end
```

The same steps in the same order on the same widths: the same sine for every phase (`tb_sine` checks all 65 536). It also comes 18 clocks after its phase, but a new phase goes in only every 17 clocks. [`cordic_rotate`](#cordic-does-more-than-sines), which the chip uses, is built on it.

**CORDIC, bit-serial:** [`cordic_sine_serial`](../../2.rtl/1.lib/synth/cordic_sine_serial.sv) folds once more: not a step a clock, but one bit of a step. x, y and z are shift registers, lowest bit first. Each clock adds their bit 0 in three adders of one bit, and shifts the new bit in at the top; the carry waits in a flop for the next bit:

```systemverilog
x  <= {xa ^ xb ^ x_sub ^ xc_in, x[L-1:1]};  // the new bit in at the top
xc <= carry(xa, xb ^ x_sub, xc_in);         // its carry, for the next bit
```

The barrel shifter is gone. While x adds its bit k, bit k + i of y sits in place i of y's register: `xb = tap(y, ys, i, k)` picks one bit of 16. A pass of 21 clocks loads x, y and z, 16 passes make the steps, one more rounds: 18 × 21 clocks, the sample 380 clocks after its phase. The same numbers again, for every phase.

<table>
<tr><th><sub></sub></th><th><sub><code>sine_rom</code></sub></th><th><sub><code>sine_interp</code></sub></th><th><sub><code>cordic_sine</code> (pipelined)</sub></th><th><sub><code>cordic_sine_rolled</code></sub></th><th><sub><code>cordic_sine_serial</code></sub></th></tr>
<tr><td><sub>alone (Yosys, <code>synth_gowin</code>)</sub></td><td><sub>24 LUT, 16 ALU, 17 FF, 1 block RAM</sub></td><td><sub>34 LUT, 53 ALU, 54 FF, 1 block RAM, 1 multiplier</sub></td><td><sub>814 LUT, 1727 ALU, 1 MUX, 895 FF</sub></td><td><sub>341 LUT, 137 ALU, 82 MUX, 102 FF</sub></td><td><sub>175 LUT, 48 ALU, 66 MUX, 99 FF</sub></td></tr>
<tr><td><sub>in lab_15 (Gowin), more than without it</sub></td><td><sub>1 block RAM</sub></td><td><sub></sub></td><td><sub>+1137 logic, +889 registers</sub></td><td><sub>+461 logic, +90 registers</sub></td><td><sub>+169 logic, +91 registers</sub></td></tr>
<tr><td><sub>a new sine sample</sub></td><td><sub>every clock</sub></td><td><sub>every clock</sub></td><td><sub>every clock</sub></td><td><sub>every 17 clocks</sub></td><td><sub>every 379 clocks</sub></td></tr>
<tr><td><sub>clocks from a phase to its sample</sub></td><td><sub>2</sub></td><td><sub>3</sub></td><td><sub>18</sub></td><td><sub>18</sub></td><td><sub>380</sub></td></tr>
<tr><td><sub>largest error, RMS (of 32767)</sub></td><td><sub>101, 41.05</sub></td><td><sub>1, 0.47</sub></td><td><sub>2, 0.64</sub></td><td><sub>2, 0.64</sub></td><td><sub>2, 0.64</sub></td></tr>
</table>

Which one wins? On this FPGA, with block RAM and multipliers to spare, the table and its line: 1 block RAM, 1 multiplier, a sine sample every clock, the error 1. CORDIC wins where there is no RAM and no multiplier, for an angle no table can hold (32 bits), or when you want more than a sine (see Modulation, below). S1 lets you hear the table and the CORDIC: to the ear they are the same. eduSOC keeps only the table (`CORDIC_NONE`): the pipelined CORDIC cost the full SoC its 108 MHz.

#### Parallel or sequential: area against throughput

<div align="center">
  <img alt="Parallel or sequential: area against throughput. Pipelined, cordic_sine: 16 stages side by side, each shift fixed wires, each angle a constant. Rolled, cordic_sine_rolled: one 20-bit step fed back 16 times, a counter i, 2 barrel shifters (20 bits, 16 ways), an atan ROM of 16 angles. Serial, cordic_sine_serial: a load pass of 21 clocks, 3 adders of 1 bit with their carries in flops, x, y, z as 21-bit shift registers, 16 x 21 clocks plus 21 to round; counters k and p, 2 taps of 1 bit of 16, the atan ROM read a bit at a time. Sines a second: needed 96 428; serial 285 000, 3 times, 289 logic and 99 registers alone, +169 logic and +91 registers in lab_15; rolled 6 353 000, 66 times, 560 and 102, +461 and +90; pipelined 108 000 000, 1120 times, 2542 and 895, +1137 and +889. When folded: the operators fold, 1727 ALUs, 137, 48; the choosers (barrel shifters, taps, the angle ROM) are added; the state, x, y, z, 61 bits and the sine out, does not fold, the registers stop at about 100; the ends, folding the angle in, rounding and clipping, counting, start and done, do not fold. Why not 16 times smaller: folding divides only what repeats; pipelined to rolled the logic falls 4.5 times (Yosys), 2.5 in the chip; rolled to serial 1.9 and 2.7, the registers the same. The rule: build only the throughput you need; serial is the smallest that does the job; one fold more would be too slow for 4 voices" width="100%" src="0.doc/lab15-fold.png">
</div>

The three CORDICs are three points on one choice that every DSP design makes: **parallel** (unrolled: each step its own hardware, all working at once) or **sequential** (rolled, folded: one piece of hardware, used again and again).

- **Throughput** is how many results a second. **Area** is what it takes in the FPGA. **Latency** is how long one result takes.
- Pipelined to rolled costs throughput (17 times), not latency (18 clocks both). Rolled to serial costs both: 380 clocks from a phase to its sample.

<table>
<tr><th><sub></sub></th><th><sub>pipelined</sub></th><th><sub>rolled</sub></th><th><sub>serial</sub></th></tr>
<tr><td><sub>built</sub></td><td><sub>16 steps × 20 bits</sub></td><td><sub>1 step × 20 bits</sub></td><td><sub>1 step × 1 bit</sub></td></tr>
<tr><td><sub>a new sine sample every</sub></td><td><sub>clock</sub></td><td><sub>17 clocks</sub></td><td><sub>379 clocks</sub></td></tr>
<tr><td><sub>sine samples a second; × what 4 voices need (96 428)</sub></td><td><sub>108 000 000; 1120</sub></td><td><sub>6 353 000; 66</sub></td><td><sub>285 000; 3</sub></td></tr>
<tr><td><sub>logic alone (Yosys: LUT + ALU + MUX)</sub></td><td><sub>2542</sub></td><td><sub>560: 4.5 times less</sub></td><td><sub>289: 1.9 times less</sub></td></tr>
<tr><td><sub>registers alone</sub></td><td><sub>895</sub></td><td><sub>102: 8.8 times less</sub></td><td><sub>99: the same</sub></td></tr>
<tr><td><sub>in lab_15 (Gowin): logic, registers</sub></td><td><sub>+1137, +889</sub></td><td><sub>+461, +90</sub></td><td><sub>+169, +91</sub></td></tr>
</table>

Folding by 16 did not make it 16 times smaller, and folding by 21 more did not either. **Folding divides only what repeats:**

- **What folds: the operators.** 16 adders of each kind become 1, then 1 bit wide: the ALUs fall from 1727 to 137 to 48. This part shrinks as promised.
- **What folding adds: the choosers.** In the pipeline, the shift `>>> i` of stage i is fixed, only wires, and each angle a constant. Rolled, `i` changes every clock: the shifts become two **barrel shifters**, a mux on every bit, and the 16 angles a ROM. Serial, the barrel shifters shrink to two taps of one bit, 16 ways.
- **What does not fold: the state.** x, y and z are 61 bits, whatever the speed; the sine out is 16 more. The registers stop at about 100: rolled and serial hold the same numbers, in words or in shift registers.
- **What does not fold: the ends.** Folding the angle in, rounding and clipping the sine, the counters, start and done: once in every version.

So each fold pays less than the one before: what remains is the part that does not fold. Folding the serial CORDIC's three adders into one would take 3 × 379 clocks a sample, too slow for 4 voices in a sample (Try it yourself, 7), and save only a few LUTs.

What the job needs decides. Four voices want one sine sample each per output sample: 96 428 sine samples a second. The pipelined CORDIC takes a new phase every clock and gets one every 24: 1119 of its 1120 sines are never asked for. The rolled one still makes 66 times what is needed, the serial one 3 times: the smallest that does the job. The same trade runs through this lab: [`synth_voices`](../../2.rtl/1.lib/synth/synth_voices.sv) folds four voices onto one data path (below). A filter, an FFT or a modem's mixer is built the same way: as parallel as the throughput needs, no more.

#### A requirement, not a number: the voices' clocks

**Where the 24 clocks come from.** They are not a requirement. They are six steps of one clock, plus a wait for the slowest sine, which was the pipelined CORDIC's 18 clocks. The first version wrote that 18 into the sequencer: `S_WAIT` counted 18 clocks, whatever the sine. The rolled CORDIC happened to fit it; the serial one, 380 clocks, would have been read long before its sine was out. A number from one implementation had become a spec. The real requirement is the sample: **4480 clocks for all the voices**, 1120 a voice. Now `S_WAIT` waits for the sine's `done`: a voice takes 24 clocks with the rolled CORDIC, 386 with the serial one, and four of those, 1544 clocks, still fit in a sample. Specify the requirement (a sample every 4480 clocks), not one part's latency.

**The first sample sets the clock.** No sample can be late at power-up: the frames are ours to start. The first version of the I2S master ran its frames from reset, whether or not a sample was there; with the serial CORDIC, whose first sample takes about 1550 clocks, its first frame went out empty, and `tb_lab_15` caught it. Now the master waits: BCLK and the frames start when the FIFO holds its first sample, and that frame carries it. After that, the frames run on their own: every 4480 clocks, never shifted. The requirement is throughput: a sample every 4480 clocks, on average. The FIFO absorbs a late sample now and then, never a steady shortfall. The serial CORDIC makes one every 1550 clocks.

<div align="center">
  <img alt="Four voices at once: a chord. One sample is 4480 clocks at 108 MHz; the 4 voices take 218 of them, the rest idle, room for 82 voices at 54 clocks each, 186 at 24 without the pan. Each voice: LOAD, PREP, PICK, SINE, WAIT for the sine (23), VCA, LEVEL, PAN, PANW for the pan (23), MIX; then OUT, left and right clipped. A chord: voice 1 A3 220 Hz, voice 2 C4 261.63 Hz, voice 3 E4 329.63 Hz at level 96, voice 0 A4 440 Hz at level 160; the sample, left and right, the 4 panned and added, flat where a side passes +-32767. The player gives voices 1, 2, 3 and 0 a note each in four clocks; all four start at the next sample's edge" width="100%" src="0.doc/lab15-voices.png">
</div>

**The sample budget: room for more than 4 voices.** The I2S master wants a sample every frame: 64 bit clocks of 70 clocks each, **4480 clocks** at 108 MHz. That is the whole requirement. Everything the synth does for one sample must fit in it: a voice takes 6 clocks of steps plus its wait for the sine, and the sample 2 more (`S_IDLE` to `S_LOAD`, `S_OUT`; lab 16 adds about 17 for the filter).

<table>
<tr><th><sub>The sine</sub></th><th><sub>Clocks a voice</sub></th><th><sub>4 voices use</sub></th><th><sub>Voices that fit in 4480</sub></th></tr>
<tr><td><sub>the table, its wait cut to its 2 clocks</sub></td><td><sub>8</sub></td><td><sub>34 (1%)</sub></td><td><sub>559</sub></td></tr>
<tr><td><sub>the rolled CORDIC; the pipelined one, or the table, counted</sub></td><td><sub>24</sub></td><td><sub>98 (2%)</sub></td><td><sub>186</sub></td></tr>
<tr><td><sub>the serial CORDIC</sub></td><td><sub>386</sub></td><td><sub>1546 (35%)</sub></td><td><sub>11</sub></td></tr>
<tr><td><sub><b><code>cordic_rotate</code></b>, twice a voice: the sine with AM, then the pan (this chip)</sub></td><td><sub>54</sub></td><td><sub>218 (5%)</sub></td><td><sub>82</sub></td></tr>
</table>

So yes: the 4-voice limit is not the clock's. Four voices leave 95% of each sample idle; the data path could make 82, or 186 without the pan. Polyphony is set by `VOICES` in [`synth_pkg`](../../2.rtl/1.lib/synth/synth_pkg.sv), and what grows with it is not time but:

- **the voices' numbers:** about 240 bits each (`cfg_r`, `vs`), in registers. 16 voices are 3840 flops; 186 would be 45 Kbit, three block RAMs, read one voice at a time, as the data path already works.
- **the mix:** `sum` is 20 bits, room for 16 voices at full swing; more voices need more bits, and each a lower level, or the mix clips more often.
- **the player:** someone must give each voice its notes: the tune, or the CPU (`hw_play`), and the voice allocation above.
- **the sine:** with the serial CORDIC, 11 voices are the most; with the table, hundreds. The slower the shared part, the fewer the channels: the same trade, seen from the other side.

The OPL2 (1985) made exactly this trade: at 3.58 MHz, 72 clocks a sample for its 18 operators, 4 clocks each. At 108 MHz our budget is 1120 clocks a voice.

#### Accuracy: how clean a sine

<div align="center">
  <img alt="How clean a sine: the spectrum of a 1502 Hz tone, a million samples. The table, 256 a quarter: SINAD 55.0 dB, the largest spur 60.2 dB below. The table and a line: SINAD 95.7 dB, the largest spur 113.2 dB below. CORDIC, 16 steps: SINAD 92.1 dB, the largest spur 104.9 dB below. SINAD: CORDIC 8 steps 47.0, 12 steps 71.0, 16 steps 92.1; table 256 a quarter 55.0, 1024 (the same block RAM) 67.1, 16 384 (14 block RAMs) 90.4; table 256 and a line 95.7; ideal 16 bits 98.1. Each CORDIC step is about 6 dB; each 4 times the table 12 dB, and past 1024 entries 4 times the block RAM. Across the notes, 220 Hz to 2 kHz, the largest spur stays 60 dB below the tone for the table, 105 dB for CORDIC" width="100%" src="0.doc/lab15-accuracy.png">
</div>

A sine's errors do not vanish: they repeat with the waveform, so they sound as faint extra tones, **spurs**, at the harmonics of the note. Two numbers say how clean a sine is. **SINAD** is the tone against everything else; **SFDR** (spurious-free dynamic range) is the tone against the largest spur. [`sine_spectrum.py`](2.sim/sine_spectrum.py) models the RTL's arithmetic number for number and measures both, on a tone of a million samples whose phases fall between every table's entries:

<table>
<tr><th><sub>Sine</sub></th><th><sub>SINAD</sub></th><th><sub>SFDR</sub></th><th><sub>Largest error</sub></th><th><sub>Costs</sub></th></tr>
<tr><td><sub>ideal 16 bits (only the rounding)</sub></td><td><sub>98.1 dB</sub></td><td><sub>132.3 dB</sub></td><td><sub>0.5</sub></td><td><sub></sub></td></tr>
<tr><td><sub>CORDIC, 8 steps</sub></td><td><sub>47.0</sub></td><td><sub>56.2</sub></td><td><sub>256</sub></td><td><sub>half the stages (pipelined); 9 clocks (rolled)</sub></td></tr>
<tr><td><sub>CORDIC, 12 steps</sub></td><td><sub>71.0</sub></td><td><sub>79.0</sub></td><td><sub>16.9</sub></td><td><sub></sub></td></tr>
<tr><td><sub><b>CORDIC, 16 steps</b> (this lab)</sub></td><td><sub>92.1</sub></td><td><sub>104.9</sub></td><td><sub>2.5</sub></td><td><sub>16 stages, or 17 clocks, or 379</sub></td></tr>
<tr><td><sub><b>table, 256 a quarter</b> (this lab)</sub></td><td><sub>55.0</sub></td><td><sub>60.2</sub></td><td><sub>101</sub></td><td><sub>4 Kbit of one 18 Kbit block RAM</sub></td></tr>
<tr><td><sub>table, 1024 a quarter</sub></td><td><sub>67.1</sub></td><td><sub>72.2</sub></td><td><sub>25.6</sub></td><td><sub>15 Kbit of the same block RAM</sub></td></tr>
<tr><td><sub>table, 16 384 a quarter</sub></td><td><sub>90.4</sub></td><td><sub>96.3</sub></td><td><sub>2.1</sub></td><td><sub>14 block RAMs</sub></td></tr>
<tr><td><sub><b>table, 256 and a line</b> (<code>sine_interp</code>)</sub></td><td><sub>95.7</sub></td><td><sub>113.2</sub></td><td><sub>1.0</sub></td><td><sub>1 block RAM, 1 multiplier</sub></td></tr>
</table>

What to play with:

- **CORDIC's steps:** each one adds about 6 dB, one bit. Pipelined, a step is a 16th of the area: accuracy costs logic. Rolled or serial, a step is a few clocks and one ROM entry: accuracy is almost free, and the clocks are there. More steps need wider x and y too; 16 already sits 6 dB under the 16-bit limit.
- **The table's size:** it reads only the phase's top 10 bits, 1024 values a turn. Four times as many entries, 1024 of 15 bits, still fit in the one 18 Kbit block RAM: +12 dB for nothing. Past that, each 12 dB costs 4 times the block RAM.
- **The line:** 95.7 dB from the same 256 entries, for one multiplier.

The note barely matters. Across the tune's range, 220 Hz to 2 kHz, the table's largest spur stays 60 dB under the tone, CORDIC's 105 dB. The table's spurs at −60 dB can be heard on a pure, loud sine in a quiet room; CORDIC's sit under the 16-bit noise.

#### Modulation: FM, PM, AM, for both sines

<div align="center">
  <img alt="Modulation: change the pitch, the phase or the loudness while it plays. The chain: step, + FM, phase +=, + PM, the sine (table or CORDIC), x AM, the voice. FM, add to the step: vibrato, a slide; the same for both. PM, add to the phase: FM synthesis as the DX7 did it; the same for both, CORDIC takes 20 bits of the phase. AM, multiply the output: tremolo, the envelope, ring modulation; the table needs a multiplier, CORDIC none: start x at A x X0. I and Q, cos and sin of one phase: a radio's mixer; the table needs a second read a quarter turn on, CORDIC gives both. Rotate a vector (I, Q) by the phase: a modem's mixer; the table needs 4 multipliers, CORDIC one rotation" width="100%" src="0.doc/lab15-modulation.png">
</div>

**Modulation** changes the pitch, the phase or the loudness while a note plays. All three fit the chain the voice already has:

```
step --(+ FM)--> phase += step --(+ PM)--> sine: table or CORDIC --(x AM)--> the voice
```

<table>
<tr><th><sub>Modulation</sub></th><th><sub>What it is for</sub></th><th><sub>The table</sub></th><th><sub>CORDIC</sub></th></tr>
<tr><td><sub><b>FM</b>: add to the step</sub></td><td><sub>vibrato (the pitch wobbles at 5 Hz), a slide from note to note</sub></td><td><sub>the same: both only see the phase</sub></td><td><sub>the same</sub></td></tr>
<tr><td><sub><b>PM</b>: add to the phase</sub></td><td><sub>"FM synthesis" as the Yamaha DX7 did it: one sine's output added to another's phase</sub></td><td><sub>the same; it reads 10 bits of the phase, so a PM smaller than a 1024th of a turn is lost</sub></td><td><sub>the same; it reads 20 bits</sub></td></tr>
<tr><td><sub><b>AM</b>: multiply the output</sub></td><td><sub>tremolo, the envelope (the VCA), ring modulation</sub></td><td><sub>a multiplier, a DSP block (<code>S_VCA</code>)</sub></td><td><sub>none: start x at A, and y ends as A sin. This chip does it: <a href="#cordic-does-more-than-sines">below</a></sub></td></tr>
<tr><td><sub><b>I and Q</b>: the cosine with the sine</sub></td><td><sub>a radio's mixer: move a signal to another frequency, single sideband</sub></td><td><sub>a second read, a quarter turn on (the block RAM's second port)</sub></td><td><sub>free: x ends as the cosine, y as the sine</sub></td></tr>
<tr><td><sub><b>rotate a vector</b> (I, Q) by the phase</sub></td><td><sub>a modem's mixer: I cos − Q sin</sub></td><td><sub>4 multipliers</sub></td><td><sub>one rotation: start at (I, Q), not (X0, 0). This chip turns each voice to its pan</sub></td></tr>
</table>

FM and PM are the same for both sines: they change the phase before the sine sees it, and the phase accumulator does not care how the phase becomes a value. Lab 16's hard sync works on the phase too: it sets it back to 0. The difference shows at the other end. A table only looks a value up, so anything more takes multipliers. CORDIC turns a vector: it gives the cosine with the sine, and it scales or turns any vector it starts from, by shifts and adds. That is why radios and modems use it: one CORDIC is a complete mixer. Its price is time, 17 clocks a turn against the table's 2.

#### CORDIC does more than sines

The sine is one use of CORDIC. It turns a vector, any vector, by any angle, with shifts and adds. [`cordic_rotate`](../../2.rtl/1.lib/synth/cordic_rotate.sv) is the rolled CORDIC made general. The chip uses it for everything below, in four steps, each building on the one before.

<p align="center">
  <img alt="CORDIC does more than sines: cordic_rotate. A vector (a, 0) turned by an angle ends at (a cos, a sin): x = a cos, y = a sin. 1, the cosine for free: x was there all along; past 90 degrees the angle is folded to 180 minus it, the sine stays, the cosine flips, so x is negated. 2, the gain by the same adder: x = x plus or minus x shifted by k, five times, (1 - 1/2)(1 + 1/4)(1 - 1/32)(1 + 1/512)(1 + 1/1024) = 0.60724, the bars from 1 to 0.5, 0.625, 0.60547, 0.60665, 0.60724, against 1 / 1.6468 = 0.60725. 3, AM with no multiplier: start at (envelope, 0), y = envelope times sin. 4, the pan: a voice's sample turned by its pan angle, 0 left, 90 degrees right: left = s cos, right = s sin. The pan law: left squared plus right squared is 1, as loud anywhere; a straight pan gives 0.5 each in the middle, -6 dB, this one 0.71, -3 dB; voice 1 at 22.5 degrees, voices 0 and 2 at 45, voice 3 at 67.5. One voice, 54 clocks: LOAD, PREP, PICK, SINE, WAIT 23, VCA, LEVEL, PAN, PANW 23, MIX; four voices 218 of 4480 clocks, room for 82. One block, four jobs: 522 LUT, 186 ALU against the rolled sine's 341, 137" width="100%" src="0.doc/lab15-rotate.png">
</p>

**1. The cosine, for free.** The vector ends at (cos, sin): x is the cosine, and it was there all along. `cordic_sine` threw it away. One catch: to reach angles past ±90°, the angle is folded to 180° − a. That keeps the sine but flips the cosine, so `cordic_rotate` remembers the fold and negates x. Not after the rounding, which would be a second adder in a row: `~xw` is −xw − 1, a row of inverters into the rounding's own adder.

```systemverilog
x <= cordic_out(flip ? ~xw : xw);  // cos(180 - a) = -cos(a)
y <= cordic_out(yw);
```

**2. The gain, undone by the same adder.** Each CORDIC step makes the vector longer: 16 steps, 1.6468 times. `cordic_sine` starts at the constant X0 = 1 / 1.6468, so the sine comes out right. A vector whose length is an input needs the length times 0.60725 at run time. A multiplier would do it; five more passes of the adder do it too:

<pre>
(1 − 2<sup>−1</sup>)(1 + 2<sup>−2</sup>)(1 − 2<sup>−5</sup>)(1 + 2<sup>−9</sup>)(1 + 2<sup>−10</sup>) = 0.607254   (1 / 1.6468 = 0.607253)
</pre>

Each pass is x = x ± (x >>> k): the step's own adder, fed x in place of y. 5 clocks, 16 bits right. A one-hot register, `sh`, says which pass it is; each of its bits picks a fixed shift, so nothing is decoded on the way to the adder. And no mux after the barrel shifter: y is still 0 in the gain's passes, and `sh` is 0 after them, so an OR does.

```systemverilog
m[k] = $signed({W{sh[k]}});                     // all 1s at the pass sh points at
assign xs    = (m[0] & (xw >>> 1)) | (m[1] & (xw >>> 2)) | ...;  // the gain's x
assign xb    = xs | (yw >>> i);                 // the gain, or a step
assign x_sub = scaling ? xs_sub : up;
```

Why `$signed` on the mask: in SystemVerilog an expression is signed only if every operand is. `{W{sh[0]}} & (xw >>> 1)` mixes an unsigned mask with signed x, so the whole of it is unsigned, and then `>>>` shifts in 0s, not the sign. Every negative length came out wrong. `tb_sine` caught it: 28 674 errors of 65 536, each one it printed at a < 0.

These three came from timing, one slow path at a time (Gowin, 108 MHz): a pass count with `i = p − 5` in front of the shifter, 108.2 MHz; then the negation after the rounding; then the mux. Now 114.6 MHz. Each fix takes logic off the path, not a clock off the job.

**3. AM with no multiplier.** Start at (a, 0), and the vector ends at (a cos, a sin): the sine at loudness a. With a = the envelope, the CORDIC voice comes out already shaped, and `S_VCA` passes it through. AM is a multiplication; here it rides along inside the rotation, at no cost in clocks or adders.

**4. Rotation: a voice between two speakers.** Turn the voice's sample s by its pan angle θ, from 0° (left) to 90° (right): left = s cos θ, right = s sin θ. That is the constant-power pan law: left² + right² = s², so a voice sounds as loud anywhere between the speakers. In the middle, each side gets 0.71 (−3 dB), not 0.5. The chip runs `cordic_rotate` a second time for each voice, at `S_PAN`. The tune stays in the middle; the chord spreads out: voice 1 at 22.5°, voice 2 at 45°, voice 3 at 67.5°. lab15.wav is stereo now: listen with headphones. The board's amplifier plays the left channel.

<table>
<tr><th><sub>Use</sub></th><th><sub>Start (x, y)</sub></th><th><sub>Angle</sub></th><th><sub>Out</sub></th><th><sub>In lab_15</sub></th></tr>
<tr><td><sub>sine</sub></td><td><sub>(1, 0)</sub></td><td><sub>the phase</sub></td><td><sub>y = sin</sub></td><td><sub>cordic_sine*</sub></td></tr>
<tr><td><sub>cosine</sub></td><td><sub>(1, 0)</sub></td><td><sub>the phase</sub></td><td><sub>x = cos</sub></td><td><sub>the pan's left</sub></td></tr>
<tr><td><sub>AM</sub></td><td><sub>(envelope, 0)</sub></td><td><sub>the phase</sub></td><td><sub>y = env × sin</sub></td><td><sub><code>S_SINE</code>, CORDIC voices</sub></td></tr>
<tr><td><sub>pan</sub></td><td><sub>(sample, 0)</sub></td><td><sub>0° to 90°</sub></td><td><sub>left, right</sub></td><td><sub><code>S_PAN</code>, every voice</sub></td></tr>
<tr><td><sub>vectoring: length and angle</sub></td><td><sub>(x, y)</sub></td><td><sub>turn y to 0</sub></td><td><sub>x = √(x² + y²), z = atan2</sub></td><td><sub>Try it yourself, 9</sub></td></tr>
</table>

**What it costs.** Alone (Yosys): 522 LUT, 186 ALU, 175 MUX and 125 flops, against the rolled sine's 341, 137, 82 and 102. Most of the extra is the second output: x rounded, clipped and negated, where the sine kept only y. Then the gain's five fixed shifts into the step's adder. In return, one block does the sine, the cosine, AM and the pan; each voice takes 54 clocks in place of 24: a sample still has room for 82 voices.

### The chip: lab_15

| Block | Its job |
|---|---|
| [`synth_voices`](../../2.rtl/1.lib/synth/synth_voices.sv) | the 4 voices: oscillators, waveforms, envelopes, the pan, the mix (left, right) |
| [`synth_pkg`](../../2.rtl/1.lib/synth/synth_pkg.sv) | the types (`voice_cfg_t`, `env_cfg_t`, `voice_state_t`), the envelope, the simple waves, CORDIC's angles, the note table |
| [`sine_rom`](../../2.rtl/1.lib/synth/sine_rom.sv), [`sine_interp`](../../2.rtl/1.lib/synth/sine_interp.sv), [`cordic_sine`](../../2.rtl/1.lib/synth/cordic_sine.sv), [`cordic_sine_rolled`](../../2.rtl/1.lib/synth/cordic_sine_rolled.sv), [`cordic_sine_serial`](../../2.rtl/1.lib/synth/cordic_sine_serial.sv) | the sine, five ways; the chip uses the table |
| [`cordic_rotate`](../../2.rtl/1.lib/synth/cordic_rotate.sv) | the chip's CORDIC: the sine with AM, and each voice's pan |
| [`tune_player`](1.gowin/src/tune_player.sv) | the CPU's part: the tune, play and wait |
| [`lab_15`](1.gowin/src/lab_15.sv) | the chip: PLL, S1 and S2, a sample a frame into lab 14's [`i2s_master`](../14.I2S_master/1.gowin/src/i2s_master.sv), the LEDs |
| [`lab_15_pkg`](1.gowin/src/lab_15_pkg.sv) | the rate, the two envelopes, the voices' pans, the tune |

The synth lives in `2.rtl/1.lib/synth`: eduSOC uses the same files. One clock runs it all, 108 MHz; a frame of the I2S master is a strobe that asks for the next sample.

| On the board | What it does |
|---|---|
| power-up | the tune and its chords, again and again, as a sine (table) with a pluck |
| **S1** | the next waveform: sine (table), sine (CORDIC), square, saw, triangle, pulse |
| **S2** | pluck or organ |
| LED0-LED2 | the waveform, 0 to 5, a lit LED is a 1 |
| LED3 | organ |
| LED4 | a voice sounds |
| LED5 | the FIFO ran empty once: a click |
| the sound | stereo: `lab15.wav` has both channels (headphones); the board's amplifier plays the left |

Connect a speaker as in [lab 14](../14.I2S_master/README.md#connect-it).

### The software side: eduSOC

In eduSOC the CPU is the player. [`synth_audio`](../../2.rtl/1.lib/synth/synth_audio.sv) holds the same `synth_voices` behind registers, `csr.synth` at 0xD00. [`i2s_audio`](../../2.rtl/1.lib/i2s_audio.sv) asks for a sample at each frame and adds it to the FIFO's sample, clipped: the CPU's own samples still play.

| Register | Fields |
|---|---|
| `step` | the pitch: f = step × rate / 2<sup>32</sup> |
| `shape` | `wave` (0 square to 5 CORDIC, here the table's sine), `width`, `loudness` |
| `rise`, `fall` | `attack`, `decay`; `release_step`, `sustain` |
| `length` | samples the key is down |
| `play` | write it: `voice` starts the note; `stop` = 1: its key goes up |
| `status`, `ticks` | `busy`, a bit a voice; samples since reset: the program's clock |

[`voices.h`](../../4.sw/drivers/voices.h) wraps them: `hw_steps_init(rate)` computes the note table from the true rate (A9 from 14 080 Hz, then × 2<sup>±1/12</sup> a semitone); `hw_sound()` sets a sound; `hw_play(voice, step, samples)` plays a note in three writes. [`beeps.c`](../../4.sw/examples/beeps.c) plays this lab's tune and chords.

**What the CPU saves.** Lab 8's software synth spends 359 of 4480 clocks a sample on two voices. [`synth_clocks.c`](../../4.sw/examples/synth_clocks.c) measures again, on the eduSOC bench with the RTL:

| Work | Clocks | How often |
|---|---|---|
| a voice's sample, software (lab 8's `voice_sample()`) | 135.3 | each sample |
| a sample, software: 2 voices, `mix()`, `i2s_out()` | 358.9 | each sample |
| a new note, software: `seq_next()` | 456.5 | each note |
| `hw_play()`: a note to the hardware, three writes | 30.0 | each note |
| a new note, hardware: the step, the length, `hw_play()` | 393.8 | each note |
| a sample, hardware | 0 | |

A note of 100 ms on one voice is 2411 samples: in software 2411 × 135.3 + 456.5 = 326 700 clocks, in hardware 394. The rest of the hardware note's clocks are the score's work (the length's division), as in software; the voice itself costs the CPU nothing.

```sh
cd 6.build && make load APP=beeps   # on the board
cd 5.sim && make soc-beeps          # in simulation: beeps.wav, its notes checked
```

### The Python models

The RTL is checked against models, and the models are short Python scripts. Read them next to the SystemVerilog: each is the same idea with no clocks.

<table>
<tr><th><sub>Script</sub></th><th><sub>What it does</sub></th><th><sub>Libraries</sub></th></tr>
<tr><td><sub><a href="../../2.rtl/1.lib/synth/sine_rom.py"><code>sine_rom.py</code></a></sub></td><td><sub>writes both tables: <code>sine_rom.sv</code> (256 entries, half a step in) and <code>sine_interp.sv</code> (257 points as slope and point)</sub></td><td><sub><code>math</code>, <code>pathlib</code></sub></td></tr>
<tr><td><sub><a href="2.sim/sine_spectrum.py"><code>sine_spectrum.py</code></a></sub></td><td><sub>bit-true models of the five sines (the table, the line, CORDIC at 8 to 16 steps); a million-sample FFT of each: SINAD, SFDR, the largest error. The accuracy numbers above come from it</sub></td><td><sub><a href="https://numpy.org/doc/stable/reference/routines.fft.html">NumPy FFT</a>, <code>math</code></sub></td></tr>
<tr><td><sub><a href="../../5.sim/0.models/wav_notes.py"><code>wav_notes.py</code></a></sub></td><td><sub>reads the bench's <code>lab15.wav</code> and measures each note's pitch by its zero crossings, in cents against the tune</sub></td><td><sub><a href="https://docs.python.org/3/library/wave.html"><code>wave</code></a>, <code>struct</code>, <code>math</code></sub></td></tr>
<tr><td><sub><a href="0.doc/draw-lab15.py"><code>draw-lab15.py</code></a></sub></td><td><sub>draws every picture of this README as draw.io files, from the benches' traces and <code>sine_spectrum</code>'s models</sub></td><td><sub>NumPy, <code>csv</code>, <code>wave</code></sub></td></tr>
</table>

Only NumPy is not in Python itself (`pip install numpy`). Try a model before you change the RTL: `python3 2.sim/sine_spectrum.py` prints the table in [Accuracy](#accuracy-how-clean-a-sine); change `table(p, 10)` to `table(p, 12)` and see what 4 times the entries buy.

## The real-life concept

- **DDS:** a phase, a step, a table or CORDIC: the same in a function generator, a radio's local oscillator and a synth chip.
- **Memory or math:** a table answers in one read whatever its size, but each 2 bits of accuracy cost 4 times the memory; a multiply buys more than 64 times the table. CORDIC trades both for logic and time. The same choice makes every FFT, every modem's mixer.
- **Rotation:** CORDIC turns any vector: the cosine, AM, a pan, a radio's mixer, all by shifts and adds.
- **Parallel or sequential:** build a step 16 times, once, or a bit wide. Folding divides the operators, not the state or the ends: each fold pays less. Build only the throughput the job needs: the rest is idle area.
- **Fixed-point arithmetic:** a 22-bit envelope, a 16-bit sample, a 20-bit sum. Saturate where a wrap would be heard.
- **Time-multiplexing:** one set of hardware, many channels, each with its own state. A CPU's register file does the same for threads.
- **Requirements, not numbers:** the sample rate is the requirement; the 18 clocks of one CORDIC were not. Write down what the job needs.
- **Sampling and aliasing:** nothing above half the rate survives; what lies there folds back.

## Run it

Simulation (WSL or Linux; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup; `g++` for the speaker model; Python 3 for the note check):

```sh
bash 2.sim/run-sim.sh                 # lint, the benches, the note check; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh  # the whole script, a second of sound, in about a minute
FULL=1 bash 2.sim/run-sim.sh          # the whole script in JanusHDL too (hours)
SIMS=verilator TRACE=1 bash 2.sim/run-sim.sh  # also sine.csv, notes.csv, samples.csv
python3 0.doc/draw-lab15.py           # the drawings of 0.doc, from the TRACE=1 files
python3 2.sim/sine_spectrum.py        # how clean each sine is: SINAD, SFDR
aplay 2.sim/output/lab15.wav          # listen: a second of the tune
```

| Bench | What it checks |
|---|---|
| [`tb_sine`](2.sim/tb_sine.sv) | all five sines, every one of the 65 536 phases of 16 bits. The table must equal its definition exactly and lie within 101 of the true sine; the table and its line equal its model exactly, within 2 of the true sine; the pipelined CORDIC within 2; the rolled and the serial CORDIC equal to it for every phase, each start and sine on its clock; `cordic_rotate`, every phase as an angle with a length from −32767 to 32767, within 3 of a cos and a sin, 23 clocks |
| [`tb_lab_15`](2.sim/tb_lab_15.sv) | the chip, from its pins, a second of sound with a short tune unit: power-up, S2, S1 five times. A scoreboard of its own (integers, not the RTL's functions) computes every sample, left and right, from each `play`: phase, waveform, envelope (AM in the CORDIC for its sine), level, pan, mix, clip; the true sine and cosine, within a few a voice. The pins must carry the same samples, both words of every frame ([`i2s_check`](../14.I2S_master/2.sim/i2s_check.sv) of lab 14 for the I2S rules). Every waveform played, the mix clipped at least once, no click, PA_EN, the LEDs. Writes `lab15.wav` and the tune's notes |
| [`wav_notes.py`](../../5.sim/0.models/wav_notes.py) | the `.wav`: each of the 11 notes of the tune, its pitch from the zero crossings, within 2 cents |

JanusHDL plays only the tune's first 2 notes (`NOTES=2`), with every sample and the pins checked: a second of sound is 108 million clocks, hours in JanusHDL. Verilator runs the whole script.

The scoreboard takes the steps from the chip, so a wrong note table passes it; the note check, which knows only the tune, catches it.

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                 # -> impl/pnr/lab_15.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_15.fs    # or the Gowin Programmer

bash 3.apicula/run-apicula.sh                       # -> 3.apicula/build/lab_15.fs (Yosys, nextpnr, Apicula)
```

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.39.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-09, 2026-12-16:

| Check | Result |
|---|---|
| Verilator lint of the chip | clean |
| `tb_sine`: Verilator, JanusHDL `--strict --xprop merge` | ✅ 65 536 phases: table largest error 101, RMS 41.05; the table and its line largest 1, RMS 0.47; CORDIC largest 2, RMS 0.64; the rolled and the serial CORDIC equal to the pipelined one for every phase, a start every 17 and 379 clocks, each sine 18 and 380 clocks after its start; `cordic_rotate`, 65 536 angles and lengths: a cos and a sin within 2, RMS 0.61, 23 clocks |
| `tb_lab_15`, Verilator, the whole script (about a minute) | ✅ 24 300 stereo samples against the scoreboard, 215 clipped (1005 before the pan: −3 dB in the middle); 24 268 frames at the pins, both words, 0 errors; notes of each wave 8, 4, 8, 1, 30, 4; `wav_notes.py`: 11 notes, all within 0.35 cents |
| `tb_lab_15`, JanusHDL, the first 2 notes (2 min) | ✅ 1800 samples against the scoreboard; 1768 frames at the pins, 0 errors; `wav_notes.py`: the first note −0.17 cents |
| `tb_lab_15` with the serial CORDIC (`ROTATE` 0), Verilator, the whole script | ✅ 24 300 samples against the model, 24 268 frames at the pins, 0 errors. Before the I2S master waited for its first sample: 2 errors at power-up, the first frame out before the first sample |
| eduSOC bench (Verilator): `beeps`, `synth_clocks` | ✅ the first note 329.56 Hz; `wav_notes.py` 5 notes within 0.17 cents; the clocks in the table above |
| eduBOS5 `run-lint.sh`, all phases; `run-format.sh`; LintCrux; `reuse lint` | 0 findings; clean; clean; compliant |
| Gowin, timing | met: 108 MHz, Fmax 114.6 MHz. `cordic_rotate`'s first build: 108.2. Its slow paths, one at a time: a pass count p with `i = p − 5` in front of the barrel shifter (now a step count i and a one-hot gain pass), the cosine's negation after the rounding's adder (now `~x` into it), a mux after the shifter (now an OR: y is 0 in the gain's passes). With `ROTATE` 0: the rolled CORDIC 128.2, the serial 124.1, the pipelined 119.7, none 143.0 |
| Gowin, resources | 1941 logic (1573 LUT, 272 ALU, 16 SSRAM), 1343 registers (11 in the I/O blocks), 1 block RAM (the sine table), 4 multipliers 18×18 (2 DSP blocks), 1 PLL. With `ROTATE` 0: the rolled CORDIC 1910 logic (250 ALU), 1766 registers; the serial 1618 logic (198 ALU), 1767 registers; the pipelined 2586 logic (1043 ALU), 2565 registers; none 1449 logic (187 ALU), 1676 registers |
| Apicula, timing; resources | met at seed 4 (the script's): Fmax 114.1 MHz. Other seeds miss it at times: in a build a step before, seeds 1, 2 and 4 met it, seeds 3, 5, 6 and 7 did not (97.0 to 107.8; seed 3's worst path starts at the reset, timed as data: [nextpnr#1864](https://github.com/YosysHQ/nextpnr/issues/1864)). 2533 LUT4, 634 ALU, 1522 DFF, 16 RAM16, 1 block RAM, 4 multipliers. With `ROTATE` 0, the rolled CORDIC: 2194 LUT4, 508 ALU, 1448 DFF, Fmax 112.4 at seed 3; the pipelined: 4504 LUT4, 2226 ALU, 2246 DFF |
| eduSOC with the synth (table only), Gowin (HDMI) | met: 108 MHz; 7883 LUT (943 ALU), 4440 registers, 24 block RAMs, 3 DSP blocks. With the pipelined CORDIC: 8809 LUT; met in one build, missed by 0.27 ns after a small change |

Planted bugs, one at a time, each must fail:

<img src="../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail, as it must.

| Planted bug | Caught by | Result |
|---|---|---|
| CORDIC: the second quarter folded the wrong way (`a - HALF`, not `HALF - a`) | `tb_sine` | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "cordic_sine, phase 16384: -32767, want 32767" |
| the rolled CORDIC stops a step early (`i == CORDIC_N - 2`) | `tb_sine` | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "cordic_sine_rolled, phase 0: its sine after 17 clocks, want 18"; 168 069 errors against the pipelined one |
| the serial CORDIC reads 0 past a register's top bit, not its sign (`tap`) | `tb_sine` | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "cordic_sine_serial, phase 0: 240, the pipelined one 0" |
| the table's mirror one entry off (`~phase + 1`) | `tb_sine` | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "sine_rom, phase 16384: 101, want 32767" |
| the decay does not stop at the sustain level | the scoreboard | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "sample 13252: -19872, want -19881": the organ's chord fades |
| the mix wraps, not clipped | the scoreboard | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "sample 6228: -32563, want 32767" |
| the note table an octave high (`8 - octave`) | `wav_notes.py` (the scoreboard passes: it takes the chip's steps) | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "329.63 Hz ... 659.22 Hz, +1199.91 cents FAIL" |

**Status:** simulated; board test pending.

## Try it yourself

1. Play `2.sim/output/lab15.wav`. Then press S1 on the board until the square plays a high note, and listen for the faint whistle under it: aliasing.
2. Give `sine_rom` 64 entries a quarter instead of 256 (`sine_rom.py`). How large does the error grow? Can you hear it?
3. Cut CORDIC to 8 steps (`CORDIC_N`). What does `tb_sine` say about the error, and how many LUTs do you save, pipelined, rolled and serial?
4. Make the organ's release 10 times shorter. Do you hear a click at the end of each chord? Why?
5. Build `lab_15` with `ROTATE` 0 and `CORDIC_SERIAL`, `CORDIC_PIPELINED`, then `CORDIC_NONE` (in `lab_15.sv`). Compare the Gowin reports with the table above. With `CORDIC_SERIAL`, does `tb_lab_15` still pass? Make `i2s_master` start its frames at reset again (lab 14 did): what does the bench say now, and why?
6. **Bold:** add vibrato: let a slow fifth oscillator (5 Hz) add a little to each voice's step. How deep before it sounds out of tune?
7. **Bold:** fold the serial CORDIC once more: one adder of one bit for x, y and z in turn. How many clocks a sine sample? Do four voices still fit in a sample of 4480 clocks? How much smaller is it (hint: the state stays)?
9. **Bold:** CORDIC's other mode, vectoring: start at (x, y) and turn y to 0, each step's direction from y's sign, not z's. z ends as atan2(y, x), x as the length × 1.6468. Add it to `cordic_rotate` (a mode bit) and use it to measure a voice's loudness from its sine and cosine. How many clocks?
8. **Bold:** play the table and its line in the chip: `sine_interp` in the place of `sine_rom` (it needs 20 bits of the phase). The scoreboard of `tb_lab_15` needs its model too. Can you hear 55 dB against 96?

## Go further

- [Direct digital synthesis](https://en.wikipedia.org/wiki/Direct_digital_synthesis): the phase accumulator, in signal generators.
- [CORDIC](https://en.wikipedia.org/wiki/CORDIC): its history, from the B-58 to the HP-35, and its other modes (atan, magnitude).
- [ADSR envelope](https://en.wikipedia.org/wiki/Envelope_(music)): the four stages, on analog synths.
- [Aliasing](https://en.wikipedia.org/wiki/Aliasing) and the [Nyquist frequency](https://en.wikipedia.org/wiki/Nyquist_frequency): why half the rate is the limit.
- [MOS Technology SID](https://en.wikipedia.org/wiki/MOS_Technology_6581): three voices of this kind in the Commodore 64; lab 16 adds its filter.

[Next: 16. Sound math, minus: subtractive synthesis >](../16.soundmath-minus/README.md)<!-- nav -->

-----------
#### End-of-Document
