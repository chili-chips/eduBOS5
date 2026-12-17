[< Prev: 14. I2S master](../14.I2S_master/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: Soundbeeps lab 1: DDS, oscillators and waves >](LAB_1---DDS/README.md)<!-- nav -->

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

## The steps

The lab comes in seven steps, each a page. Steps 1, 2 and 4 build a chip of their own, steps 3, 5 and 6 use theirs, and step 7 uses lab 15's full chip, below.

| Lab | Topic | What you learn |
|---|---|---|
| [1](LAB_1---DDS/README.md) | DDS: oscillators and waves | a phase that adds a step; five waveforms; aliasing |
| [2](LAB_2---SineGenerators/README.md) | sine-wave generators | the sine two ways: a table, or CORDIC |
| [3](LAB_3---BetterTable/README.md) | a better sine table | half a step, a straight line, what a bigger table costs |
| [4](LAB_4---CordicFolded/README.md) | CORDIC, folded | rolled and serial CORDIC; parallel or sequential; how clean a sine; one CORDIC for several jobs |
| [5](LAB_5---Envelopes/README.md) | the envelopes | ADSR, and the hardware that makes it in two clocks |
| [6](LAB_6---MixerAndChords/README.md) | the mixer and chords | four voices on one data path; a requirement, not a number; chords |
| [7](LAB_7---EffectsAndTricks/README.md) | effects and tricks of the trade | the pan, modulation, tremolo, vibrato, wah; tricks of the trade for CORDIC |

## The chip: lab_15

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

## The software side: eduSOC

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

## The Python models

The RTL is checked against models, and the models are short Python scripts. Read them next to the SystemVerilog: each is the same idea with no clocks.

<table>
<tr><th><sub>Script</sub></th><th><sub>What it does</sub></th><th><sub>Libraries</sub></th></tr>
<tr><td><sub><a href="../../2.rtl/1.lib/synth/sine_rom.py"><code>sine_rom.py</code></a></sub></td><td><sub>writes both tables: <code>sine_rom.sv</code> (256 entries, half a step in) and <code>sine_interp.sv</code> (257 points as slope and point)</sub></td><td><sub><code>math</code>, <code>pathlib</code></sub></td></tr>
<tr><td><sub><a href="2.sim/sine_spectrum.py"><code>sine_spectrum.py</code></a></sub></td><td><sub>bit-true models of the five sines (the table, the line, CORDIC at 8 to 16 steps); a million-sample FFT of each: SINAD, SFDR, the largest error. The accuracy numbers above come from it</sub></td><td><sub><a href="https://numpy.org/doc/stable/reference/routines.fft.html">NumPy FFT</a>, <code>math</code></sub></td></tr>
<tr><td><sub><a href="2.sim/tricks.py"><code>tricks.py</code></a></sub></td><td><sub>the tricks of the trade (lab 7, lab 18), a few lines each: dithering, coarse and fine tables, a Taylor step, sin − x, CORDIC with half its steps and a multiply; the same FFT as <code>sine_spectrum</code></sub></td><td><sub>NumPy, <code>random</code>, <code>math</code></sub></td></tr>
<tr><td><sub><a href="../../5.sim/0.models/wav_notes.py"><code>wav_notes.py</code></a></sub></td><td><sub>reads the bench's <code>lab15.wav</code> and measures each note's pitch by its zero crossings, in cents against the tune</sub></td><td><sub><a href="https://docs.python.org/3/library/wave.html"><code>wave</code></a>, <code>struct</code>, <code>math</code></sub></td></tr>
<tr><td><sub><a href="0.doc/draw-lab15.py"><code>draw-lab15.py</code></a></sub></td><td><sub>draws every picture of this README as draw.io files, from the benches' traces and <code>sine_spectrum</code>'s models</sub></td><td><sub>NumPy, <code>csv</code>, <code>wave</code></sub></td></tr>
</table>

Only NumPy is not in Python itself (`pip install numpy`). Try a model before you change the RTL: `python3 2.sim/sine_spectrum.py` prints the table in [Accuracy](LAB_4---CordicFolded/README.md#accuracy-how-clean-a-sine); change `table(p, 10)` to `table(p, 12)` and see what 4 times the entries buy.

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
python3 2.sim/tricks.py               # the tricks of the trade (labs 7 and 18), measured the same way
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
| Gowin, timing | met: 108 MHz, Fmax 114.6 MHz. `cordic_rotate`'s first build: 108.2. Its slow paths, one at a time: a pass count p with `i = p − 5` in front of the barrel shifter (now a step count i and a one-hot gain pass), the cosine's negation after the rounding's adder (now `~x` into it), a mux after the shifter (now an OR: y is 0 in the gain's passes). The steps' chips (`ROTATE` 0): lab 1's, no CORDIC, 127.2; lab 2's, pipelined, 134.7; lab 4's, rolled, 123.6. The serial CORDIC: 124.1 (an earlier build) |
| Gowin, resources | 1941 logic (1573 LUT, 272 ALU, 16 SSRAM), 1343 registers (11 in the I/O blocks), 1 block RAM (the sine table), 4 multipliers 18×18 (2 DSP blocks), 1 PLL. The steps' chips (`ROTATE` 0): lab 1's 1450 logic (187 ALU), 1679 registers; lab 2's 2531 logic (1044 ALU), 2568 registers; lab 4's 1871 logic (251 ALU), 1769 registers. The serial CORDIC: 1618 logic (198 ALU), 1767 registers (an earlier build) |
| Apicula, timing; resources | met at seed 4 (the script's): Fmax 114.1 MHz. Other seeds miss it at times: in a build a step before, seeds 1, 2 and 4 met it, seeds 3, 5, 6 and 7 did not (97.0 to 107.8; seed 3's worst path starts at the reset, timed as data: [nextpnr#1864](https://github.com/YosysHQ/nextpnr/issues/1864)). 2533 LUT4, 634 ALU, 1522 DFF, 16 RAM16, 1 block RAM, 4 multipliers. The steps' chips: lab 1's met, 117.9 MHz (seed 1), 1765 LUT4; lab 4's met, 117.9 MHz (seed 1), 2194 LUT4; lab 2's missed at seeds 1 to 5 (105.6 to 107.6), each worst path from the reset ([nextpnr#1864](https://github.com/YosysHQ/nextpnr/issues/1864)), 4456 LUT4 |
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
5. Build the chips of labs 1, 2 and 4 (`CORDIC_NONE`, `CORDIC_PIPELINED`, `CORDIC_ROLLED`, all with `ROTATE` 0), and lab 4's with `CORDIC_SERIAL`. Compare the Gowin reports with the table above. With `CORDIC_SERIAL`, does `tb_lab_15` still pass? Make `i2s_master` start its frames at reset again (lab 14 did): what does the bench say now, and why?
6. **Bold:** add vibrato: let a slow fifth oscillator (5 Hz) add a little to each voice's step. How deep before it sounds out of tune?
7. **Bold:** fold the serial CORDIC once more: one adder of one bit for x, y and z in turn. How many clocks a sine sample? Do four voices still fit in a sample of 4480 clocks? How much smaller is it (hint: the state stays)?
8. **Bold:** CORDIC's other mode, vectoring: start at (x, y) and turn y to 0, each step's direction from y's sign, not z's. z ends as atan2(y, x), x as the length × 1.6468. Add it to `cordic_rotate` (a mode bit) and use it to measure a voice's loudness from its sine and cosine. How many clocks?
9. **Bold:** play the table and its line in the chip: `sine_interp` in the place of `sine_rom` (it needs 20 bits of the phase). The scoreboard of `tb_lab_15` needs its model too. Can you hear 55 dB against 96?

## Go further

- [Direct digital synthesis](https://en.wikipedia.org/wiki/Direct_digital_synthesis): the phase accumulator, in signal generators.
- [CORDIC](https://en.wikipedia.org/wiki/CORDIC): its history, from the B-58 to the HP-35, and its other modes (atan, magnitude).
- [ADSR envelope](https://en.wikipedia.org/wiki/Envelope_(music)): the four stages, on analog synths.
- [Aliasing](https://en.wikipedia.org/wiki/Aliasing) and the [Nyquist frequency](https://en.wikipedia.org/wiki/Nyquist_frequency): why half the rate is the limit.
- [MOS Technology SID](https://en.wikipedia.org/wiki/MOS_Technology_6581): three voices of this kind in the Commodore 64; lab 16 adds its filter.

-----------

#### End-of-Document

[Next: Soundbeeps lab 1: DDS, oscillators and waves >](LAB_1---DDS/README.md)<!-- nav -->
