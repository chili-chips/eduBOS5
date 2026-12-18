[< Prev: 19. Soundblaster](../README.md) · [Back to **Soundblaster**](../README.md) · [Next: Soundblaster lab 2: the host bus, registers, timers >](../LAB_2---HostRegsTimers/README.md)<!-- nav -->

# Soundblaster lab 1: the port, as it is

Someone else's OPL3 on our board, before we change a line of it. [gtaylormb/opl3_fpga](https://github.com/gtaylormb/opl3_fpga) runs on the Tang Nano 20K and plays a test and four bars of a sevdalinka. A C model of the real chip, Nuked-OPL3, listens to the same register writes. The bench compares the two, sample by sample. Every difference is written down: this is the **baseline** that steps 2 to 7 must beat.

<div align="center">
  <img alt="lab_19_1: the 27 MHz oscillator feeds opl3_pll (27 / 9 x 35 = 105 MHz, CLKOUTD3 divides by 3: 35 MHz). vgm_player plays register writes from a ROM into opl3: host_if, control_operators, operator, channels, clk_div. Its L and R are summed to mono, clipped, and sent by lab 14's i2s_master to the MAX98357A. The bench feeds every write to Nuked-OPL3 too and compares each sample" width="100%" src="../0.doc/lab19-port.png">
</div>

## One clock, the chip's own rate

The YMF262 made a sample every 288 clocks of 14.31818 MHz: 49 715.909 Hz. opl3_fpga needs only a clock enable at that rate. So the clock must divide by a whole number into it:

<table>
<tr><th><sub>Clock</sub></th><th><sub>Clocks a sample</sub></th><th><sub>Rate</sub></th><th><sub>Fits?</sub></th></tr>
<tr><td><sub><b>35 MHz</b> (105 / 3)</sub></td><td><sub><b>704</b> = 64 × 11</sub></td><td><sub><b>49 715.909 Hz, exact</b></sub></td><td><sub>✅ also a whole I2S frame: 64 bits of 11 clocks</sub></td></tr>
<tr><td><sub>105 MHz (27 / 9 × 35)</sub></td><td><sub>2112 = 64 × 33</sub></td><td><sub>exact</sub></td><td><sub>❌ opl3_fpga's Fmax is 67 MHz</sub></td></tr>
<tr><td><sub>108 or 54 MHz</sub></td><td><sub>2176 or 1088</sub></td><td><sub>49 632 Hz</sub></td><td><sub>❌ 0.17 % flat</sub></td></tr>
</table>

The PLL makes 105 MHz; its CLKOUTD3 output divides it by 3. The whole design runs on that one clock, the I2S too. The labs' shared `fpga_pll` has no 35 MHz (27 × 35 / 27 needs a divider of 27; the rPLL stops at 9), so this step has its own `opl3_pll`. Step 2 onwards aims at 105 MHz. Upstream ran at 12.727 MHz, 256 clocks a sample, on a Zybo board.

## What we added around it

The rule: copy the RTL as it is, change only what blocks the build.

<table>
<tr><th><sub>Glue</sub></th><th><sub>Why</sub></th></tr>
<tr><td><sub><code>opl3_pkg.sv</code>: <code>CLK_FREQ</code> 35e6, <code>CLK_DIV_COUNT</code> 704 by hand</sub></td><td><sub><code>$ceil(CLK_FREQ / 49.7159e3)</code> gives 705: the rate constant is rounded down</sub></td></tr>
<tr><td><sub><a href="../0.common/afifo.sv"><code>afifo.sv</code></a>: our one-clock FIFO, same name and ports</sub></td><td><sub>upstream's <code>afifo.v</code> is GPL-3.0, so it is not copied. One clock needs no clock crossing</sub></td></tr>
<tr><td><sub><a href="../0.common/opl3_pll.sv"><code>opl3_pll.sv</code></a></sub></td><td><sub>35 MHz from CLKOUTD3</sub></td></tr>
<tr><td><sub><a href="../0.common/vgm_player.sv"><code>vgm_player.sv</code></a>, <a href="../0.common/make_vgm.py"><code>make_vgm.py</code></a></sub></td><td><sub>the CPU's stand-in: register writes from a ROM, with their timing</sub></td></tr>
<tr><td><sub><code>--ignore-assertions</code> for Yosys</sub></td><td><sub>upstream's one SVA <code>assert property</code> stops Yosys's SystemVerilog reader</sub></td></tr>
<tr><td><sub>mono: L + R, clipped</sub></td><td><sub>the MAX98357A has one speaker</sub></td></tr>
</table>

## The test

`make_vgm.py` writes the music: [`opl3-test.vgm`](../0.common/opl3-test.vgm) (play it in any VGM player) and the ROM. 9.5 s, 603 register writes, 11 sections:

<table>
<tr><th><sub>Section</sub></th><th><sub>What it plays</sub></th></tr>
<tr><td><sub>init, waveforms</sub></td><td><sub>the 8 waveforms, one note each</sub></td></tr>
<tr><td><sub>fm-pair, feedback</sub></td><td><sub>a modulator on a carrier; feedback 0 to 7</sub></td></tr>
<tr><td><sub>ksl-ksr, vib-trem</sub></td><td><sub>key scaling; vibrato and tremolo, deep</sub></td></tr>
<tr><td><sub>4op</sub></td><td><sub>channels 0 and 3 as one, the four connections</sub></td></tr>
<tr><td><sub>outputs</sub></td><td><sub>A, B, A + B, C, D, all four</sub></td></tr>
<tr><td><sub>rhythm</sub></td><td><sub>bass drum, snare, tom, cymbal, hi-hat</sub></td></tr>
<tr><td><sub>opl2</sub></td><td><sub>the same note with the OPL3 mode off</sub></td></tr>
<tr><td><sub>sevdalinka</sub></td><td><sub>"Ali djepjen srma jelek", four bars, from Kuhač's collection (public domain)</sub></td></tr>
</table>

## The baseline: opl3_fpga against Nuked-OPL3

The bench compares the left with Nuked's output A, the right with B: a Sound Blaster's two outputs. Nuked's B comes one sample after the RTL's (`LAG_R` −1). [`baseline.txt`](2.sim/baseline.txt) keeps each section's counts; the bench fails when one changes.

<table>
<tr><th><sub>Section</sub></th><th><sub>Samples</sub></th><th><sub>Differ</sub></th><th><sub>Max |d|</sub></th><th><sub>First difference: RTL, Nuked</sub></th><th><sub>Against A + C</sub></th></tr>
<tr><td><sub>init</sub></td><td><sub>1 002</sub></td><td><sub>✅ 0</sub></td><td><sub>0</sub></td><td><sub></sub></td><td><sub>0</sub></td></tr>
<tr><td><sub>waveforms</sub></td><td><sub>63 640</sub></td><td><sub>❌ 748</sub></td><td><sub>717</sub></td><td><sub>1 008 L: 3, 9</sub></td><td><sub>748</sub></td></tr>
<tr><td><sub>fm-pair</sub></td><td><sub>17 896</sub></td><td><sub>❌ 74</sub></td><td><sub>1 723</sub></td><td><sub>64 642 L: 232, 0</sub></td><td><sub>74</sub></td></tr>
<tr><td><sub>feedback</sub></td><td><sub>24 855</sub></td><td><sub>❌ 2 805</sub></td><td><sub>8 137</sub></td><td><sub>82 538 L: −2 396, 1 452</sub></td><td><sub>2 805</sub></td></tr>
<tr><td><sub>ksl-ksr</sub></td><td><sub>7 955</sub></td><td><sub>❌ 140</sub></td><td><sub>577</sub></td><td><sub>107 393 L: −2, −579</sub></td><td><sub>140</sub></td></tr>
<tr><td><sub>vib-trem</sub></td><td><sub>26 847</sub></td><td><sub>❌ 769</sub></td><td><sub>93</sub></td><td><sub>115 349 L: 7, −2</sub></td><td><sub>769</sub></td></tr>
<tr><td><sub>4op</sub></td><td><sub>29 828</sub></td><td><sub>❌ 337</sub></td><td><sub>2 780</sub></td><td><sub>142 195 L: −1, −2</sub></td><td><sub>337</sub></td></tr>
<tr><td><sub>outputs</sub></td><td><sub>19 389</sub></td><td><sub>❌ 12 445</sub></td><td><sub>4 090</sub></td><td><sub>172 023 L: 68, 914</sub></td><td><sub>3 502</sub></td></tr>
<tr><td><sub>rhythm</sub></td><td><sub>35 797</sub></td><td><sub>❌ 31 740</sub></td><td><sub>18 888</sub></td><td><sub>191 414 L: 267, −3</sub></td><td><sub>31 740</sub></td></tr>
<tr><td><sub>opl2</sub></td><td><sub>9 446</sub></td><td><sub>❌ 9 437</sub></td><td><sub>4 335</sub></td><td><sub>227 209 L: 212, 1 917</sub></td><td><sub>9 437</sub></td></tr>
<tr><td><sub>sevdalinka</sub></td><td><sub>235 875</sub></td><td><sub>❌ 139 414</sub></td><td><sub>723</sub></td><td><sub>236 655 L: −225, −22</sub></td><td><sub>139 414</sub></td></tr>
<tr><td><sub><b>all</b></sub></td><td><sub><b>472 530</b></sub></td><td><sub><b>❌ 197 909</b></sub></td><td><sub></sub></td><td><sub></sub></td><td><sub></sub></td></tr>
</table>

The differences, in classes, with a first explanation:

<table>
<tr><th><sub>Class</sub></th><th><sub>Where</sub></th><th><sub>First explanation</sub></th></tr>
<tr><td><sub>the outputs C and D</sub></td><td><sub>outputs: C, D, all four</sub></td><td><sub>opl3_fpga adds them in: L = A + C, R = B + D. A Sound Blaster wires only A and B. Against A + C, these match</sub></td></tr>
<tr><td><sub>OPL2 mode: +6 dB</sub></td><td><sub>opl2: every sample, 2.00 ×</sub></td><td><sub>with the OPL3 mode off, each channel goes to all four outputs. A + C is then 2 × A</sub></td></tr>
<tr><td><sub>the rhythm</sub></td><td><sub>rhythm, up to 18 888</sub></td><td><sub>the noise drums (snare, cymbal, hi-hat) follow another noise sequence; the bass drum differs from its 13th sample (step 6)</sub></td></tr>
<tr><td><sub>strong feedback</sub></td><td><sub>feedback 4 to 7, up to 8 137</sub></td><td><sub>feedback this strong is chaotic: a one-step difference grows into another waveform</sub></td></tr>
<tr><td><sub>a write, a sample apart</sub></td><td><sub>the first sample of a section, a note's first samples</sub></td><td><sub>the RTL takes a register write one sample before or after Nuked (steps 2 and 3)</sub></td></tr>
<tr><td><sub>one sample at an envelope step</sub></td><td><sub>waveforms, fm-pair, ksl-ksr, 4op: one sample in 256, |d| up to about 100</sub></td><td><sub>the envelope steps one sample apart from Nuked's (step 5)</sub></td></tr>
<tr><td><sub>tremolo steps</sub></td><td><sub>vib-trem: about 21 samples in 1000, |d| up to 93</sub></td><td><sub>the same, at each tremolo step (step 5)</sub></td></tr>
<tr><td><sub>sevdalinka</sub></td><td><sub>59 % of the song; |d| up to 723 in the first bar, then 140</sub></td><td><sub>several voices at once: the classes above, summed. To split in steps 3 to 7</sub></td></tr>
</table>

## Planted bugs

<img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a planted bug made the bench fail, as it must.

<table>
<tr><th><sub>Planted bug (<code>RTL=</code> a changed copy, <code>VSAMPLES=66000</code>)</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>one entry of the log-sine table one too high: <code>8'h1: out &lt;= 1732</code> (1731)</sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> "waveforms: 63640 samples, 766 differ, the first at 1008; the baseline: 63640, 748, 1008". The first difference does not move: only the count catches it</sub></td></tr>
<tr><td><sub>multiplier 1 played as 1.5: <code>'h1: multiplier_p1 &lt;= 3</code> (2)</sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> "waveforms: 63640 samples, 52690 differ, the first at 1007; the baseline: 63640, 748, 1008"</sub></td></tr>
</table>

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.39.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-09, 2026-12-17:

<table>
<tr><th><sub>Check</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>Verilator lint of the chip (our files; opl3_fpga as it is, not linted)</sub></td><td><sub>clean</sub></td></tr>
<tr><td><sub><code>tb_lab_19_1</code>, Verilator, all 9.5 s</sub></td><td><sub>✅ 472 530 samples, 603 register writes; every section as the baseline; 472 528 frames at the pins, 0 errors; 115 clipped in the mono sum; <code>lab19_1.wav</code></sub></td></tr>
<tr><td><sub><code>tb_lab_19_1</code>, JanusHDL <code>--strict --xprop merge</code>, the first 1100 samples</sub></td><td><sub>✅ init exact, the first note's 24 differences as Verilator's; 1098 frames at the pins, 0 errors. JanusHDL 0.39 stopped on <code>++i</code> in a <code>for</code> header (<code>leds.sv</code>); 0.40 runs it as is</sub></td></tr>
<tr><td><sub>eduBOS5 <code>run-lint.sh</code>, <code>run-format.sh --check</code>, <code>reuse lint</code></sub></td><td><sub>0 findings (lab 19 is not in their scope yet); clean; compliant</sub></td></tr>
<tr><td><sub>Gowin, timing</sub></td><td><sub>met: 35 MHz, Fmax 61.1 MHz. At 105 MHz: ❌ Fmax 66.7 MHz, 18 logic levels</sub></td></tr>
<tr><td><sub>Gowin, resources</sub></td><td><sub>1931 LUT (333 of them ALU, 57 RAM16), 931 registers (14 of them latches, see below; 9 in the I/O blocks), 6 block RAMs, 1 DSP block, 1 PLL</sub></td></tr>
<tr><td><sub>Apicula, timing; resources</sub></td><td><sub>met: 35 MHz, Fmax 38.3 MHz (seed 1); the critical path is the mix in <code>channels.sv</code>. 3185 LUT4, 616 ALU, 1411 DFF, 82 RAM16SDP4, 5 block RAMs, 1 multiplier 18×18</sub></td></tr>
</table>

**Status:** simulated; board test pending.

**`.ORIG.` files still in use** ([what they are](../README.md#the-steps)): none yet: this part runs upstream's 31 files as is.

## Porting lessons: from Xilinx to Gowin and Apicula

opl3_fpga was written for a Zybo (Xilinx Zynq) and Vivado. Moving it to another vendor took no new logic, but many small fixes. These are the ones we met, each one shown in this lab's files:

<table>
<tr><th><sub>Symptom</sub></th><th><sub>Cause</sub></th><th><sub>Our fix</sub></th></tr>
<tr><td><sub>no 12.727 MHz, and no 35 MHz straight from 27 MHz</sub></td><td><sub>upstream's clock came from a Xilinx MMCM on 125 MHz (<code>opl3_pkg.sv:49</code>). Gowin's rPLL divides its input by 9 at most: 27 × 35 / 27 is out of reach</sub></td><td><sub><code>opl3_pll.sv:35-39</code>: 27 / 9 × 35 = 105 MHz, then CLKOUTD3 ÷ 3 (<code>:53</code>)</sub></td></tr>
<tr><td><sub>the sample rate a step off: 705 clocks, not 704</sub></td><td><sub><code>$ceil(CLK_FREQ / 49.7159e3)</code> (<code>opl3_pkg.sv:65</code>): the rate constant is rounded down. At 12.727 MHz it was harmless</sub></td><td><sub><code>CLK_DIV_COUNT = 704</code> by hand (<code>opl3_pkg.sv:66</code>)</sub></td></tr>
<tr><td><sub><code>afifo</code> missing (<code>host_if.sv:84</code>)</sub></td><td><sub>a third-party asynchronous FIFO, GPL-3.0, between two clocks: the host's and the chip's</sub></td><td><sub><a href="../0.common/afifo.sv"><code>afifo.sv</code></a>: one clock, same ports. Part 2 drops the FIFO</sub></td></tr>
<tr><td><sub>Yosys stops on <code>control_operators.sv:555</code></sub></td><td><sub>an SVA <code>assert property</code> in synthesized code. Vivado skips it; Yosys's SystemVerilog reader (slang) does not</sub></td><td><sub><code>--ignore-assertions</code> (<code>3.apicula/run-apicula.sh:15</code>)</sub></td></tr>
<tr><td><sub>Gowin: 14 latches, two used as clocks</sub></td><td><sub><code>unique case</code> without a <code>default</code> (<code>control_operators.sv:259</code>, <code>:431</code>). Vivado treats <code>unique</code> as a full case; Gowin infers a latch for the missing values (synthesis log, EX2420)</sub></td><td><sub>kept as it is: the parts to come rewrite these blocks. Our rule: every <code>unique case</code> has a <code>default</code></sub></td></tr>
<tr><td><sub>Gowin: 18 warnings EX2478, an initial value dropped</sub></td><td><sub>upstream sets a flop's power-up value where it declares an output port: <code>out = 0</code> (<code>opl3_log_sine_lut.sv:52</code>), <code>env_p3 = SILENCE</code> (<code>envelope_generator.sv:71</code>). Verilator keeps it. Gowin drops it in SystemVerilog mode: the flop starts at 0, so the envelope starts loud, not silent (synthesis log)</sub></td><td><sub>our blocks set no initial values; a reset where the value matters. Part 4's <code>opl3_wave</code> takes the place of both tables (<code>opl3_wave.sv:151</code>); our copies of <code>channels.ORIG.sv</code> and <code>control_operators.ORIG.sv</code> lose theirs</sub></td></tr>
<tr><td><sub>the timing constraint matches no pin</sub></td><td><sub>Gowin's synthesis renames the rPLL <code>u_pll</code> to <code>u_pll_s1</code></sub></td><td><sub>the SDC names <code>u_pll/u_pll_s1/CLKOUTD3</code> (<code>1.gowin/constraints/timing.sdc:14</code>)</sub></td></tr>
<tr><td><sub>Apicula ignores the generated clock</sub></td><td><sub>nextpnr's SDC takes <code>create_clock</code> only (<code>run-apicula.sh:14</code>)</sub></td><td><sub>the build script finds the PLL's output clocks itself (<code>6.build/top_build.Apicula/run-apicula.sh:92</code>, <code>pll-clocks.py</code>)</sub></td></tr>
<tr><td><sub>the whole chip silent in simulation</sub></td><td><sub>our rPLL model tied CLKOUTD3 to 0: no lab had used it before</sub></td><td><sub>CLKOUT / 3 in <a href="../../../5.sim/0.models/gowin_prims.sv"><code>gowin_prims.sv</code></a> (commit 5a283e3)</sub></td></tr>
<tr><td><sub>the I2S pins 54, 55, 56 refuse to be outputs</sub></td><td><sub>on the GW2AR they are SSPI pins, for loading the FPGA</sub></td><td><sub><code>-use_sspi_as_gpio 1</code> (<code>1.gowin/run-gowin.tcl:31</code>)</sub></td></tr>
<tr><td><sub>JanusHDL 0.39 stopped on <code>leds.sv:56</code></sub></td><td><sub><code>++i</code> in a <code>for</code> header: legal SystemVerilog (<a href="https://github.com/chili-chips/eduBOS5/issues/30">#30</a>)</sub></td><td><sub>fixed in JanusHDL 0.40; part 2 drops <code>leds.sv</code> anyway</sub></td></tr>
<tr><td><sub>the same RTL, other numbers: Gowin 6 block RAMs, Apicula 5</sub></td><td><sub>the phase accumulator, 64 × 20 bits (<code>phase_generator.sv:157</code>, its RAM at <code>mem_simple_dual_port.sv:61</code>): Gowin maps it to a block RAM, Yosys to 20 RAM16SDP4. The other block RAMs map alike. Each tool also times its own placement</sub></td><td><sub>measure both. Gowin: 6 block RAMs, 57 RAM16, 61.1 MHz; Apicula: 5, 82, 38.3 MHz (Results, above). From part 3 on, one rule: up to 64 words deep, LUT RAM, asked for in both tools' words (<code>opl3_phase.sv:147</code>); parts 3 and 4 then match</sub></td></tr>
<tr><td><sub>Gowin: a 64-word RAM built from 704 flops, no RAM16</sub></td><td><sub>the RAM is an array of packed structs (part 5's <code>eg_slot_t</code>). Gowin infers RAM only from an array of plain vectors; Yosys maps either</sub></td><td><sub>a vector array, cast on read (<code>opl3_env.sv:185</code>): 12 RAM16, 171 flops. Lab 14's FIFO had the same flaw since lab 14 (<code>i2s_master.sv:64</code>), found by <code>check-gowin-ram.py</code></sub></td></tr>
</table>

## What we would report upstream

- Gowin infers 14 latches in `control_operators.sv` (lines 259 and 431): two `case` statements without a `default`. It also takes two of them for clocks.
- The SVA `assert property` (line 555) is not in a `` `ifndef SYNTHESIS ``: Yosys stops on it.
- `afifo.v` is GPL-3.0 inside an LGPL-3.0 core.
- `$ceil(CLK_FREQ/49.7159e3)` is one too many at 35 MHz.
- The operator sweep in `control_operators.sv` (line 434) has no reset. A sweep that starts just before a reset runs on and makes one stray sample after it: found by part 4's bench, fixed there.
- `calc_envelope_shift.sv` (lines 66-71): `EG_INC_STEP` is a packed `[3:0][3:0]`, listed from index 3 down, so `EG_INC_STEP[rate_lo][eg_timer_lo]` reads Nuked's `eg_incstep` with both indices reversed. Fast rates (rate 48 up) step at the wrong samples. Fix: `{4'b0111, 4'b0101, 4'b0001, 4'b0000}`. Found by part 5's bench.
- `tremolo.sv` (lines 62-73) steps a sample early (it counts at operator 0, Nuked at the sample's end) and takes a new DAM at once, where Nuked waits for the sample's end. With the table above, 350 428 of 1 440 000 envelope outputs are wrong in part 5's bench; the tremolo alone, 14 621. Carlos's fork has both.

## Listen

Three WAVs of the whole test tune, stereo, 49 716 Hz: [the RTL](https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_1-rtl.wav), [Nuked-OPL3](https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_1-nuked.wav), and [the difference × 256](https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_1-diff.wav), silent where the two are bit-exact. Listen for the OPL2 section at 4.6 s: 6 dB louder than Nuked. The difference is loud almost everywhere: the drums, the mix, the envelope. On the board: `openFPGALoader -b tangnano20k 1.gowin/impl/pnr/lab_19_1.fs`.

## Try it yourself

1. Listen to `2.sim/output/lab19_1.wav`. Can you hear the +6 dB of the OPL2 section?
2. Plant a bug of your own in a copy of an opl3_fpga file and run `RTL=<your copy> VSAMPLES=66000 bash 2.sim/run-sim.sh`. Which section catches it?

## Build and run

Simulation (WSL or Linux; [Verilator](https://verilator.org) 5, `g++`, Python 3):

```sh
bash 2.sim/run-sim.sh                 # lint, then all 9.5 s in Verilator (6 min); output in 2.sim/output
SIMS=janushdl bash 2.sim/run-sim.sh   # JanusHDL, the first 1100 samples
TRACE=1 bash 2.sim/run-sim.sh         # also lab19_1.csv: every sample of both
BASELINE= bash 2.sim/run-sim.sh       # a new baseline, in output/lab19_1.baseline
aplay 2.sim/output/lab19_1.wav        # listen
```

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                   # -> impl/pnr/lab_19_1.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_19_1.fs    # or the Gowin Programmer

bash 3.apicula/run-apicula.sh                         # -> 3.apicula/build/lab_19_1.fs
```

[Next: Soundblaster lab 2: the host bus, registers, timers >](../LAB_2---HostRegsTimers/README.md)<!-- nav -->

-----------
#### End-of-Document
