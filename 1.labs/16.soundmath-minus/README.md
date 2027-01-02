[< Prev: Soundbeeps lab 7: effects and tricks of the trade](../15.soundbeeps/LAB_7---EffectsAndTricks/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: Sound math, minus lab 1: the filter >](LAB_1---Filter/README.md)<!-- nav -->

# Sound math, minus: subtractive synthesis

Lab 15's voices beep. An instrument needs more: a sound rich in harmonics, and a **filter** that takes away what you don't want. That is subtractive synthesis, the recipe of the '70s analog synthesizers and of most synthesizers today.

**What you'll build:** lab 15's four voices, plus a filter, noise, and one voice steering the next.
- **The filter:** a one-pole low-pass, and a state-variable filter that gives low-, band- and high-pass at once. The player sweeps its cutoff and resonance.
- **Noise** from an LFSR.
- **Ring modulation and hard sync:** a voice follows the one before.

A player stands in for the CPU. It plays lab 15's tune through the swept filter (the "wah"), then four bars SID style: a bass, a synced saw, a ring-modulated bell and a noise hi-hat. S1 changes the filter's mode, S2 its resonance.

```
power-up: low-pass, Q 1.4, the cutoff swept 240 to 2440 Hz and back
the filter: within 0.01 dB of its equations; Q 8 peaks 8.00 x; Q 0 asked: stable
```

**Where it lives:** the state-variable filter (Chamberlin, 1985) is in most digital synthesizers and audio plug-ins. LFSRs make the noise of the Commodore 64, and the scrambling of Wi-Fi and PCIe.

<div align="center">
  <img alt="Block diagram of lab_16. The 27 MHz oscillator feeds fpga_pll, 108 MHz. S1 and S2 go through button_press: the filter's mode and the peak. sid_player, in the CPU's place, plays the tune and four bars SID style and sweeps the cutoff a step a sample. synth_voices (lab 15) with SUBTRACTIVE: phase += step for 4 voices in turn; noise, an LFSR each, 23 bits; sync and ring, the voice before steers; times the envelope and the level; dry, the voices not filtered, and wet, the voices with filt. The wet sum goes to synth_filter as x: one-pole low-pass, state-variable filter low, band, high, one multiplier, cutoff and damping kept stable. Its y goes back to the mix: dry + filtered, clipped to +-32767. The sample goes to lab 14's i2s_master, FIFO 32 samples, 24 107 Hz, on pins 56, 55, 54, 51 to the MAX98357A and the speaker. LED0-3 the mode, LED4 the peak, LED5 a click. In eduSOC the CPU is the player: csr.synth gains noise, ring, sync, filt and a filter register; sid.c; synth_clocks.c measures svf_step" width="100%" src="0.doc/lab16-blocks.png">
</div>

## Subtractive synthesis and the SID

Start from a waveform rich in harmonics; a saw or a pulse buzzes with all of them. Filter away what you don't want, then shape the loudness with the envelope. Oscillator, filter, envelope.

Its most famous chip is the **SID** (MOS 6581, 1982), the sound of the Commodore 64. It is this lab on one chip:

<table>
<tr><th>SID</th><th>This lab</th></tr>
<tr><td>3 voices, each its own oscillator</td><td>4 voices, phase accumulators (lab 15)</td></tr>
<tr><td>saw, triangle, pulse, noise</td><td>the same, and two sines; noise from an LFSR, a shift register as in <a href="../00.GPIO-LED-PushButton/LAB_3---PatternsAndButtons/README.md">lab 0, part 3</a>'s moving light, with feedback</td></tr>
<tr><td>an ADSR envelope per voice</td><td>the ADSR (lab 15)</td></tr>
<tr><td>one filter for all voices: low-, band-, high-pass, resonance</td><td>the state-variable filter, and a one-pole</td></tr>
<tr><td>ring modulation, hard sync</td><td>the same: voice v follows voice v − 1</td></tr>
</table>

The SID's filter is analog, and it varies from chip to chip: two C64s don't sound quite the same. Ours is digital: every board sounds alike.

## The steps

The lab comes in three steps, each a page. All three use lab 16's chip, below.

| Lab | Topic | What you learn |
|---|---|---|
| [1](LAB_1---Filter/README.md) | the filter | a one-pole and a state-variable filter; when a filter becomes an oscillator; the response, measured |
| [2](LAB_2---NoiseRingSync/README.md) | noise, ring modulation, hard sync | an LFSR's noise; one voice steering the next |
| [3](LAB_3---WahAndMix/README.md) | the wah, and the mix | a cutoff that moves; how the filter joins lab 15's voices |

## The chip: lab_16

| Block | Its job |
|---|---|
| [`synth_voices`](../../2.rtl/1.lib/audio/synth_voices.sv) | lab 15's 4 voices, plus noise, ring, sync, the wet and dry sums |
| [`synth_filter`](../../2.rtl/1.lib/audio/synth_filter.sv) | the one-pole and the state-variable filter, one multiplier |
| [`synth_pkg`](../../2.rtl/1.lib/audio/synth_pkg.sv) | the types; the LFSR (`lfsr_next`); the filter's settings and limits (`filter_cfg_t`, `filter_limit`); the note table |
| [`sid_player`](1.gowin/src/sid_player.sv) | the CPU's part: the tune, the bars, the cutoff's sweep |
| [`lab_16`](1.gowin/src/lab_16.sv) | the chip: PLL, S1 and S2, the filter's settings, a sample a frame into lab 14's [`i2s_master`](../../2.rtl/1.lib/audio/i2s_master.sv), the LEDs |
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

## The software side: eduSOC

eduSOC's [`synth_audio`](../../2.rtl/1.lib/audio/synth_audio.sv) has the same voices and filter. `csr.synth` gains:

| Register | Fields |
|---|---|
| `shape` | `wave` 6: noise; `ring`, `sync`, `filt`: one bit each |
| `filter` | `cutoff` (f × 2<sup>16</sup>, 16 bits), `damping` (q × 128, 8 bits), `mode` (4 bits, as above) |

[`voices.h`](../../4.sw/drivers/voices.h) adds `HW_NOISE`, `HW_RING`, `HW_SYNC`, `HW_FILT`, `hw_filter(cutoff, damping, mode)` and `hw_cutoff(rate, hz)`. The last turns a frequency into f, with 2 sin(x) as 2x − x³/3 and no floating point. [`sid.c`](../../4.sw/examples/sid.c) plays this lab's tune and bars, and moves the cutoff once a millisecond, one register write each time.

**What the filter costs the CPU.** [`synth_clocks.c`](../../4.sw/examples/synth_clocks.c) also runs the same low-pass in software (`svf_step()` in [`synth.h`](../../4.sw/examples/synth.h)) on the eduSOC bench:

| Work | Clocks | How often |
|---|---|---|
| a sample through the filter, software: `svf_step()` | 243.0 | each sample |
| `hw_filter()`: a new cutoff to the hardware | 26.0 | each change |
| a sample through the filter, hardware | 0 | |

In software the filter takes 5.4% of the CPU's 4480 clocks a sample. In hardware the CPU pays only when it moves the cutoff.

```sh
cd 6.build && make load APP=sid    # on the board
cd 5.sim && make soc-sid           # in simulation: sid.wav, its notes checked
```

eduSOC keeps the whole filter; its cost is in the [results](#results).

## The real-life concept

- **Digital filters:** a few multiplies and adds a sample, with feedback. They follow an analog filter's equations, sampled, and part from them near half the rate.
- **Stability:** a feedback loop with too little damping is an oscillator. Know its limits, and enforce them in hardware, not by trusting the caller.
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
| [`tb_filter`](2.sim/tb_filter.sv) | the filter: every sample against an integer model of its own (both filters, the limits, saturation, the modes, the clip); the gain at 3 frequencies a mode against the analytic one (within 2%); the peak of Q 8; damping 0 and cutoff 65 535 asked: stable; a full square at Q 16: saturated, never wrapped; DC through the one-pole: as close from below as from above |
| [`tb_lab_16`](2.sim/tb_lab_16.sv) | the chip, from its pins, 1.5 s of sound with a short tune unit: power-up, S2, S1 four times. A scoreboard of its own computes every sample from each `play` and the sweep: lab 15's voice, the noise, ring, sync, the filter, the mix; each voice's phase and LFSR too. Hard sync measured on the chip. The pins must carry the same samples ([`i2s_check`](../14.I2S_master/2.sim/i2s_check.sv) for the I2S rules). Every sound played, no click, PA_EN, the LEDs. Writes `lab16.wav` |
| [`wav_notes.py`](../../5.sim/0.models/wav_notes.py) | the `.wav`: each of the tune's 11 notes, its pitch from the zero crossings (a long note: its harmonics), within 30 cents: the sweep bends the pitch heard (above); a wrong note is 100 cents off |

JanusHDL plays only the tune's first 2 notes (`NOTES=2`) and steps the LFSR 100 000 times. Verilator runs it all.

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                 # -> impl/pnr/lab_16.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_16.fs    # or the Gowin Programmer

bash ../3.apicula/run-apicula.sh                    # -> ../3.apicula/build/lab_16.fs (Yosys, nextpnr, Apicula)
```

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-09:

| Check | Result |
|---|---|
| Verilator lint of the chip | clean |
| `tb_noise`: Verilator (the whole period), JanusHDL `--strict --xprop merge` (100 000 steps) | ✅ 100 000 steps as x<sup>23</sup> + x<sup>18</sup> + 1 says; the seed back after 8 388 607 steps |
| `tb_filter`: Verilator, JanusHDL | ✅ every sample against the model, 0 errors (187 744; with TRACE=1 2 153 824); every gain equal to the analytic one within 0.01 dB; Q 8: 8.00 ×; damping 0 asked: Q 16, the click's ringing down to 1 after 11 000 samples; a full square at Q 16: saturated 293 times; DC ±1000 through the one-pole at 20 Hz: ±994, the same either side |
| `tb_lab_16`, Verilator, the whole script (85 s) | ✅ 36 300 samples against the scoreboard, 191 clipped; notes of each sound 34, 12, 12, 12, 48; 12 671 samples ring-modulated, 136 hard syncs, 18 000 noise steps; 36 268 frames at the pins, 0 errors; `wav_notes.py`: 11 notes within 30 cents (the first +23.16, the last +0.84) |
| `tb_lab_16`, JanusHDL, the first 2 notes | ✅ 1800 samples against the scoreboard; 1768 frames at the pins, 0 errors; the first note +23.16 cents |
| eduSOC bench (Verilator): `sid`, `synth_clocks`, `beeps` | ✅ `sid`: the first note 329.21 Hz, `wav_notes.py` 7 notes within 1.97 cents; the clocks in the table above; `beeps` as in lab 15 (5 notes within 0.17 cents) |
| eduBOS5 `run-lint.sh`, all phases; `run-format.sh`; LintCrux; `reuse lint` | 0 findings; clean; clean; compliant |
| Gowin, timing | met: 108 MHz, Fmax 108.3 MHz (115.3 with the I2S FIFO in registers) |
| Gowin, resources | 2210 LUT (487 of them ALU), 16 RAM16 (the I2S FIFO), 1676 registers (11 in the I/O blocks), 1 block RAM (the sine table), 4 multipliers 18×18 and 1 36×18 (3 DSP blocks), 1 PLL |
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

Play `2.sim/output/lab16.wav`, then try each step's questions: [1](LAB_1---Filter/README.md#try-it-yourself), [2](LAB_2---NoiseRingSync/README.md#try-it-yourself), [3](LAB_3---WahAndMix/README.md#try-it-yourself).
Then, if you like, the [bonus: timing closure](#bonus-timing-closure-optional).

## Go further

- [MOS Technology SID](https://en.wikipedia.org/wiki/MOS_Technology_6581): the chip, its filter, and why every C64 sounds a little different.
- [State variable filter](https://en.wikipedia.org/wiki/State_variable_filter): the analog circuit behind the digital one.
- [Linear-feedback shift register](https://en.wikipedia.org/wiki/Linear-feedback_shift_register): the taps that give the longest sequence.
- [Ring modulation](https://en.wikipedia.org/wiki/Ring_modulation) and [oscillator sync](https://en.wikipedia.org/wiki/Oscillator_sync): two voices, one sound.
- [Subtractive synthesis](https://en.wikipedia.org/wiki/Subtractive_synthesis): from the Moog to today.

The next lab takes the opposite road: [additive synthesis](../17.soundmath-plus), where a sound is built up from sines instead of carved out of a buzz.

## Bonus: timing closure (optional)

*Outside the lab's main story: a side trip for the curious. The lab works without it.*

Lab 14 met its 108 MHz with room to spare. Lab 16 reuses its I2S master, adds the synth, and meets 108 MHz by a hair. Where did the margin go, and how do you win it back?

### Slack, Fmax, margin

- **A path** runs from one flop to the next: through LUTs (logic) and the wires between them (routing). It must arrive within one clock: 9.26 ns at 108 MHz.
- **Slack** = the clock period minus the path's delay. Above 0: met. Below 0: the chip may compute wrong values.
- **Fmax** = 1 / the worst path's delay: the fastest clock the design could take.
- **Margin** = Fmax over the clock we run. A small margin is fragile: any change moves the placement, and Fmax with it.

### Lab 14 alone, then inside lab 16

Gowin EDA 1.9.12.04, the same 108 MHz clock:

<table>
<tr><th></th><th>Lab 14</th><th>Lab 16</th></tr>
<tr><td>logic (LUT, ALU, RAM16)</td><td>268 of 20 736: 2%</td><td>2306: 12%</td></tr>
<tr><td>registers</td><td>140 of 15 750: under 1%</td><td>1676: 11%</td></tr>
<tr><td>Fmax</td><td>167.1 MHz</td><td>108.3 MHz</td></tr>
<tr><td>margin over 108 MHz</td><td><b>59.1 MHz</b> (55%)</td><td><b>0.3 MHz</b> (0.3%)</td></tr>
<tr><td>the worst path</td><td>i2s_master: slot to level, the FIFO's count, 5.95 ns</td><td>synth_voices: the envelope, e to vs[0].level, 9.20 ns</td></tr>
<tr><td>its logic levels; logic and routing</td><td>9; 3.82 ns logic, 1.90 ns routing (32%)</td><td>9; 3.34 ns logic, 5.63 ns routing (<b>61%</b>)</td></tr>
<tr><td>i2s_master's worst path</td><td>5.95 ns, slack 3.28</td><td>5.86 ns, slack 3.40</td></tr>
</table>

Two lessons:
- **The worst path is not the one you expect.** Lab 14's I2S master keeps its slack inside lab 16. The new critical path is lab 15's envelope, which lab 14 never had.
- **A fuller chip has longer wires.** Nine times the logic is spread over more of the die. The envelope's path spends 61% of its time in wires; lab 14's spent 32%. One of its nets drives 22 inputs, and the last wire, to voice 0's register, is 1.77 ns alone.

### Read Gowin's timing report

Open `1.gowin/impl/pnr/lab_16_tr_content.html` (or the IDE: Timing Analysis Report):

1. **Max Frequency Summary:** Fmax and the logic levels of the worst path.
2. **Setup Paths Table:** the 25 worst paths, Path 1 first: its slack, From, To.
3. **Path1, Data Arrival Path:** one row a step. `tC2Q`: the flop's clock to Q. `tINS`: a cell (a LUT, an ALU of the carry chain). `tNET`: a wire. `FANOUT`: the inputs a net drives.
4. **Path Statistics:** the cell and route shares. Mostly route: think placement, fanout, distance. Mostly cell: think fewer logic levels.

Names come from the RTL: `u_synth/e.dec_1_s0` is bit 1 of `e.dec` in `synth_voices`; `n1786_s45` to `_s64` are the ALUs of one carry chain: `e.dec > e.sus`, in `env_pick` ([`synth_pkg`](../../2.rtl/1.lib/audio/synth_pkg.sv)).

### The pipeline stage

A **pipeline register** cuts a long path in two. Each half gets its own clock. The cost: one clock of latency, and the flops.

Here the voice FSM already spends a clock a step, so the cut is cheap. With `ENV_PIPE`, `synth_voices` keeps `env_pick`'s result in a new register, `picked_r`, at `S_PICK`. A new step, `S_KEEP`, writes it back to the voice a clock later.

<div align="center">
  <img alt="Lab 16's critical path before and after the pipeline register. Before: the flop e, the compare dec greater than sus on a carry chain, env_pick, the write-back to voice v of 4, the flop vs[v]: 9.20 ns of a 9.26 ns clock, slack 0.03, 61% routing. After: the same up to env_pick, then the new flop picked_r; the write-back a clock later. e to picked_r: 7.50 ns, slack 1.72. The new worst path: the step register to the enable of voice 3's 106 bits, 7.59 ns, slack 1.63, mostly one long wire. Fmax 108.3 to 131.1 MHz; 73 flops and one clock a voice" width="100%" src="0.doc/lab16-timing.png">
</div>

| | Lab 16 | Lab 16 bonus |
|---|---|---|
| Fmax | 108.3 MHz | **131.1 MHz** |
| margin over 108 MHz | 0.3 MHz | **23.1 MHz** (21%) |
| the worst path | e to vs[0].level, 9.20 ns, 9 levels | step to vs[3]'s enable, 7.59 ns, 3 levels, 84% routing |
| the envelope's path | 9.20 ns, slack 0.03 | e to picked_r: 7.50 ns, slack 1.72 |
| resources | 2210 LUT, 1676 registers | 2209 LUT, 1749 registers (+73) |
| clocks a voice | 24 | 25: a sample 4 clocks later, of 4480 |

**Is the latency harmless?** Yes. A sample now takes 4 clocks (37 ns) more, of the 4480 between two samples, and the I2S FIFO holds 32 samples. The samples are the same: `tb_lab_16` on the bonus chip checks all 36 300 against its model, 0 errors, and 36 268 frames at the pins (Verilator); JanusHDL passes the first 2 notes. The bonus's `lab16.wav` is byte for byte lab 16's.

**How it is selected.** Lab 16 stays as it is. The bonus is a build of its own, with nothing to remember:

| File | What it does |
|---|---|
| [`synth_voices`](../../2.rtl/1.lib/audio/synth_voices.sv) | parameter `ENV_PIPE`, default 0: `picked_r` and `S_KEEP`. With 0 the code is the same as ever: Gowin builds lab 16 exactly as before (2210 LUT, 108.3 MHz) |
| [`lab_16_bonus`](1.gowin/src/lab_16_bonus.sv) | lab_16 with `ENV_PIPE` 1, the same pins |
| [`lab_16_bonus.gprj`](1.gowin/lab_16_bonus.gprj), [`timing_bonus.sdc`](1.gowin/constraints/timing_bonus.sdc) | the project; the clocks, one level down (`u_lab/u_pll`) |
| [`run-gowin-bonus.tcl`](1.gowin/run-gowin-bonus.tcl) | the build: `run-gowin.tcl` with the top `lab_16_bonus` |

A parameter, not a copy: one source, two builds. Gowin can't set a top-level parameter, so a small wrapper does.

```sh
cd 1.gowin && gw_sh run-gowin-bonus.tcl && cd ..   # -> 1.gowin/impl/pnr/lab_16_bonus.fs, and its timing report
ENV_PIPE=1 SIMS=verilator bash 2.sim/run-sim.sh   # the bench on the bonus chip
```

### Try it yourself

1. **Find the I2S master in lab 16.** Add `report_timing -setup -mod_ins {u_i2s} -max_paths 3` to `timing.sdc` and rebuild. Is its slack the same as in lab 14? (Gowin then shows only your report: take the line out again.)
2. **The next wall.** The new worst path is the write enable of a voice's 106 bits: one LUT drives them all over a long wire. Decode `v` and `S_KEEP` into a one-hot register a clock earlier (`S_PICK`), and build again. How much Fmax does it buy?
3. **Push the clock.** In `timing_bonus.sdc`, make `-multiply_by 4` a 5: timing now asks for 135 MHz (the PLL still makes 108). Which paths fail, and are they logic or routing?
4. **Where else?** `env_prep` and `env_pick` were already split in two for 108 MHz (see `synth_pkg`). Why can't the compare `dec > sus` simply move into `env_prep`?

### Read more

- [Timing closure](https://en.wikipedia.org/wiki/Timing_closure) and [static timing analysis](https://en.wikipedia.org/wiki/Static_timing_analysis): the ideas, in a page each.
- [Pipelining](https://en.wikipedia.org/wiki/Instruction_pipelining): the same trick in a CPU, as in [lab 6](../06.CPU123).
- Gowin's guides, in the install's `IDE/doc/EN` (also on [gowinsemi.com](https://www.gowinsemi.com/en/support/database/)): SUG940, *Design Timing Constraints* (`report_timing`, the SDC); SUG100, *Software User Guide* (the timing report).

[Next: Sound math, minus lab 1: the filter >](LAB_1---Filter/README.md)<!-- nav -->

-----------
#### End-of-Document
