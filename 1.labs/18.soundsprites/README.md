[< Prev: Sound math, plus lab 4: eduSOC, the CPU as the player](../17.soundmath-plus/LAB_4---eduSOC/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: Soundsprites lab 1: a voice >](LAB_1---Voice/README.md)<!-- nav -->

# Soundsprites: wave tables

A sprite is a small picture the hardware places anywhere on the screen ([20.videosprites](../20.videosprites)). A soundsprite is a small recording the hardware plays at any pitch, any time, any volume: a **wave table**. The recordings live in the SDRAM ([12.SDRAM](../12.SDRAM)): 64 Mbit is minutes of sound.

**What you'll build:** one datapath that plays 8 voices, one after the other within each sample.
- **A voice:** an address into the recording with a fractional step: 1.0 plays it as recorded, 2.0 an octave up, 0.5 an octave down.
- **Interpolation:** a straight line between two samples, so a slow step does not sound like stairs.
- **Loops:** the attack plays once, the loop repeats while the key is down.
- **Fetch ahead:** each voice reads its recording from the SDRAM into a small FIFO before the samples are due. The SDRAM's time sets how many voices fit.

A player stands in for the CPU. It plays lab 16's tune on a plucked string, with a drum. S1 picks the next of four scenes, S2 switches the recordings between block RAM and the SDRAM.

```
power-up: the recordings copied into the SDRAM, then the tune from block RAM
a sample: 8 voices in 64 clocks of 4480; at the top step the SDRAM is busy 6.8% of them
```

**Where it lives:** the Amiga's Paula (1985) played four such voices; the Gravis UltraSound (1992) and the Sound Blaster AWE32 (EMU8000, 1994) played 32. Most sound chips and software samplers since work this way.

<div align="center">
  <img alt="Block diagram of lab_18. The 27 MHz oscillator feeds fpga_pll, 108 MHz. S1 picks the next scene, S2 block RAM or the SDRAM, through button_press. wave_player, in the CPU's place, plays the tune: a note on the next voice, play then stop, a drum on voice 7, four scenes. synth_wavetable plays 8 voices, one after the other: the fetcher reads a word of 2 samples for any voice with room, following the loop, into a FIFO of 16 samples a voice; the datapath takes the FIFO's first two samples, draws the line between them, times the gain (with the release after the key), adds to the sum, and drops the samples the step went past; 8 clocks a voice, 64 of a sample's 4480. The words come from wave_mem: wave_rom, 4096 samples in block RAM, or sdram_ctrl (lab 12) and the 8 MB SDRAM in the package; at power-up the loader copies the ROM into the SDRAM. The sample goes to lab 14's i2s_master, 24 107 Hz, on pins 56, 55, 54, 51 to the MAX98357A and the speaker. LED0-1 the scene, LED2 the SDRAM, LED3 the recordings loaded, LED4 a voice sounds, LED5 a click" width="100%" src="0.doc/lab18-blocks.png">
</div>

## The recordings

Two sounds, made by [`sounds.py`](1.gowin/src/sounds.py), 4096 samples of 16 bits, ours (BSD-3-Clause, like the code):

| Sound | Samples | What it is |
|---|---|---|
| the string | 0 to 3071 | 20 harmonics with a scratchy attack; the loop: 2192 to 3071, 16 periods of 55 samples (438.3 Hz) |
| the drum | 3072 to 4095 | a pitch falling from 160 to 55 Hz, a noise click; no loop |

`python3 sounds.py --wav DIR` writes both as `.wav` files to hear.

## The steps

Five steps, each a page. Steps 1 and 2 are lab 18's chip. Steps 3 to 5 are planned: their plans are below.

<table>
<tr><th><sub>Lab</sub></th><th><sub>Topic</sub></th><th><sub>What you learn</sub></th></tr>
<tr><td><sub><a href="LAB_1---Voice/README.md">1</a></sub></td><td><sub>a voice from block RAM</sub></td><td><sub>a fractional step; the line between two samples; a loop; the release; aliasing when a recording plays too high</sub></td></tr>
<tr><td><sub><a href="LAB_2---FetchAhead/README.md">2</a></sub></td><td><sub>fetch ahead, from the SDRAM</sub></td><td><sub>a FIFO a voice hides the SDRAM's wait; the fetcher follows the loop; the voice budget from the SDRAM's measured time</sub></td></tr>
<tr><td><sub>3 (planned)</sub></td><td><sub>a MOD player</sub></td><td><sub>samples from the microSD card into the SDRAM; a tracker in C on eduSOC (CSR, driver, example); a Python model the bench compares against</sub></td></tr>
<tr><td><sub>4 (planned)</sub></td><td><sub>effects from memory</sub></td><td><sub>echo with feedback; chorus, an LFO-moved fractional delay; Schroeder's reverb</sub></td></tr>
<tr><td><sub>5 (planned)</sub></td><td><sub>table tricks in RTL</sub></td><td><sub>phase dither, coarse and fine tables, a Taylor step, sin − x: each measured against the table below</sub></td></tr>
</table>

## The chip: lab_18

| Block | Its job |
|---|---|
| [`synth_wavetable`](../../2.rtl/1.lib/synth/synth_wavetable.sv) | the 8 voices: the fetcher, a FIFO a voice, the datapath |
| [`wavetable_pkg`](../../2.rtl/1.lib/synth/wavetable_pkg.sv) | the types: a sound (`sound_t`), a note (`wt_note_t`), the step's fixed point |
| [`wave_mem`](1.gowin/src/wave_mem.sv) | the recordings: [`wave_rom`](1.gowin/src/wave_rom.sv) in block RAM, a copy in the SDRAM through lab 12's [`sdram_ctrl`](../../2.rtl/1.lib/sdram/sdram_ctrl.sv); the loader; S2's switch |
| [`wave_player`](1.gowin/src/wave_player.sv) | the CPU's part: the tune, the step of each note, the scenes |
| [`lab_18`](1.gowin/src/lab_18.sv) | the chip: PLL, S1 and S2, a sample a frame into lab 14's [`i2s_master`](../14.I2S_master/1.gowin/src/i2s_master.sv), the LEDs |
| [`lab_18_pkg`](1.gowin/src/lab_18_pkg.sv), [`sounds_pkg`](1.gowin/src/sounds_pkg.sv) | the scenes, the tune; the recordings, made by `sounds.py` |

| On the board | What it does |
|---|---|
| power-up | the recordings copied into the SDRAM; the tune, again and again |
| **S1** | the next scene: the tune with a drum; chords, 3 voices a note; two octaves up (aliasing); two octaves down with no line (stairs) |
| **S2** | the recordings from block RAM or from the SDRAM: the sound stays the same, bit for bit |
| LED0, LED1 | the scene's number; a lit LED is a 1 |
| LED2, LED3 | the SDRAM in use; the recordings loaded |
| LED4 | a voice sounds |
| LED5 | the FIFO ran empty once: a click |

Connect a speaker as in [lab 14](../14.I2S_master/README.md#connect-it).

## The real-life concept

- **Resampling and interpolation:** a recording played at another rate, a line between the samples it falls between.
- **Aliasing:** a recording played too high puts tones above half the sample rate, and they fold back.
- **Memory bandwidth as a budget** shared by many voices; a FIFO to hide a slow memory's wait.
- **Fixed point:** a step of 3.10 bits, a position of 22.10, a gain of 16 bits.

## Run it

Simulation (WSL or Linux; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup; `g++` for the speaker model; Python 3 with numpy for the spectrum checks):

```sh
bash 2.sim/run-sim.sh                 # lint, the benches, the spectrum checks; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh  # the whole script, all four scenes, in about 6 minutes
WAVES=1 bash 2.sim/run-sim.sh         # also tb_lab_18.fst, the first notes, and 2.sim/tb_lab_18.wavecrux
python3 0.doc/draw-lab18.py           # the drawings of 0.doc, from a Verilator run's output
aplay 2.sim/output/lab18.wav          # listen; tb_wavetable_*.wav: each test's sound
```

| Bench | What it checks |
|---|---|
| [`tb_wavetable`](2.sim/tb_wavetable.sv) | the engine with block RAM (8 voices) and with the SDRAM model (4 and 8 voices): every sample and each voice's sounding flag against [`wavetable_model`](2.sim/wavetable_model.sv); the harmonics of the loop; the steps; aliasing; the stairs; the drum's end; the voice budget ([lab 1](LAB_1---Voice/README.md#the-bench), [lab 2](LAB_2---FetchAhead/README.md#the-bench)) |
| [`tb_lab_18`](2.sim/tb_lab_18.sv) | the chip, from its pins, with the SDRAM model and a short tune unit: power-up, S2, S1 three times. Every sample against the model, from both memories; the pins must carry the same samples ([`i2s_check`](../14.I2S_master/2.sim/i2s_check.sv) for the I2S rules); no click; the LEDs. Writes `lab18.wav` |
| [`wav_partials.py`](../../5.sim/0.models/wav_partials.py) | the sound: each harmonic's level, the pitch, the largest alias |

JanusHDL runs `tb_wavetable` whole and the tune's first 4 notes of `tb_lab_18` (`NOTES=4`). Verilator runs it all.

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin && gw_sh run-gowin.tcl                # -> impl/pnr/lab_18.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_18.fs  # or the Gowin Programmer

bash 3.apicula/run-apicula.sh                     # -> 3.apicula/build/lab_18.fs (Yosys, nextpnr, Apicula)
```

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.40.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-17:

| Check | Result |
|---|---|
| Verilator lint of the chip | clean |
| `tb_wavetable`, Verilator: block RAM 8 voices, SDRAM 4 and 8 | ✅ 102 409 samples each against the model, 0 errors, 0 SDRAM model errors; harmonics 1 to 8 within 0.001 dB; at step 1.0 nothing off the harmonics above −105 dB; the pitches exact; the drum ends on time; `wav_partials.py` 21 checks each. The budget: in [step 2](LAB_2---FetchAhead/README.md#the-budget) |
| `tb_lab_18`, Verilator, the whole script | ✅ 24 000 samples against the model, 19 200 of them from the SDRAM; 15 steps of the tune, all four scenes; 23 968 frames at the pins, 0 errors; no click; the first note at 329.59 Hz |
| `tb_wavetable`, `tb_lab_18` (`NOTES=4`), JanusHDL `--strict --xprop merge` | ✅ the same counts and checks: 3 × 102 409 samples, 0 errors; `tb_lab_18`: 7200 samples against the model, 2400 of them from the SDRAM; 7168 frames, 0 errors. X-propagation merges only at time 0, before the reset |
| eduBOS5 `run-lint.sh`, all phases; `run-format.sh`; LintCrux; `reuse lint` | 0 findings; clean; clean; compliant |
| Gowin, timing | met: 108 MHz, Fmax 111.9 MHz |
| Gowin, resources | 2172 LUT (257 of them ALU), 16 RAM16 (the I2S FIFO), 1389 registers (128 in the I/O blocks), 5 block RAMs (4 for the recordings, 1 for the voices' FIFOs), 5 multipliers (4 MULT18X18, 1 MULTALU36X18) and 1 PADD18: 3 DSP blocks, 1 PLL |
| Apicula, timing | missed: seed 1 84.1 MHz; seeds 1 to 10 give 81.5 to 95.0 MHz, each worst path starting at the PLL lock reset, timed as data through a register's CLEAR: [nextpnr#1864](https://github.com/YosysHQ/nextpnr/issues/1864). From that register's output on, the seed 1 path takes 8.2 ns with a clock-to-output (121 MHz) |
| Apicula, resources | 2583 LUT (461 of them ALU), 43 RAM16, 1426 registers (95 more in the I/O blocks), 5 block RAMs, 6 multipliers 18×18, 1 PLL |


**Status:** steps 1 and 2 simulated; board test pending. Steps 3 to 5 planned.

## Planned: a MOD player (step 3)

Instruments loaded from the microSD card ([13.solid-storage](../13.solid-storage)) into the SDRAM; a tracker player in C on eduSOC: MOD files, the song format of the Amiga, whose Paula chip played four such voices in 1985. The engine's registers in the CSR map; a Python model of the player that the bench compares against. The MOD files: CC0, public domain or made by us.

## Planned: effects from memory (step 4)

With the SDRAM, a voice's past is cheap to keep. Lab 15 described them; this lab builds them. Each needs a **delay line**: a memory written with each sample and read D samples behind.

- **Echo**: out = x + g · x[n − D]. 300 ms is D = 7232 samples, 113 Kbit: 7 of the chip's 46 block RAMs. Feed the output back, y = x + g · y[n − D], and it repeats, each time softer. A g of ½ or ¼ is a shift, not a multiply. For longer delays: [lab 12](../12.SDRAM/README.md)'s SDRAM, 8 MB, holds 174 s.
- **Chorus**: a short delay, 10 to 30 ms, that an LFO moves slowly back and forth, added to the dry sound. The copy is a little late and a little off pitch, so one voice sounds like several players. 30 ms is 723 samples: one block RAM. The delay moves by fractions of a sample, so its read draws a line between two samples, the same line as a voice's.
- **Reverb**: a room sends back thousands of echoes. Schroeder's reverb (1962) fakes them with six delays: four fed back in parallel, 29.7 to 43.7 ms, and two all-pass ones after, 5.0 and 1.7 ms. 158 ms in all, 3816 samples: 61 Kbit, 4 block RAMs.

## Planned: tricks for tables (step 5)

A wave table is a sine table grown up, so lab 15's tricks for tables live here (its CORDIC tricks: [lab 15, step 7](../15.soundbeeps/LAB_7---EffectsAndTricks/README.md#tricks-of-the-trade-cordic)). Measured by lab 15's [`tricks.py`](../15.soundbeeps/2.sim/tricks.py), on its 256-entry sine; step 5 builds each in RTL and measures it with the bench's FFT:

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

**An eighth of a wave.** Within 0° to 45°, sin(90° − t) = cos t: a sine table and a cosine table over 0° to 45° cover the quarter between them. For one sine this saves nothing, since two eighths are one quarter. It pays when sin and cos are wanted together (a radio's I and Q, a pan): each angle reads each table once, then swaps or negates. And the smaller angle range helps the other tricks: a Taylor step or sin − x works better over 45° than over 90°.

## Try it yourself

Play `2.sim/output/lab18.wav`, then try each step's questions: [1](LAB_1---Voice/README.md#try-it-yourself), [2](LAB_2---FetchAhead/README.md#try-it-yourself).

## Go further

- [Sample-based synthesis](https://en.wikipedia.org/wiki/Sample-based_synthesis) and [wavetable synthesis](https://en.wikipedia.org/wiki/Wavetable_synthesis): the two meanings of "wave table".
- [Original Chip Set](https://en.wikipedia.org/wiki/Original_Chip_Set#Paula): the Amiga's Paula, four voices by DMA.
- [Gravis UltraSound](https://en.wikipedia.org/wiki/Gravis_Ultrasound): 32 voices from on-board RAM.
- [Aliasing](https://en.wikipedia.org/wiki/Aliasing) and [Nyquist frequency](https://en.wikipedia.org/wiki/Nyquist_frequency).
- [MOD (file format)](https://en.wikipedia.org/wiki/MOD_(file_format)): the trackers' songs, step 3's goal.

The next lab makes sound with no recording at all: [FM, the Sound Blaster's OPL3](../19.soundblaster/README.md).

[Next: Soundsprites lab 1: a voice >](LAB_1---Voice/README.md)<!-- nav -->

-----------
#### End-of-Document
