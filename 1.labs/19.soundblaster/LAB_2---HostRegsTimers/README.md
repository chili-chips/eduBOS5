[< Prev: Soundblaster lab 1: the port, as it is](../LAB_1---PortAsIs/README.md) · [Back to **Soundblaster**](../README.md) · [Next: Soundblaster lab 3: the phase generator, vibrato >](../LAB_3---PhaseGen/README.md)<!-- nav -->

# Soundblaster lab 2: the host bus, registers, timers

The first block we rebuild is the door into the chip: how the CPU writes the OPL3's registers, where those registers live, and the two timers that games used to find the card. Small blocks, but every later step reads them. We also fix the first difference the golden model found, and set up the counter that lets the whole chip move to 105 MHz.

<div align="center">
  <img alt="lab_19_2. The host (vgm_player now, the CPU in part 8) drives cs_n, wr_n, A1 A0 and D into opl3_host_if: A0 = 0 writes the register's number, A1 the bank; A0 = 1 the data, as reg_wr. Upstream's 64-word FIFO is gone. opl3_regs decodes once: glb (timers 02, 03, 04; NTS 08; BD; 104; 105) and ch_out, the C0..C8 outputs and CNT of 18 channels, A and B only in OPL2 mode; 04 bit 7 clears the timer flags. opl3_timers: timer 1 steps every 4 samples, timer 2 every 16; the status goes back to the bus, irq_n out. Upstream's control_operators, operator and channels take glb, ch_out and reg_wr. opl3_strobes, one counter: sample_en, and 36 slots of 19 clocks plus 20 idle in a sample of 704 clocks (2112 = 36 x 58 + 24 at 105 MHz)" width="100%" src="../0.doc/lab19-host.png">
</div>

## The host bus: two steps a write

The YMF262 has only two address lines and eight data lines, yet about 500 registers. So a write takes two bus cycles:

<table>
<tr><th><sub>Cycle</sub></th><th><sub>A1</sub></th><th><sub>A0</sub></th><th><sub>D7..0</sub></th></tr>
<tr><td><sub>1. which register</sub></td><td><sub>the bank: 0 or 1</sub></td><td><sub>0</sub></td><td><sub>the register's number</sub></td></tr>
<tr><td><sub>2. the value</sub></td><td><sub>the bank</sub></td><td><sub>1</sub></td><td><sub>the data</sub></td></tr>
</table>

The number stays latched: a second data cycle writes the same register again. A read at address 0 returns the status register.

**Upstream** sampled the bus on the host's clock, then crossed into the chip's clock through a 64-word asynchronous FIFO. **Ours** has one clock, so the crossing goes: a write is in the register file two clocks after its data cycle starts. On Gowin, 49 flops, 67 LUTs and 12 RAM16 become 19 flops and 3 LUTs.

## The register file

Two banks of up to 256 registers. Bank 1 repeats bank 0's operator and channel registers for channels 9 to 17, plus two of its own:

<table>
<tr><th><sub>Register</sub></th><th><sub>What it holds</sub></th><th><sub>Where in part 2</sub></th></tr>
<tr><td><sub>02, 03, 04</sub></td><td><sub>timer presets; start, mask, IRQ reset</sub></td><td><sub><code>opl3_regs</code></sub></td></tr>
<tr><td><sub>08</sub></td><td><sub>NTS, the keyboard split</sub></td><td><sub><code>opl3_regs</code></sub></td></tr>
<tr><td><sub>BD</sub></td><td><sub>tremolo and vibrato depth, rhythm mode, five drums</sub></td><td><sub><code>opl3_regs</code></sub></td></tr>
<tr><td><sub>104, 105</sub></td><td><sub>which channels pair into 4-op; NEW, the OPL3 mode</sub></td><td><sub><code>opl3_regs</code></sub></td></tr>
<tr><td><sub>C0..C8</sub></td><td><sub>outputs A, B, C, D, the connection CNT; FB</sub></td><td><sub><code>opl3_regs</code>; FB: step 6</sub></td></tr>
<tr><td><sub>20..95</sub></td><td><sub>per operator: AM VIB EGT KSR MULT, KSL TL, AR DR, SL RR</sub></td><td><sub><code>control_operators</code>: steps 3 and 5</sub></td></tr>
<tr><td><sub>A0..B8</sub></td><td><sub>per channel: F-number, block, key-on</sub></td><td><sub><code>control_operators</code>: step 3</sub></td></tr>
<tr><td><sub>E0..F5</sub></td><td><sub>per operator: waveform</sub></td><td><sub><code>control_operators</code>: step 4</sub></td></tr>
</table>

The operator registers have holes: 18 operators sit at offsets 0-5, 8-D and 10-15.

Upstream decoded the chip-wide registers in four places. `opl3_regs` decodes them once, into typed structs: `glb.timer.t1`, `glb.bd.ryt`, `ch_out[bank][ch].cha`. A write's data is a union, `reg_data_t`: one view per register, so `d.tctrl.irq_rst` reads 04 bit 7. Register numbers are an enum, `reg_e`. All of them live in [`opl3_regs_pkg.sv`](../../../2.rtl/1.lib/audio/opl3.CHILI/opl3_regs_pkg.sv).

Two fixes, both as the real chip and Nuked-OPL3 do:
- **C0..C8 in OPL2 mode** (NEW = 0): a channel goes to A and B, whatever bits 7..4 say. Upstream sent each channel to all four outputs and added C into the left: **6 dB too loud**. Now the mode at the write decides what the register keeps; the mix just reads it.
- **04 with bit 7 set** clears the timer flags and changes nothing else. Upstream also took the start and mask bits from that write.

One more, as the real chip, ymfm and DOSBox do (Nuked-OPL3 does not):
- **Bank 1 in OPL2 mode** (NEW = 0): `opl3_host_if` drops A1, so the write lands in bank 0. Only 105 itself still reaches bank 1.

## Timers and the IRQ

Two 8-bit timers count up from their presets. Past ff each loads its preset again and raises its flag, unless masked. The flags show in the status register and pull `irq_n` low.

<table>
<tr><th><sub>Timer</sub></th><th><sub>One step</sub></th><th><sub>Overflow after</sub></th></tr>
<tr><td><sub>1</sub></td><td><sub>4 samples: 80.5 µs</sub></td><td><sub>(256 − preset) × 80.5 µs</sub></td></tr>
<tr><td><sub>2</sub></td><td><sub>16 samples: 321.8 µs</sub></td><td><sub>(256 − preset) × 321.8 µs</sub></td></tr>
</table>

The real chip makes its steps from the sample clock, and so do we: two small prescalers on the sample strobe. Upstream counted 2800 and 11 200 clocks of 35 MHz, and shipped with the timers off to save area.

**Why games cared:** a 1990s game found a Sound Blaster by starting timer 1 and reading the status 80 µs later. Upstream also counts the host's reads to fake that overflow on fast PCs (`trick_sw_detection`). We dropped the trick: eduSOC's CPU waits on the real timer.

Nuked-OPL3 has no timers, so a second bench, `tb_opl3_host`, checks them against the datasheet: 16 samples to the flag from preset fc, the IRQ, the reset, the mask.

## One counter for the whole chip

`opl3_strobes` replaces upstream's `clk_div`. One counter makes the sample strobe and, inside each sample, 36 operator slots:

<table>
<tr><th><sub>Clock</sub></th><th><sub>A sample</sub></th><th><sub>A slot</sub></th><th><sub>Spare</sub></th></tr>
<tr><td><sub>35 MHz, now</sub></td><td><sub>704 clocks</sub></td><td><sub>19 clocks</sub></td><td><sub>20</sub></td></tr>
<tr><td><sub>105 MHz, an option</sub></td><td><sub>2112 clocks</sub></td><td><sub>58 clocks</sub></td><td><sub>24</sub></td></tr>
</table>

Upstream's operator is a deep pipeline that takes a new slot every 2 clocks. With 58 clocks a slot, one adder could serve many clocks instead. Step 7 keeps the 2 clocks: the operator's FM input is the slot 3 before, 6 clocks earlier ([part 7](../LAB_7---Mix/README.md)). The slot strobe is unused in this step; the timers and the sweep take the sample strobe.

## Against Nuked-OPL3

The same music, the same bench as step 1. Writes still land between two sample sweeps, in the RTL and in Nuked alike: the FIFO's few clocks did not move them. The counts:

<table>
<tr><th><sub>Section</sub></th><th><sub>Part 1: differ</sub></th><th><sub>Part 2: differ</sub></th><th><sub>Why</sub></th></tr>
<tr><td><sub>opl2</sub></td><td><sub>9 437 of 9 446, every one 2.00 ×</sub></td><td><sub>6 825</sub></td><td><sub>✅ the level matches: no 6 dB. Left: one sample at an envelope step, 2 % (step 5). Right: the RTL's right equals its left, but from the outputs section on, Nuked's own B is no longer its A a sample earlier (6 763 of these samples), while the rhythm section's drums ring out. The 2× hid this. To explain with the mix, step 7</sub></td></tr>
<tr><td><sub>the other ten</sub></td><td><sub>188 472</sub></td><td><sub>188 472</sub></td><td><sub>the same counts and first differences: none of them lives in these blocks</sub></td></tr>
<tr><td><sub><b>all</b></sub></td><td><sub><b>197 909</b></sub></td><td><sub><b>195 297</b></sub></td><td><sub></sub></td></tr>
</table>

The class "a write, a sample apart" stays: it comes from where a key-on lands in the operator's sweep (steps 3 and 5), not from the bus. [`baseline.txt`](2.sim/baseline.txt) holds the new counts.

## Planted bugs

<img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a planted bug made the bench fail.

<table>
<tr><th><sub>Planted bug (<code>RTL=</code> a changed copy)</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>timer 1 steps every 3 samples: <code>T1_SAMPLES - 2</code> in <code>opl3_timers.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_opl3_host</code>: "timer 1, preset fc: a flag after 12 samples, want 16". <code>tb_lab_19_2</code> passes: Nuked-OPL3 has no timers, so only the second bench can see it</sub></td></tr>
<tr><td><sub>BD's bits 7 and 6 swapped in <code>opl3_regs.sv</code>: tremolo depth and vibrato depth trade places</sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> "sevdalinka: 235875 samples, 234359 differ, the first at 236655; the baseline: 235875, 139414, 236655". The vib-trem section does not see it: it sets both bits. The song sets only the vibrato's</sub></td></tr>
</table>

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-09:

<table>
<tr><th><sub>Check</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>Verilator lint (<code>-Wall</code>): our blocks and the chip's top; upstream's, and its two changed files, not linted</sub></td><td><sub>clean</sub></td></tr>
<tr><td><sub><code>tb_opl3_host</code>, Verilator</sub></td><td><sub>✅ 165 checks: the time base at 704 and 2112 clocks, both timers, IRQ reset, mask, C0 in both modes, bank 1 in OPL2 mode, reads</sub></td></tr>
<tr><td><sub><code>tb_lab_19_2</code>, Verilator, all 9.5 s</sub></td><td><sub>✅ 472 530 samples, 603 register writes; every section as <code>baseline.txt</code>; 472 528 frames at the pins, 0 errors; <code>lab19_2.wav</code></sub></td></tr>
<tr><td><sub><code>reuse lint</code></sub></td><td><sub>compliant. eduBOS5's <code>run-lint.sh</code> and <code>run-format.sh</code> cover parts 2 to 7, 8 and 10 (part 7's Results)</sub></td></tr>
<tr><td><sub>Gowin, timing</sub></td><td><sub>met: 35 MHz, Fmax 56.7 MHz (part 1: 61.1)</sub></td></tr>
<tr><td><sub>Gowin, our blocks at 105 MHz</sub></td><td><sub>✅ <code>opl3_regs</code> 130 MHz, <code>opl3_host_if</code> 247 MHz, <code>opl3_strobes</code> 400 MHz, <code>opl3_timers</code> 288 MHz (worst paths, from <code>report_timing</code>)</sub></td></tr>
<tr><td><sub>Gowin, resources</sub></td><td><sub>2078 logic, 316 of them ALU, 81 RAM16 (part 1: 1931, 333, 57); 806 registers (931), no latches; 5 block RAMs, 1 DSP block (with part 4's shared fixes: no initial values, no latches, small memories in LUT RAM)</sub></td></tr>
<tr><td><sub>Apicula, timing; resources</sub></td><td><sub>met: 35 MHz, Fmax 41.7 MHz (part 1: 38.3, seed 1). 3281 LUT4 (3185), 644 ALU (616), 1551 DFF (1411), 94 RAM16SDP4 (82), 4 block RAMs, 1 multiplier 18×18. Gowin has one block RAM more: upstream's phase accumulators, still in this part</sub></td></tr>
</table>

The timers cost nothing in this build: nothing reads the status yet, so synthesis drops them. Wired to a pin they take 29 flops and 55 LUTs. They join for good in step 8, when the CPU reads them.

**Status:** simulated; board test pending.

**Upstream's changed files in use** ([what they are](../README.md#the-steps)): `control_operators.sv`, `channels.sv` (in `0.common/opl3/`), `operator.sv` (in `1.gowin/src/`: `srst_n` in).

## Listen

Three videos of the whole test tune, stereo, 49 716 Hz. The RTL:

https://github.com/user-attachments/assets/8cb23372-8cbc-4e77-b6be-493ee562b038

Nuked-OPL3, the golden model:

https://github.com/user-attachments/assets/781024a5-aa5e-4556-b7e0-58c411cad3c4

The difference × 256, silent where the two are bit-exact:

https://github.com/user-attachments/assets/7cd77cef-788c-4c6f-a6cc-b433771cf677

The OPL2 section at 4.6 s now plays at Nuked's level. The rest of the difference is as in part 1. On the board: `openFPGALoader -b tangnano20k 1.gowin/impl/pnr/lab_19_2.fs`.

## Try it yourself

1. Write 04 = 21 after preset ff: timer 1 runs, timer 2 is masked. How long until `irq_n` falls? Add it to `tb_opl3_host`.
2. Comment out the OPL2 rule in `opl3_regs.sv` (keep bits 7..4 in both modes) and run the whole music. Why does the bench not notice? Look at what the test writes to C0 in its `opl2` section.

## Build and run

Simulation (WSL or Linux; [Verilator](https://verilator.org) 5, `g++`, Python 3):

```sh
bash 2.sim/run-sim.sh                 # lint, tb_opl3_host, then all 9.5 s in Verilator (6 min)
SIMS=janushdl bash 2.sim/run-sim.sh   # JanusHDL, the first 1100 samples
TRACE=1 bash 2.sim/run-sim.sh         # also lab19_2.csv: every sample of both
RTL=<a changed copy> VSAMPLES=66000 bash 2.sim/run-sim.sh  # plant a bug
```

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                   # -> impl/pnr/lab_19_2.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_19_2.fs
cd ..

bash 3.apicula/run-apicula.sh                         # -> 3.apicula/build/lab_19_2.fs
```

**Licenses:** the blocks in [`0.common/opl3/`](../0.common/opl3) and the chip's top [`1.gowin/src/opl3.sv`](1.gowin/src/opl3.sv) derive from opl3_fpga: LGPL-3.0-or-later. `channels.sv` and `control_operators.sv` there, and `1.gowin/src/operator.sv`, are upstream's with a few lines changed, each marked in its header. The board's top, benches and scripts: BSD-3-Clause.

[Next: Soundblaster lab 3: the phase generator, vibrato >](../LAB_3---PhaseGen/README.md)<!-- nav -->

-----------
#### End-of-Document
