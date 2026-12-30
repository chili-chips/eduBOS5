[< Prev: Sound math, minus lab 3: the wah, and the mix](../16.soundmath-minus/LAB_3---WahAndMix/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: Sound math, plus lab 1: partials >](LAB_1---Partials/README.md)<!-- nav -->

# Sound math, plus: additive synthesis

[Lab 16](../16.soundmath-minus/README.md) carved a sound out of a buzz. This lab builds one up instead: add sines, each at its own pitch and loudness, until it sounds like an instrument.

**What you'll build:** one datapath that computes 32 sines, the **partials**, one after the other within each sample, and adds them.
- **Partials:** lab 15's phase accumulator and sine table, time-shared. Each partial has a ratio to its note, a gain and an envelope.
- **Drawbars:** a Hammond organ's nine, as partial gains.
- **An envelope per partial:** the high ones die first. Risset's bell.

A player stands in for the CPU. It plays lab 15's tune, the first line of *Što ću, majko*, with a preset of partials. S1 picks the next of nine presets, S2 adds Hammond's percussion.

```
power-up: drawbars 88 8000 000 (JAZZ), the tune on E4
a sample: 32 partials in 228 clocks of 4480
```

**Where it lives:** the Hammond organ (1935) and its tone wheels; the Synclavier and the Kawai K5 of the '80s; today's additive plug-ins. Each mixes sines by the dozen.

<div align="center">
  <img alt="Block diagram of lab_17. The 27 MHz oscillator feeds fpga_pll, 108 MHz. S1 and S2 go through button_press: the next preset and the percussion. drawbar_player, in the CPU's place, holds a ROM of the 9 presets, 32 partials each: it sets them, then plays the tune, a note at a time. synth_additive takes partial p = 0 to 31, one after the other: cfg_ram, 32 x 101 bits (voice, ratio, detune, gain, envelope) and state_ram, 32 x 57 bits (phase, level, stage); step = note step x ratio / 1024 + detune, muted at half the rate or above; phase += step, the sine from lab 15's table; x envelope, lab 15's ADSR, one a partial; x gain, 0 to 255; + sum, clipped after partial 31. 7 clocks a partial: 32 take 228 of a sample's 4480. The sample goes to lab 14's i2s_master, FIFO 32 samples, 24 107 Hz, on pins 56, 55, 54, 51 to the MAX98357A and the speaker. LED0-3 the preset, LED4 the percussion, LED5 a click. In eduSOC the CPU is the player: csr.synth gains ratio, tone and partial; play with add starts a note for the partials; synth_audio adds them to lab 15's voices; organ.c plays drawbars, a bell and a chord" width="100%" src="0.doc/lab17-blocks.png">
</div>

## Fourier, in one paragraph

Every repeating sound is a sum of sines (Fourier, 1807). A note at 220 Hz is 220 Hz plus some 440, some 660, some 880 Hz: its **harmonics**. How loud each one is gives the sound its color, its **timbre**. Subtractive synthesis (lab 16) starts with all of them and filters some away. Additive synthesis picks each one. It costs a sine per partial, but nothing ever aliases, and each partial can change on its own.

## The steps

The lab comes in four steps, each a page. The first three use lab 17's chip, below; the fourth puts the partials in eduSOC.

| Lab | Topic | What you learn |
|---|---|---|
| [1](LAB_1---Partials/README.md) | partials | one datapath for 32 sines; the clocks a sample; a square from its harmonics; Gibbs's ripple |
| [2](LAB_2---Drawbars/README.md) | drawbars | Hammond's nine; presets; lab 15's square and saw against the additive ones |
| [3](LAB_3---Envelopes/README.md) | an envelope per partial | a pluck; Risset's bell: inharmonic partials, beating pairs |
| [4](LAB_4---eduSOC/README.md) | eduSOC | the CPU as the player: registers, `organ.c`, what nine sines cost in software |

## The chip: lab_17

| Block | Its job |
|---|---|
| [`synth_additive`](../../2.rtl/1.lib/audio/synth_additive.sv) | the 32 partials: settings, state, the datapath, 4 voices of their own |
| [`sine_rom`](../../2.rtl/1.lib/audio/sine_rom.sv) | lab 15's sine table |
| [`synth_pkg`](../../2.rtl/1.lib/audio/synth_pkg.sv) | the types (`partial_cfg_t`, `partial_state_t`, `part_env_t`); lab 15's envelope; the note table |
| [`drawbar_player`](1.gowin/src/drawbar_player.sv) | the CPU's part: the presets' ROM, the tune |
| [`lab_17`](1.gowin/src/lab_17.sv) | the chip: PLL, S1 and S2, a sample a frame into lab 14's [`i2s_master`](../14.I2S_master/1.gowin/src/i2s_master.sv), the LEDs |
| [`lab_17_pkg`](1.gowin/src/lab_17_pkg.sv) | the presets, the drawbars, the bell, the tune |

| On the board | What it does |
|---|---|
| power-up | the tune with drawbars 88 8000 000, again and again |
| **S1** | the next preset: JAZZ, FULL, HOLLOW, SQUARE, SQUARE15, SAW, SAW15, PLUCK, BELL |
| **S2** | the percussion on or off: the 2⅔' partial struck with each note |
| LED0-LED3 | the preset's number; a lit LED is a 1 |
| LED4 | the percussion |
| LED5 | the FIFO ran empty once: a click |

Connect a speaker as in [lab 14](../14.I2S_master/README.md#connect-it).

## The real-life concept

- **Spectrum and timbre:** a sound is the loudness of each of its partials, over time.
- **The Fourier transform:** the bench measures each partial's level with one bin of it, at exactly that frequency.
- **Time-sharing one datapath** over many channels: 32 partials, one multiplier pair, 7 clocks each. The budget is the sample period.
- **Small memories:** 32 words each for the partials' settings and state, in LUT RAM.
- **Fixed point:** ratios × 1024, a detune × 256, a gain of 0 to 255.

## Run it

Simulation (WSL or Linux; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup; `g++` for the speaker model; Python 3 for the spectrum checks):

```sh
bash 2.sim/run-sim.sh                 # lint, the benches, the spectrum checks; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh  # the whole script, all nine presets, in about 6 minutes
FULL=1 bash 2.sim/run-sim.sh          # the whole script in JanusHDL too (hours)
WAVES=1 bash 2.sim/run-sim.sh         # also tb_lab_17.fst, the first note, and 2.sim/tb_lab_17.wavecrux
python3 0.doc/draw-lab17.py           # the drawings of 0.doc, from a Verilator run's output
aplay 2.sim/output/lab17.wav          # listen; additive.wav: the square, then the bell
```

| Bench | What it checks |
|---|---|
| [`tb_additive`](2.sim/tb_additive.sv) | the engine alone, a sample as soon as the last is done: every sample and every partial's phase, level and stage against [`additive_model`](2.sim/additive_model.sv); the clocks a sample; the square; half the rate; the bell ([lab 1](LAB_1---Partials/README.md#the-bench), [lab 3](LAB_3---Envelopes/README.md#the-bench)) |
| [`tb_lab_17`](2.sim/tb_lab_17.sv) | the chip, from its pins, with a short tune unit: power-up, S1 eight times, S2. A scoreboard computes every sample from each `set` and `play`; each partial's state too. The pins must carry the same samples ([`i2s_check`](../14.I2S_master/2.sim/i2s_check.sv) for the I2S rules). No click; the LEDs. Writes `lab17.wav` |
| [`wav_partials.py`](../../5.sim/0.models/wav_partials.py) | the sound of each bench: each partial's level, an absent one, a peak, the largest alias, when a partial fades out ([lab 2](LAB_2---Drawbars/README.md#the-bench)) |

JanusHDL runs `tb_additive` whole and plays only the tune's first note of `tb_lab_17` (`NOTES=1`). Verilator runs it all.

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin && gw_sh run-gowin.tcl                # -> impl/pnr/lab_17.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_17.fs  # or the Gowin Programmer

bash ../3.apicula/run-apicula.sh                  # -> ../3.apicula/build/lab_17.fs (Yosys, nextpnr, Apicula)
```

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.41.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-17:

| Check | Result |
|---|---|
| Verilator lint of the chip | clean |
| `tb_additive`: Verilator, JanusHDL `--strict --xprop merge` | ✅ 40 900 samples against the model, 0 errors; 32 partials in 228 clocks of 4480; the square's odd harmonics within 0.001 dB, the even ones under 0.1%; Gibbs 9.2% of the jump; 28 × A4 (12 320 Hz) muted, 27 × A4 sounds; bell partials 3 to 10 gone on time (1.104 to 0.153 s); `wav_partials.py` 29 checks, the bell's ends within 0.2% |
| `tb_lab_17`, Verilator, the whole tune (4.5 min) | ✅ 24 600 samples against the model, 0 clipped; 21 notes, 3 with the percussion; 24 568 frames at the pins, 0 errors; `wav_partials.py` 100 checks: each drawbar and harmonic within 0.02 dB; the additive square and saw: no stray peak above −62 dB (want −60 or less; lab 15's square −43 dB, saw −34 dB) |
| `tb_lab_17`, JanusHDL, the first note | ✅ 2400 samples against the model; 2368 frames at the pins, 0 errors; 9 spectrum checks |
| eduSOC bench (Verilator): `organ`, `synth_clocks` | ✅ `organ`: drawbars 16', 5⅓', 8' at 3072.0, 3071.5, 3071.8 (want 3071.9), the other six under 0.3; `synth_clocks`: the clocks in [part 4](LAB_4---eduSOC/README.md) |
| eduBOS5 `run-lint.sh`, all phases; `run-format.sh`; LintCrux; `reuse lint` | 0 findings; clean; clean; compliant |
| Gowin, timing | met: 108 MHz, Fmax 115.9 MHz |
| Gowin, resources | 1164 LUT (222 of them ALU), 92 RAM16 (cfg_ram, state_ram, the I2S FIFO), 726 registers (11 in the I/O blocks), 3 block RAMs (the sine table, 2 for the presets), 4 multipliers 18×18 (3 DSP blocks), 1 PLL |
| Apicula, timing | met: Fmax 110.9 MHz (seed 6). Seeds 1 to 10 give 99.1 to 110.9 MHz; all but 6 and 10 miss, each worst path starting at the reset, timed as data: [nextpnr#1864](https://github.com/YosysHQ/nextpnr/issues/1864) |
| Apicula, resources | 1388 LUT (446 of them ALU), 98 RAM16, 807 registers, 2 block RAMs, 6 multipliers 18×18, 1 PLL. The extra ALUs: constant compares on carry chains ([yosys#6698](https://github.com/YosysHQ/yosys/issues/6698)) and a 32×16 multiply without `MULTALU36X18` ([yosys#6699](https://github.com/YosysHQ/yosys/issues/6699)). ❌ The presets' ROM is wrong: `read_slang` fills 98 of its 512 words with the case default of `voicing` ([yosys#6700](https://github.com/YosysHQ/yosys/issues/6700)), so it takes 1 block RAM, not 2 |
| eduSOC with the partials, Gowin (HDMI) | met: 108 MHz, Fmax 110.0 MHz; 10 351 LUT (1433 ALU), 5932 registers, 25 block RAMs, 6 DSP blocks. The partials add about 1380 LUT, 870 registers, 1 block RAM and 2 DSP blocks to lab 16's |

**Status:** simulated; board test pending.

## Try it yourself

Play `2.sim/output/lab17.wav`, then try each step's questions: [1](LAB_1---Partials/README.md#try-it-yourself), [2](LAB_2---Drawbars/README.md#try-it-yourself), [3](LAB_3---Envelopes/README.md#try-it-yourself), [4](LAB_4---eduSOC/README.md#try-it-yourself).

## Go further

- [Fourier series](https://en.wikipedia.org/wiki/Fourier_series): a square, a saw, a triangle, as sums of sines; and the [Gibbs phenomenon](https://en.wikipedia.org/wiki/Gibbs_phenomenon).
- [Additive synthesis](https://en.wikipedia.org/wiki/Additive_synthesis): from tone wheels to today.
- [Hammond organ](https://en.wikipedia.org/wiki/Hammond_organ) and its [tonewheels](https://en.wikipedia.org/wiki/Tonewheel): drawbars, percussion, the Leslie speaker.
- [Jean-Claude Risset](https://en.wikipedia.org/wiki/Jean-Claude_Risset): the bells and the endless glissandos of his 1969 catalogue.
- [Inharmonicity](https://en.wikipedia.org/wiki/Inharmonicity): why a bell is not a note, and a piano a little bit not.

The next lab takes a shortcut: [wave tables](../18.soundsprites/README.md), recorded sounds played back.

[Next: Sound math, plus lab 1: partials >](LAB_1---Partials/README.md)<!-- nav -->

-----------
#### End-of-Document
