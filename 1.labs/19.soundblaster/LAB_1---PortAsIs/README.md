[< Prev: 19. Soundblaster](../README.md) · [Back to **Soundblaster**](../README.md) · [Next: 20. Videosprites >](../../20.videosprites/README.md)<!-- nav -->

# Soundblaster lab 1: the port, as it is

Someone else's OPL3 on our board, before we change a line of it. [gtaylormb/opl3_fpga](https://github.com/gtaylormb/opl3_fpga) runs on the Tang Nano 20K and plays a test and four bars of a sevdalinka. A C model of the real chip, Nuked-OPL3, listens to the same register writes. The bench compares the two, sample by sample. Every difference is written down: this is the **baseline** that steps 2 to 7 must beat.

<div align="center">
  <img alt="lab_19_1: the 27 MHz oscillator feeds opl3_pll (27 / 9 x 35 = 105 MHz, CLKOUTD3 divides by 3: 35 MHz). vgm_player plays register writes from a ROM into opl3: host_if, control_operators, operator, channels, clk_div. Its L and R are summed to mono, clipped, and sent by lab 14's i2s_master to the MAX98357A. The bench feeds every write to Nuked-OPL3 too and compares each sample" width="100%" src="../0.doc/lab19-port.png">
</div>

## One clock, the chip's own rate

The YMF262 made a sample every 288 clocks of 14.31818 MHz: 49 715.909 Hz. opl3_fpga needs only a clock enable at that rate. So the clock must divide by a whole number into it:

| Clock | Clocks a sample | Rate | Fits? |
|---|---|---|---|
| **35 MHz** (105 / 3) | **704** = 64 × 11 | **49 715.909 Hz, exact** | ✅ also a whole I2S frame: 64 bits of 11 clocks |
| 105 MHz (27 / 9 × 35) | 2112 = 64 × 33 | exact | ❌ opl3_fpga's Fmax is 67 MHz |
| 108 or 54 MHz | 2176 or 1088 | 49 632 Hz | ❌ 0.17 % flat |

The PLL makes 105 MHz; its CLKOUTD3 output divides it by 3. The whole design runs on that one clock, the I2S too. Upstream ran at 12.727 MHz, 256 clocks a sample, on a Zybo board.

## What we added around it

The rule: copy the RTL as it is, change only what blocks the build.

| Glue | Why |
|---|---|
| `opl3_pkg.sv`: `CLK_FREQ` 35e6, `CLK_DIV_COUNT` 704 by hand | `$ceil(CLK_FREQ / 49.7159e3)` gives 705: the rate constant is rounded down |
| [`afifo.sv`](../0.common/afifo.sv): our one-clock FIFO, same name and ports | upstream's `afifo.v` is GPL-3.0, so it is not copied. One clock needs no clock crossing |
| [`opl3_pll.sv`](../0.common/opl3_pll.sv) | 35 MHz from CLKOUTD3 |
| [`vgm_player.sv`](../0.common/vgm_player.sv), [`make_vgm.py`](../0.common/make_vgm.py) | the CPU's stand-in: register writes from a ROM, with their timing |
| `--ignore-assertions` for Yosys | upstream's one SVA `assert property` stops Yosys's SystemVerilog reader |
| mono: L + R, clipped | the MAX98357A has one speaker |

## The test

`make_vgm.py` writes the music: [`opl3-test.vgm`](../0.common/opl3-test.vgm) (play it in any VGM player) and the ROM. 9.5 s, 603 register writes, 11 sections:

| Section | What it plays |
|---|---|
| init, waveforms | the 8 waveforms, one note each |
| fm-pair, feedback | a modulator on a carrier; feedback 0 to 7 |
| ksl-ksr, vib-trem | key scaling; vibrato and tremolo, deep |
| 4op | channels 0 and 3 as one, the four connections |
| outputs | A, B, A + B, C, D, all four |
| rhythm | bass drum, snare, tom, cymbal, hi-hat |
| opl2 | the same note with the OPL3 mode off |
| sevdalinka | "Ali djepjen srma jelek", four bars, from Kuhač's collection (public domain) |

## The baseline: opl3_fpga against Nuked-OPL3

The bench compares the left with Nuked's output A, the right with B: a Sound Blaster's two outputs. Nuked's B comes one sample after the RTL's (`LAG_R` −1). [`baseline.txt`](2.sim/baseline.txt) keeps each section's counts; the bench fails when one changes.

| Section | Samples | Differ | Max \|d\| | First difference: RTL, Nuked | Against A + C |
|---|---|---|---|---|---|
| init | 1 002 | ✅ 0 | 0 | | 0 |
| waveforms | 63 640 | ❌ 748 | 717 | 1 008 L: 3, 9 | 748 |
| fm-pair | 17 896 | ❌ 74 | 1 723 | 64 642 L: 232, 0 | 74 |
| feedback | 24 855 | ❌ 2 805 | 8 137 | 82 538 L: −2 396, 1 452 | 2 805 |
| ksl-ksr | 7 955 | ❌ 140 | 577 | 107 393 L: −2, −579 | 140 |
| vib-trem | 26 847 | ❌ 769 | 93 | 115 349 L: 7, −2 | 769 |
| 4op | 29 828 | ❌ 337 | 2 780 | 142 195 L: −1, −2 | 337 |
| outputs | 19 389 | ❌ 12 445 | 4 090 | 172 023 L: 68, 914 | 3 502 |
| rhythm | 35 797 | ❌ 31 740 | 18 888 | 191 414 L: 267, −3 | 31 740 |
| opl2 | 9 446 | ❌ 9 437 | 4 335 | 227 209 L: 212, 1 917 | 9 437 |
| sevdalinka | 235 875 | ❌ 139 414 | 723 | 236 655 L: −225, −22 | 139 414 |
| **all** | **472 530** | **❌ 197 909** | | | |

The differences, in classes, with a first explanation:

| Class | Where | First explanation |
|---|---|---|
| the outputs C and D | outputs: C, D, all four | opl3_fpga adds them in: L = A + C, R = B + D. A Sound Blaster wires only A and B. Against A + C, these match |
| OPL2 mode: +6 dB | opl2: every sample, 2.00 × | with the OPL3 mode off, each channel goes to all four outputs. A + C is then 2 × A |
| the rhythm | rhythm, up to 18 888 | the noise drums (snare, cymbal, hi-hat) follow another noise sequence; the bass drum differs from its 13th sample (step 6) |
| strong feedback | feedback 4 to 7, up to 8 137 | feedback this strong is chaotic: a one-step difference grows into another waveform |
| a write, a sample apart | the first sample of a section, a note's first samples | the RTL takes a register write one sample before or after Nuked (steps 2 and 3) |
| one sample at an envelope step | waveforms, fm-pair, ksl-ksr, 4op: one sample in 256, \|d\| up to about 100 | the envelope steps one sample apart from Nuked's (step 5) |
| tremolo steps | vib-trem: about 21 samples in 1000, \|d\| up to 93 | the same, at each tremolo step (step 5) |
| sevdalinka | 59 % of the song; \|d\| up to 723 in the first bar, then 140 | several voices at once: the classes above, summed. To split in steps 3 to 7 |

## Planted bugs

<img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a planted bug made the bench fail, as it must.

PLANTED_TABLE

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.39.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-09, 2026-12-17:

| Check | Result |
|---|---|
| Verilator lint of the chip (our files; opl3_fpga as it is, not linted) | clean |
| `tb_lab_19_1`, Verilator, all 9.5 s | CONFIRM_LINE |
| `tb_lab_19_1`, JanusHDL, the first 600 samples | JH_LINE |
| eduBOS5 `run-lint.sh`, `run-format.sh --check`, `reuse lint` | 0 findings (lab 19 is not in their scope yet); clean; compliant |
| Gowin, timing | met: 35 MHz, Fmax 61.1 MHz. At 105 MHz: ❌ Fmax 66.7 MHz, 18 logic levels |
| Gowin, resources | 1931 LUT (333 of them ALU, 57 RAM16), 931 registers (14 of them latches, see below; 9 in the I/O blocks), 6 block RAMs, 1 DSP block, 1 PLL |
| Apicula, timing; resources | met: 35 MHz, Fmax 38.3 MHz (seed 1); the critical path is the mix in `channels.sv`. 3185 LUT4, 616 ALU, 1411 DFF, 82 RAM16SDP4, 5 block RAMs, 1 multiplier 18×18 |

**Status:** simulated; board test pending.

## What we would report upstream

- Gowin infers 14 latches in `control_operators.sv` (lines 259 and 431): two `case` statements without a `default`. It also takes two of them for clocks.
- The SVA `assert property` (line 555) is not in a `` `ifndef SYNTHESIS ``: Yosys stops on it.
- `afifo.v` is GPL-3.0 inside an LGPL-3.0 core.
- `$ceil(CLK_FREQ/49.7159e3)` is one too many at 35 MHz.

## Try it yourself

1. Listen to `2.sim/output/lab19_1.wav`. Can you hear the +6 dB of the OPL2 section?
2. Plant a bug of your own in a copy of an opl3_fpga file and run `RTL=<your copy> VSAMPLES=66000 bash run-sim.sh`. Which section catches it?

## Build and run

Simulation (WSL or Linux; [Verilator](https://verilator.org) 5, `g++`, Python 3):

```sh
bash 2.sim/run-sim.sh                 # lint, then all 9.5 s in Verilator (6 min); output in 2.sim/output
SIMS=janushdl bash 2.sim/run-sim.sh   # JanusHDL, the first 600 samples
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

[Next: 20. Videosprites >](../../20.videosprites/README.md)<!-- nav -->

-----------
#### End-of-Document
