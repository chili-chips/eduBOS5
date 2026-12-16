[< Prev: 14. I2S master](../14.I2S_master/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# Soundbeeps: oscillators and a first synth

In [lab 8](../08.TetriSaraj-Bare/README.md#the-sound-in-clocks) and [lab 14](../14.I2S_master/README.md) the CPU or a counter made every sample. Here hardware makes the tones, and the player only says which note, how loud and how long. That is a synthesizer.

**What you'll build:** a chip with four voices. Each voice has an oscillator, six waveforms and an envelope; the voices are added and sent over lab 14's I2S master to the board's speaker. A tune player stands in for the CPU: it plays the first line of *Što ću, majko* (lab 8's first song), then four chords. S1 changes the waveform, S2 the envelope.

```
power-up: sine (table), pluck: 11 notes, each within 0.35 cents of its pitch
then chords: 4 voices added, clipped at +-32767, never wrapped
```

**Where it lives:** the phase accumulator is DDS (direct digital synthesis), inside every signal generator, software radio and synthesizer chip. CORDIC (Volder, 1959, for a bomber's navigation computer) computed the sines of the first pocket scientific calculator, the HP-35 (1972).

<div align="center">
  <img alt="Block diagram of lab_15. The 27 MHz oscillator feeds fpga_pll, 108 MHz. S1 and S2 go through button_press to the waveform and pluck or organ. tune_player, in the CPU's place, holds the tune and the note table and says play. synth_voices: 4 voices, one after the other, 24 clocks each: cfg and state per voice, phase += step, square, saw, triangle, pulse, sine_rom, cordic_sine, times the envelope, times the level, the mix clipped to +-32767. The sample goes to lab 14's i2s_master (FIFO 32 samples, 24 107 Hz) and on pins 56, 55, 54, 51 to the MAX98357A and the speaker. In eduSOC the CPU is the player: csr.synth, voices.h, beeps.c" width="100%" src="0.doc/lab15-blocks.png">
</div>

## How it works

### The oscillator: a phase that adds a step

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

### Aliasing

<div align="center">
  <img alt="Aliasing: lab 08's square wave in its spectrum. The first note of song 1, E4 at 329.63 Hz, a square wave at 24 107 samples a second. Green marks: the odd harmonics below 12 053 Hz. Red marks: where the 37th to the 159th land, folded back, for example 37 x 329.63 = 12 196 Hz sounds at 11 911 Hz. Every peak on a red mark is an alias. Taming it: a sine has no harmonics, a low-pass before they fold (lab 16), band-limited waves, a higher rate" width="100%" src="0.doc/lab15-alias.png">
</div>

A sampled signal can hold tones only up to half the rate: 12 053 Hz here. A square wave's harmonics go on forever. Those above 12 053 Hz do not vanish: they fold back below it, at tones that are not in the music. The drawing shows lab 8's first note, E4: between its true harmonics stand the folded ones. The sine has no harmonics, so nothing folds; that is why the lab starts with a sine.

### The sine, two ways

<div align="center">
  <img alt="The sine, two ways. CORDIC turns a vector toward the angle by shifts and adds: start at (X0, 0), X0 = 1/1.6468, turn by +-atan(2^-i): 45, 26.6, 14.0, 7.1 degrees. One stage: if z >= 0 turn up, else down: x' = x -+ (y >>> i), y' = y +- (x >>> i), z' = z -+ atan(2^-i). Pipelined, a new sine every clock, 18 clocks after its phase. The error against round(32767 sin) over the first quarter turn, from tb_sine: the table up to 101 where the sine is steepest, CORDIC within 2. sine_rom: 23 LUT, 16 ALU, 17 FF, 1 block RAM, 2 clocks, error 101, RMS 41.0. cordic_sine: 811 LUT, 1723 ALU, 895 FF, 0 block RAM, 18 clocks, error 2, RMS 0.64" width="100%" src="0.doc/lab15-cordic.png">
</div>

**A table:** [`sine_rom`](../../2.rtl/1.lib/synth/sine_rom.sv) holds a quarter period, 256 entries of 15 bits; the other three quarters are the same numbers mirrored and negated. The phase's top 10 bits pick the entry: bit 9 the sign, bit 8 the mirror, bits 7 to 0 the address. The table sits in one block RAM; its script, [`sine_rom.py`](../../2.rtl/1.lib/synth/sine_rom.py), writes it.

**CORDIC:** [`cordic_sine`](../../2.rtl/1.lib/synth/cordic_sine.sv) starts with a vector (X0, 0) and turns it toward the angle in 16 steps. Step i turns by ±atan(2<sup>−i</sup>): 45°, 26.6°, 14.0° and so on, up or down by the angle still left. A turn by atan(2<sup>−i</sup>) is a shift and an add:

```systemverilog
if (z[i] >= 0) begin  // turn up
  x[i+1] <= x[i] - (y[i] >>> i);
  y[i+1] <= y[i] + (x[i] >>> i);
  z[i+1] <= z[i] - cordic_atan(i);
end
```

Each turn also stretches the vector a little; X0 = 1 / 1.6468 pays for all 16 in advance. After the last, y is the sine. One stage a step: 16 stages, a new sine every clock, 18 clocks late. No table, no multiplier, one more bit of accuracy a step.

| | `sine_rom` | `cordic_sine` |
|---|---|---|
| logic (Yosys, `synth_gowin`) | 23 LUT, 16 ALU, 17 FF | 811 LUT, 1723 ALU, 895 FF |
| block RAM | 1 | 0 |
| clocks | 2 | 18 |
| largest error, RMS (of 32767) | 101, 41.0 | 2, 0.64 |

The table is small and coarse: 1024 steps a period. CORDIC is large and exact. On an FPGA with block RAM to spare, the table wins; with none, or for an angle a table cannot hold (32 bits), CORDIC does. S1 lets you hear both: to the ear they are the same. eduSOC draws the same conclusion: its synth keeps only the table (`CORDIC = 0`), since CORDIC's 2600 LUTs and ALUs cost the full SoC its 108 MHz.

### The envelope and the mix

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

The waveform times the envelope is the **VCA** (the voltage-controlled amplifier of analog synths); times the voice's level, then the voices are added. Four voices at full swing reach 4 × 32767: past a 16-bit sample. The mixer **clips** the sum to ±32767. Wrapped instead, 32768 would become −32768: from the top of the wave to the bottom in one sample, a crack.

### One voice at a time

A sample lasts 4480 clocks. A voice needs 24. So one set of hardware serves all four voices, one after the other: one oscillator adder, one table, one CORDIC, two multipliers (the FPGA's DSP blocks), one envelope. Each voice keeps only its numbers: its note (`cfg_r`) and its state (phase, level, stage, the samples left).

| Step | Clocks | What happens |
|---|---|---|
| `S_LOAD` | 1 | the voice's note and state into working registers |
| `S_PREP` | 1 | the phase to the waveforms; the envelope's next levels (`env_prep`) |
| `S_PICK` | 1 | the stage picks one (`env_pick`); the state back |
| `S_WAIT` | 18 | the sines come out of their pipelines |
| `S_VCA`, `S_LEVEL`, `S_MIX` | 3 | × envelope, × level, + sum |

After the fourth voice, `S_OUT` clips the sum: a sample every 98 clocks. The envelope takes two clocks, not one: as one long path it missed 108 MHz. This is time-multiplexing, as in the chips of the 1980s: the SID's three voices and the OPL's eighteen share their adders the same way.

### The chip: lab_15

| Block | Its job |
|---|---|
| [`synth_voices`](../../2.rtl/1.lib/synth/synth_voices.sv) | the 4 voices: oscillators, waveforms, envelopes, the mix |
| [`synth_pkg`](../../2.rtl/1.lib/synth/synth_pkg.sv) | the types (`voice_cfg_t`, `env_cfg_t`, `voice_state_t`), the envelope, the simple waves, CORDIC's angles |
| [`sine_rom`](../../2.rtl/1.lib/synth/sine_rom.sv), [`cordic_sine`](../../2.rtl/1.lib/synth/cordic_sine.sv) | the sine, two ways |
| [`tune_player`](1.gowin/src/tune_player.sv) | the CPU's part: the tune, the note table, play and wait |
| [`lab_15`](1.gowin/src/lab_15.sv) | the chip: PLL, S1 and S2, a sample a frame into lab 14's [`i2s_master`](../14.I2S_master/1.gowin/src/i2s_master.sv), the LEDs |
| [`lab_15_pkg`](1.gowin/src/lab_15_pkg.sv) | the rate, the note table, the two envelopes, the tune |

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

## The real-life concept

- **DDS:** a phase, a step, a table or CORDIC: the same in a function generator, a radio's local oscillator and a synth chip.
- **CORDIC or a table:** logic against memory, latency against area. The same choice makes every FFT, every modem's mixer.
- **Fixed-point arithmetic:** a 22-bit envelope, a 16-bit sample, a 20-bit sum. Saturate where a wrap would be heard.
- **Time-multiplexing:** one set of hardware, many channels, each with its own state. A CPU's register file does the same for threads.
- **Sampling and aliasing:** nothing above half the rate survives; what lies there folds back.

## Run it

Simulation (WSL or Linux; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup; `g++` for the speaker model; Python 3 for the note check):

```sh
bash 2.sim/run-sim.sh                 # lint, the benches, the note check; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh  # the whole script, a second of sound, in about a minute
FULL=1 bash 2.sim/run-sim.sh          # the whole script in JanusHDL too (hours)
SIMS=verilator TRACE=1 bash 2.sim/run-sim.sh  # also sine.csv, notes.csv, samples.csv
python3 0.doc/draw-lab15.py           # the drawings of 0.doc, from the TRACE=1 files
aplay 2.sim/output/lab15.wav          # listen: a second of the tune
```

| Bench | What it checks |
|---|---|
| [`tb_sine`](2.sim/tb_sine.sv) | both sines, every one of the 65 536 phases of 16 bits, one a clock through the pipelines. The table must equal its definition exactly and lie within 101 of the true sine; CORDIC within 2 |
| [`tb_lab_15`](2.sim/tb_lab_15.sv) | the chip, from its pins, a second of sound with a short tune unit: power-up, S2, S1 five times. A scoreboard of its own (integers, not the RTL's functions) computes every sample from each `play`: phase, waveform, envelope, level, mix, clip; CORDIC within 3 a voice. The pins must carry the same samples ([`i2s_check`](../14.I2S_master/2.sim/i2s_check.sv) of lab 14 for the I2S rules). Every waveform played, the mix clipped at least once, no click, PA_EN, the LEDs. Writes `lab15.wav` and the tune's notes |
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

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.38.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-09, 2026-12-16:

| Check | Result |
|---|---|
| Verilator lint of the chip | clean |
| `tb_sine`: Verilator, JanusHDL `--strict --xprop merge` | ✅ 65 536 phases: table largest error 101, RMS 41.05; CORDIC largest 2, RMS 0.64 |
| `tb_lab_15`, Verilator, the whole script (59 s) | ✅ 24 300 samples against the scoreboard, 1005 clipped; 24 268 frames at the pins, 0 errors; notes of each wave 8, 4, 8, 1, 30, 4; `wav_notes.py`: 11 notes, all within 0.35 cents |
| `tb_lab_15`, JanusHDL, the first 2 notes (15 min) | ✅ 1800 samples against the scoreboard; 1768 frames at the pins, 0 errors; `wav_notes.py`: the first note −0.17 cents |
| eduSOC bench (Verilator): `beeps`, `synth_clocks` | ✅ the first note 329.56 Hz; `wav_notes.py` 5 notes within 0.17 cents; the clocks in the table above |
| eduBOS5 `run-lint.sh`, all phases; `run-format.sh`; LintCrux; `reuse lint` | 0 findings; clean; clean; compliant |
| Gowin, timing | met: 108 MHz, Fmax 119.7 MHz |
| Gowin, resources | 2586 LUT (1043 of them ALU), 2565 registers (11 in the I/O blocks), 1 block RAM (the sine table), 4 multipliers 18×18 (2 DSP blocks), 1 PLL |
| Apicula, timing; resources | met at seed 1: Fmax 120.8 MHz (seeds 2 and 3: 114.5, 105.3); 4504 LUT4, 2226 ALU, 2246 DFF, 1 block RAM, 4 multipliers |
| eduSOC with the synth (table only), Gowin (HDMI) | met: 108 MHz; 7883 LUT (943 ALU), 4440 registers, 24 block RAMs, 3 DSP blocks. With CORDIC: 8809 LUT; met in one build, missed by 0.27 ns after a small change |

Planted bugs, one at a time, each must fail:

<img src="../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail, as it must.

| Planted bug | Caught by | Result |
|---|---|---|
| CORDIC: the second quarter folded the wrong way (`a - HALF`, not `HALF - a`) | `tb_sine` | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "cordic_sine, phase 16384: -32767, want 32767" |
| the table's mirror one entry off (`~phase + 1`) | `tb_sine` | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "sine_rom, phase 16384: 101, want 32767" |
| the decay does not stop at the sustain level | the scoreboard | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "sample 13252: -19872, want -19881": the organ's chord fades |
| the mix wraps, not clipped | the scoreboard | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "sample 6228: -32563, want 32767" |
| the note table an octave high (`8 - octave`) | `wav_notes.py` (the scoreboard passes: it takes the chip's steps) | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "329.63 Hz ... 659.22 Hz, +1199.91 cents FAIL" |

**Status:** simulated; board test pending.

## Try it yourself

1. Play `2.sim/output/lab15.wav`. Then press S1 on the board until the square plays a high note, and listen for the faint whistle under it: aliasing.
2. Give `sine_rom` 64 entries a quarter instead of 256 (`sine_rom.py`). How large does the error grow? Can you hear it?
3. Cut CORDIC to 8 stages. What does `tb_sine` say about the error, and how many LUTs do you save?
4. Make the organ's release 10 times shorter. Do you hear a click at the end of each chord? Why?
5. **Bold:** add vibrato: let a slow fifth oscillator (5 Hz) add a little to each voice's step. How deep before it sounds out of tune?

## Go further

- [Direct digital synthesis](https://en.wikipedia.org/wiki/Direct_digital_synthesis): the phase accumulator, in signal generators.
- [CORDIC](https://en.wikipedia.org/wiki/CORDIC): its history, from the B-58 to the HP-35, and its other modes (atan, magnitude).
- [ADSR envelope](https://en.wikipedia.org/wiki/Envelope_(music)): the four stages, on analog synths.
- [Aliasing](https://en.wikipedia.org/wiki/Aliasing) and the [Nyquist frequency](https://en.wikipedia.org/wiki/Nyquist_frequency): why half the rate is the limit.
- [MOS Technology SID](https://en.wikipedia.org/wiki/MOS_Technology_6581): three voices of this kind in the Commodore 64; lab 16 adds its filter.

[Next: 16. Sound math, minus: subtractive synthesis >](../16.soundmath-minus/README.md)<!-- nav -->

-----------
#### End-of-Document
