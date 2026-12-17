[< Prev: Soundbeeps lab 7: effects and tricks of the trade](../15.soundbeeps/LAB_7---EffectsAndTricks/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: 17. Sound math, plus: additive synthesis >](../17.soundmath-plus/README.md)<!-- nav -->

# Sound math, minus: subtractive synthesis

Lab 15's voices beep. An instrument needs more: a sound rich in harmonics, then a **filter** that takes away what you don't want. That is subtractive synthesis, the recipe of the analog synthesizers of the '70s and of most synthesizers today.

**What you'll build:** lab 15's four voices, plus three things. A filter: a one-pole low-pass, and a state-variable filter (low-, band- and high-pass at once) with a cutoff and a resonance the player sweeps. Noise, from an LFSR. One voice steering the next: ring modulation and hard sync. A player stands in for the CPU: the tune of lab 15 through the swept filter (the "wah"), then four bars SID style: a bass, a synced saw, a ring-modulated bell, a noise hi-hat. S1 changes the filter's mode, S2 its resonance.

```
power-up: low-pass, Q 1.4, the cutoff swept 240 to 2440 Hz and back
the filter: within 0.01 dB of its equations; Q 8 peaks 8.00 x; Q 0 asked: stable
```

**Where it lives:** the state-variable filter (Chamberlin, 1985) is in most digital synthesizers and audio plug-ins. LFSRs make the noise of the Commodore 64 and the NES, the scrambling of Wi-Fi and PCIe, and the test patterns of every SerDes.

<div align="center">
  <img alt="Block diagram of lab_16. The 27 MHz oscillator feeds fpga_pll, 108 MHz. S1 and S2 go through button_press: the filter's mode and the peak. sid_player, in the CPU's place, plays the tune and four bars SID style and sweeps the cutoff a step a sample. synth_voices (lab 15) with SUBTRACTIVE: phase += step for 4 voices in turn; noise, an LFSR each, 23 bits; sync and ring, the voice before steers; times the envelope and the level; dry, the voices not filtered, and wet, the voices with filt. The wet sum goes to synth_filter as x: one-pole low-pass, state-variable filter low, band, high, one multiplier, cutoff and damping kept stable. Its y goes back to the mix: dry + filtered, clipped to +-32767. The sample goes to lab 14's i2s_master, FIFO 32 samples, 24 107 Hz, on pins 56, 55, 54, 51 to the MAX98357A and the speaker. LED0-3 the mode, LED4 the peak, LED5 a click. In eduSOC the CPU is the player: csr.synth gains noise, ring, sync, filt and a filter register; sid.c; synth_clocks.c measures svf_step" width="100%" src="0.doc/lab16-blocks.png">
</div>

## Subtractive synthesis and the SID

Start from a waveform rich in harmonics (a saw or a pulse buzzes with all of them), take away with the filter what you don't want, shape the loudness with the envelope. Oscillator, filter, envelope.

Its most famous chip is the **SID** (MOS 6581, 1982), the sound of the Commodore 64. It is this lab on one chip:

<table>
<tr><th>SID</th><th>This lab</th></tr>
<tr><td>3 voices, each its own oscillator</td><td>4 voices, phase accumulators (lab 15)</td></tr>
<tr><td>saw, triangle, pulse, noise</td><td>the same, and two sines; noise from an LFSR, a cousin of <a href="../00.GPIO-LED-PushButton">lab 0</a>'s moving one</td></tr>
<tr><td>an ADSR envelope per voice</td><td>the ADSR (lab 15)</td></tr>
<tr><td>one filter for all voices: low-, band-, high-pass, resonance</td><td>the state-variable filter, and a one-pole</td></tr>
<tr><td>ring modulation, hard sync</td><td>the same: voice v follows voice v − 1</td></tr>
</table>

The SID's filter is analog, and it varies from chip to chip: two C64s don't sound quite the same. Ours is digital: every board sounds alike.

## How it works

### The filter: two integrators in a loop

<div align="center">
  <img alt="The state-variable filter: two integrators in a loop. x minus low minus q times band is high; high times f into the band integrator; band times f into the low integrator. low, band and high come out. The equations: low += f band; high = x - low - q band; band += f high; f = 2 sin(pi fc / rate), q = 1/Q; the one-pole beside it: lp1 += a (x - lp1). One multiplier, four times a sample, three clocks a product: S_LP1, S_LOW, S_DAMP, S_BAND, S_ADD1-3, S_OUT. The states hold a sample x 16 with room for 16 x a full sample, saturated. The f, q plane: the curve f^2 + 2fq = 4, past it unstable; q = 0 rings forever; the limits box f <= 0.875, 1/16 <= q <= 1.5" width="100%" src="0.doc/lab16-svf.png">
</div>

**The one-pole low-pass** is the simplest filter: each sample the output moves a part of the way toward the input.

lp1 += a × (x − lp1)

A small `a` moves slowly: the high tones, which change fast, are smoothed away. Above its cutoff it takes away 6 dB an octave.

**The state-variable filter** (Chamberlin) is two such integrators in a loop. Each sample:

```
low  += f × band
high  = x − low − q × band
band += f × high
```

f = 2 sin(π f<sub>c</sub> / rate) sets the cutoff f<sub>c</sub>; q = 1/Q sets the resonance. Low-, band- and high-pass come out at once; low + high is a notch. The low- and high-pass take away 12 dB an octave. With a small q the loop rings at the cutoff: a peak of Q × the input.

[`synth_filter`](../../2.rtl/1.lib/synth/synth_filter.sv) runs both on the same input. The mode bits pick the outputs, and they are added:

| Mode bit | Output | LED |
|---|---|---|
| 0 | high-pass | LED0 |
| 1 | band-pass | LED1 |
| 2 | low-pass | LED2 |
| 3 | one-pole low-pass | LED3 |

**The numbers.** Fixed point, as in lab 15: a state is a sample × 16 (4 bits below a sample, so a low cutoff still moves it), 24 bits: room for 16 × a full sample, the peak of Q 16. A state that would go past **saturates**; it never wraps. The cutoff is f × 2<sup>16</sup> (16 bits), the damping q × 128 (8 bits).

**One multiplier.** Four products a sample: a × (x − lp1), f × band, q × band, f × high. One multiplier serves them in turn, three clocks a product (the operands into registers, the multiply, the add), then three adds and the clip: 17 clocks of the 4480 a sample.

### Its limits: when a filter becomes an oscillator

The loop feeds band back to itself through f twice; q damps it. The loop is stable while

q > 0 and f² + 2fq < 4

At q = 0 nothing damps: a click rings forever. A sine oscillator, not a filter. Past the curve the ringing grows each sample until the states saturate. So `filter_limit` ([`synth_pkg`](../../2.rtl/1.lib/synth/synth_pkg.sv)) keeps what the player asks inside a box:

| Number | Limit | Why |
|---|---|---|
| cutoff | f ≤ 0.875 (57 344): f<sub>c</sub> ≤ 3474 Hz | f² + 2fq stays below 4 |
| damping | q ≥ 1/16 (8): Q ≤ 16, a peak of 24 dB | rings, but dies away; the peak fits the states |
| damping | q ≤ 1.5 (192) | f² + 2fq ≤ 0.77 + 2.63 = 3.39 at most |

The bench asks for damping 0 and cutoff 65 535: the filter stays stable, and the click's ringing dies away.

### The response, measured

<div align="center">
  <img alt="The filter's response, measured by tb_filter: a sine at each frequency through the RTL, its gain against the equations' (dashed), fc 1000 Hz. Q 0.7: no peak; the low-pass falls 12 dB an octave above 1 kHz, the one-pole 6 dB, the high-pass its mirror, the band-pass 6 dB an octave both ways; each SVF output -3 dB at the cutoff. Near 12 kHz the low-pass levels off at -34 dB and the high-pass rises 2 dB. Q 8: a peak of 8 x, 18 dB, at the cutoff in the low-, band- and high-pass. Measured and computed agree within 0.01 dB" width="100%" src="0.doc/lab16-response.png">
</div>

`tb_filter` plays a sine through the RTL at each frequency and measures the output's gain. The dashed lines are the same equations with real numbers: |H(e<sup>jω</sup>)| of

low = f² z<sup>−1</sup> / D, band = f (1 − z<sup>−1</sup>) / D, high = (1 − z<sup>−1</sup>)² / D, D = (1 − z<sup>−1</sup>)² + f q z<sup>−1</sup> (1 − z<sup>−1</sup>) + f² z<sup>−1</sup>

| Filter, f<sub>c</sub> 1000 Hz | 247 Hz | 1001 Hz | 4002 Hz |
|---|---|---|---|
| one-pole | −0.26 dB | −2.99 dB | −11.91 dB |
| low-pass, Q 0.7 | −0.11 dB | −3.01 dB | −21.55 dB |
| band-pass, Q 0.7 | −12.22 dB | −3.01 dB | −9.88 dB |
| high-pass, Q 0.7 | −24.34 dB | −3.00 dB | +1.79 dB |
| notch, Q 0.7 | −0.66 dB | −62.65 dB | +1.18 dB |
| low-pass, Q 8 | +2.37 dB (494 Hz) | +18.07 dB: 8.00 × | −9.20 dB (2001 Hz) |

Every gain equals the analytic one to 0.01 dB.

### Noise, ring modulation, hard sync

<div align="center">
  <img alt="Noise, and one voice steering another. The LFSR: 23 bits, shifts left; bit 22 xor bit 17 comes in at bit 0. The sample takes 8 bits, spread out as the SID's: 20, 18, 14, 11, 9, 5, 2, 0. 2^23 - 1 = 8 388 607 states before it repeats. 400 noise samples from the seed. From the chip, the first bar: voice 1, the bass, a pulse at A2, the master, dashed lines at its periods; voice 2, a saw set to C4, hard-synced: it starts again with each of the bass's periods; voice 3, a triangle at C5, ring-modulated: its sign flips while voice 2 is in its upper half" width="100%" src="0.doc/lab16-steer.png">
</div>

**Noise** is a 23-bit **LFSR**, a linear-feedback shift register: each step it shifts left and takes in bit 22 xor bit 17. It walks through all 2<sup>23</sup> − 1 = 8 388 607 states but zero before it repeats: 2 minutes of steps at the hi-hat's pitch (C8, 16 steps a period). The sample takes 8 of its bits, spread out as the SID's (neighbors would only repeat a step later). As in the SID, the LFSR steps when the voice's phase passes a 16th of a turn: the note's step sets the noise's color.

**Ring modulation:** the voice's wave times ±1, the sign of the voice before (its phase's top bit). The sum and difference of the two pitches come out: a bell, a robot.

**Hard sync:** when the voice before wraps (a new period), this voice's phase starts again at 0. The pair sounds at the master's pitch, with the slave's color: move the slave's step and the color changes, not the note. The SID wires it the same way: voice v follows voice v − 1, voice 0 the last. Both read the voice before as the sample began, so the order the voices are computed in does not matter.

### The wah

<div align="center">
  <img alt="The wah: a cutoff that moves while a note holds. The cutoff over the bench's samples, up and down between 240 and 2440 Hz. Two moments of the lead, a saw: with the cutoff low, the output is nearly a sine; with it high, the saw's edge comes back. The saw's own pitch does not move; the pitch heard bends by up to 23 cents while the cutoff crosses the note, as the filter's phase there moves with it" width="100%" src="0.doc/lab16-wah.png">
</div>

The player moves the cutoff a step each sample, from 240 Hz to 2440 Hz and back in about 1.3 s. With the cutoff low, the low-pass leaves little more than the saw's first harmonic: dark. With it high, the saw's edge comes back: bright. The sound of a wah pedal, and of every synth bass since the Minimoog.

A moving filter also bends the pitch a little. While the cutoff crosses the note, the filter's phase at the note's frequency moves with it, and a phase that moves is a small change of frequency. Measured on the tune: the saw into the filter is exact (0.00 cents); out of it, the first note is 23 cents sharp, where the filter's phase says 21.

### One voice at a time, and one filter

Lab 15's [`synth_voices`](../../2.rtl/1.lib/synth/synth_voices.sv) gains a parameter, `SUBTRACTIVE`. With it, each voice also keeps its LFSR and its wrap bit; a voice with `filt` adds into the **wet** sum, the others into the **dry** one. After the last voice the wet sum goes to the filter (`f_start`, `f_x`); its output comes back (`f_y`) and is added to the dry sum, clipped: about 17 clocks more than lab 15's 98 a sample. Lab 15 sets `SUBTRACTIVE = 0`: the same voices, no filter.

### The chip: lab_16

| Block | Its job |
|---|---|
| [`synth_voices`](../../2.rtl/1.lib/synth/synth_voices.sv) | lab 15's 4 voices, plus noise, ring, sync, the wet and dry sums |
| [`synth_filter`](../../2.rtl/1.lib/synth/synth_filter.sv) | the one-pole and the state-variable filter, one multiplier |
| [`synth_pkg`](../../2.rtl/1.lib/synth/synth_pkg.sv) | the types; the LFSR (`lfsr_next`); the filter's settings and limits (`filter_cfg_t`, `filter_limit`); the note table |
| [`sid_player`](1.gowin/src/sid_player.sv) | the CPU's part: the tune, the bars, the cutoff's sweep |
| [`lab_16`](1.gowin/src/lab_16.sv) | the chip: PLL, S1 and S2, the filter's settings, a sample a frame into lab 14's [`i2s_master`](../14.I2S_master/1.gowin/src/i2s_master.sv), the LEDs |
| [`lab_16_pkg`](1.gowin/src/lab_16_pkg.sv) | the sounds, the sweep, the modes, the tune |

| On the board | What it does |
|---|---|
| power-up | the tune through the swept low-pass, then the four bars, again and again |
| **S1** | the next mode: low-pass, band-pass, high-pass, notch, one-pole |
| **S2** | the resonance: soft (Q 1.4) or a peak (Q 8) |
| LED0-LED3 | the mode's bits (high, band, low, one-pole); a lit LED is a 1 |
| LED4 | the peak |
| LED5 | the FIFO ran empty once: a click |

Connect a speaker as in [lab 14](../14.I2S_master/README.md#connect-it).

### The software side: eduSOC

eduSOC's [`synth_audio`](../../2.rtl/1.lib/synth/synth_audio.sv) holds the same voices and filter. `csr.synth` gains:

| Register | Fields |
|---|---|
| `shape` | `wave` 6: noise; `ring`, `sync`, `filt`: one bit each |
| `filter` | `cutoff` (f × 2<sup>16</sup>, 16 bits), `damping` (q × 128, 8 bits), `mode` (4 bits, as above) |

[`voices.h`](../../4.sw/drivers/voices.h) adds `HW_NOISE`, `HW_RING`, `HW_SYNC`, `HW_FILT`, `hw_filter(cutoff, damping, mode)`, and `hw_cutoff(rate, hz)`: f from a frequency, 2 sin(x) as 2x − x³/3, no floating point. [`sid.c`](../../4.sw/examples/sid.c) plays this lab's tune and bars, and moves the cutoff once a millisecond: one register write.

**What the filter costs the CPU.** [`synth_clocks.c`](../../4.sw/examples/synth_clocks.c) also runs the same low-pass in software (`svf_step()` in [`synth.h`](../../4.sw/examples/synth.h)), on the eduSOC bench:

| Work | Clocks | How often |
|---|---|---|
| a sample through the filter, software: `svf_step()` | 243.0 | each sample |
| `hw_filter()`: a new cutoff to the hardware | 26.0 | each change |
| a sample through the filter, hardware | 0 | |

In software the filter takes 5.4 % of the CPU's 4480 clocks a sample; in hardware the CPU pays only when it moves the cutoff.

```sh
cd 6.build && make load APP=sid    # on the board
cd 5.sim && make soc-sid           # in simulation: sid.wav, its notes checked
```

eduSOC keeps the whole filter: with it the SoC still meets 108 MHz on Gowin (Fmax 113.7 MHz), for about 1090 LUTs, 620 registers and a DSP block.

## The real-life concept

- **Digital filters:** a few multiplies and adds a sample, with feedback. The same equations as an analog filter's, sampled; near half the rate they part.
- **Stability:** a feedback loop with too little damping is an oscillator. Know its limits and enforce them in hardware, not in the caller's good will.
- **Fixed point:** headroom for the peak, bits below the sample for the slow moves, saturation where a wrap would be heard.
- **LFSRs:** one XOR, a long sequence: noise, scramblers, CRCs, test patterns.
- **Time-multiplexing:** one multiplier for four products, as lab 15's voices share theirs.

## Run it

Simulation (WSL or Linux; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup; `g++` for the speaker model; Python 3 for the note check):

```sh
bash 2.sim/run-sim.sh                 # lint, the benches, the note check; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh  # the whole script, 1.5 s of sound, in about two minutes
FULL=1 bash 2.sim/run-sim.sh          # the whole script in JanusHDL too (hours)
SIMS=verilator TRACE=1 bash 2.sim/run-sim.sh  # also noise.csv, response.csv, ring.csv, voices.csv, notes.csv
python3 0.doc/draw-lab16.py           # the drawings of 0.doc, from the TRACE=1 files
aplay 2.sim/output/lab16.wav          # listen
```

| Bench | What it checks |
|---|---|
| [`tb_noise`](2.sim/tb_noise.sv) | the LFSR: 100 000 steps against x<sup>23</sup> + x<sup>18</sup> + 1, with a model of its own; then the period: the seed back after exactly 2<sup>23</sup> − 1 steps, never all zeros |
| [`tb_filter`](2.sim/tb_filter.sv) | the filter: every sample against an integer model of its own (both filters, the limits, saturation, the modes, the clip); the gain at 3 frequencies a mode against the analytic one (within 2%); the peak of Q 8; damping 0 and cutoff 65 535 asked: stable; a full square at Q 16: saturated, never wrapped |
| [`tb_lab_16`](2.sim/tb_lab_16.sv) | the chip, from its pins, 1.5 s of sound with a short tune unit: power-up, S2, S1 four times. A scoreboard of its own computes every sample from each `play` and the sweep: lab 15's voice, the noise, ring, sync, the filter, the mix; each voice's phase and LFSR too. Hard sync measured on the chip. The pins must carry the same samples ([`i2s_check`](../14.I2S_master/2.sim/i2s_check.sv) for the I2S rules). Every sound played, no click, PA_EN, the LEDs. Writes `lab16.wav` |
| [`wav_notes.py`](../../5.sim/0.models/wav_notes.py) | the `.wav`: each of the tune's 11 notes, its pitch from the zero crossings, within 30 cents: the sweep bends the pitch heard (above); a wrong note is 100 cents off |

JanusHDL plays only the tune's first 2 notes (`NOTES=2`) and steps the LFSR 100 000 times. Verilator runs it all.

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                 # -> impl/pnr/lab_16.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_16.fs    # or the Gowin Programmer

bash 3.apicula/run-apicula.sh                       # -> 3.apicula/build/lab_16.fs (Yosys, nextpnr, Apicula)
```

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.38.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-09, 2026-12-16:

| Check | Result |
|---|---|
| Verilator lint of the chip | clean |
| `tb_noise`: Verilator (the whole period), JanusHDL `--strict --xprop merge` (100 000 steps) | ✅ 100 000 steps as x<sup>23</sup> + x<sup>18</sup> + 1 says; the seed back after 8 388 607 steps |
| `tb_filter`: Verilator, JanusHDL | ✅ every sample against the model, 0 errors (175 744; with TRACE=1 2 141 824); every gain equal to the analytic one within 0.01 dB; Q 8: 8.00 ×; damping 0 asked: Q 16, the click's ringing down to 1 after 11 000 samples; a full square at Q 16: saturated 293 times |
| `tb_lab_16`, Verilator, the whole script (85 s) | ✅ 36 300 samples against the scoreboard, 191 clipped; notes of each sound 34, 12, 12, 12, 48; 12 671 samples ring-modulated, 136 hard syncs, 18 000 noise steps; 36 268 frames at the pins, 0 errors; `wav_notes.py`: 11 notes within 30 cents (the first +23.16, the last +0.84) |
| `tb_lab_16`, JanusHDL, the first 2 notes (6 min) | ✅ 1800 samples against the scoreboard; 1768 frames at the pins, 0 errors; the first note +23.16 cents |
| eduSOC bench (Verilator): `sid`, `synth_clocks`, `beeps` | ✅ `sid`: the first note 329.21 Hz, `wav_notes.py` 7 notes within 1.97 cents; the clocks in the table above; `beeps` as in lab 15 (5 notes within 0.17 cents) |
| eduBOS5 `run-lint.sh`, all phases; `run-format.sh`; LintCrux; `reuse lint` | 0 findings; clean; clean; compliant |
| Gowin, timing | met: 108 MHz, Fmax 115.3 MHz |
| Gowin, resources | 2463 LUT (487 of them ALU), 2186 registers (11 in the I/O blocks), 1 block RAM (the sine table), 4 multipliers 18×18 and 1 36×18 (3 DSP blocks), 1 PLL |
| Apicula, timing; resources | ❌ missed: Fmax 88.7, 92.4, 92.7 MHz (seeds 1 to 3); 3076 LUT4, 922 ALU, 1874 DFF, 1 block RAM, 5 multipliers 18×18, 2 9×9. Each critical path starts at the reset: nextpnr times its assertion through a flop's CLEAR to Q, about 3.8 ns, then a short data path: [nextpnr#1864](https://github.com/YosysHQ/nextpnr/issues/1864) ([#24](https://github.com/chili-chips/eduBOS5/issues/24)) |
| eduSOC with the synth and the filter, Gowin (HDMI) | met: 108 MHz, Fmax 113.7 MHz; 8972 LUT (1239 ALU), 5064 registers, 24 block RAMs, 4 DSP blocks. The filter adds about 1090 LUT, 620 registers and a DSP block |

Planted bugs, one at a time, each must fail:

<img src="../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail, as it must.

| Planted bug | Caught by | Result |
|---|---|---|
| the LFSR's second tap one bit off (bit 16, not 17) | `tb_noise` | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "step 15: 7c0001, want 7c0000"; "the seed back after 458745 steps, want 8388607" |
| the damping's sign flipped (`x − low + q × band`) | `tb_filter` | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "sample 18436: 298, want 247" |
| the overflow check a bit short (`v[25:24]`): a state past its limit wraps | `tb_filter` | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "sample 172081: -32767, want 32767": the full square at Q 16 flips |
| no limits: the filter takes the cutoff and damping as asked | `tb_filter` | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "sample 116741: 82, want 81"; the click at damping 0: 4191 left after 11 000 samples |
| ring and sync follow the voice after, not the one before | the scoreboard | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "sample 6003: -12924, want -13681" |
| hard sync on the voice's own wrap, not its master's | the scoreboard | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "sample 6093, voice 2: phase 02c73cae ..., want 052847e4" |

**Status:** simulated; board test pending.

## Try it yourself

1. Play `2.sim/output/lab16.wav`. On the board, press S2 for the peak, then S1 through the modes: which one sounds like a wah, which like a telephone?
2. Set the damping to 0 in `lab_16_pkg` (`DAMP_PEAK`). What does `filter_limit` make of it? Remove the limit and run `tb_filter`: what happens to the click?
3. Give the LFSR the taps of a 15-bit one (x<sup>15</sup> + x<sup>14</sup> + 1). How much shorter is its period? Can you hear it repeat?
4. Move the synced saw's note (`bar()` in `lab_16_pkg`) up and down. The pitch heard stays; what changes?
5. **Bold:** a second filter, for the dry voices, or a 24 dB low-pass: two state-variable filters in a row. How many clocks a sample, how many multipliers?

## Go further

- [MOS Technology SID](https://en.wikipedia.org/wiki/MOS_Technology_6581): the chip, its filter, and why every C64 sounds a little different.
- [State variable filter](https://en.wikipedia.org/wiki/State_variable_filter): the analog circuit behind the digital one.
- [Linear-feedback shift register](https://en.wikipedia.org/wiki/Linear-feedback_shift_register): the taps that give the longest sequence.
- [Ring modulation](https://en.wikipedia.org/wiki/Ring_modulation) and [oscillator sync](https://en.wikipedia.org/wiki/Oscillator_sync): two voices, one sound.
- [Subtractive synthesis](https://en.wikipedia.org/wiki/Subtractive_synthesis): from the Moog to today.

The next lab takes the opposite road: [additive synthesis](../17.soundmath-plus), where a sound is built up from sines instead of carved out of a buzz.

[Next: 17. Sound math, plus: additive synthesis >](../17.soundmath-plus/README.md)<!-- nav -->

-----------
#### End-of-Document
