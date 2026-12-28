[< Prev: Soundbeeps lab 1: DDS, oscillators and waves](../LAB_1---DDS/README.md) · [Back to **Soundbeeps**](../README.md) · [Next: Soundbeeps lab 3: a better sine table >](../LAB_3---BetterTable/README.md)<!-- nav -->

# Soundbeeps lab 2: sine-wave generators

A sine with no harmonics, two ways: look it up, or compute it.

There are two ways to a sine: **look it up** in a memory, or **compute it**.

**A table:** [`sine_rom`](../../../2.rtl/1.lib/synth/sine_rom.sv) holds a quarter period, 256 entries of 15 bits; the other three quarters are the same numbers mirrored and negated. The phase's top 10 bits pick the entry: bit 9 the sign, bit 8 the mirror, bits 7 to 0 the address. The table sits in one block RAM; its script, [`sine_rom.py`](../../../2.rtl/1.lib/synth/sine_rom.py), writes it.

**How a table answers in 2 clocks.** A table is not searched. The phase's bits *are* the address: the block RAM's decoder turns 8 address bits into one of 256 row selects at once, and that row's 15 bits come out. A table of 256 entries or of 16 384 answers in the same one read; software is the same, where `sine[i]` is one load, not a loop. Clock 1 is that read, clock 2 the sign. What a bigger table costs is memory, not time.

<div align="center">
  <img alt="Look it up: 256 entries, a whole sine. The phase's top 10 bits: bit 9 the sign, bit 8 the mirror, bits 7 to 0 the address a. Bit 8 inverts a (8 inverters); a decoder turns the 8 bits into one of 256 row selects, and that row of the block RAM is read (clock 1); bit 9 negates it (clock 2). The turn, quarter by quarter: bits 00 the table as it is, 01 read backwards, 10 negated, 11 both. 256 entries of 15 bits give 1024 points a turn" width="100%" src="../0.doc/lab15-quarter.png">
</div>

**A sample, not a wave.** In this lab "a sine" always means one sine sample: one 16-bit value, the sine of one phase. The table does not hold a wave that is played out entry by entry. Its 256 entries, mirrored and negated, give **1024 points a period**, and the phase's top 10 bits pick one of them for each sample. How many samples a period a voice plays depends on its note: 24 107 / 440 = 54.8 for A4. So each sample jumps about 19 of the 1024 points, and lands on different points from one period to the next. The step between points is the table's error: up to 101 where the sine is steepest. `sine_interp` and CORDIC read 20 bits of the phase: 2<sup>20</sup> positions a period.

**CORDIC, pipelined:** [`cordic_sine`](../../../2.rtl/1.lib/synth/cordic_sine.sv) starts with a vector (X0, 0) and turns it toward the angle in 16 steps. Step i turns by ±atan(2<sup>−i</sup>): 45°, 26.6°, 14.0° and so on, up or down by the angle still left. A turn by atan(2<sup>−i</sup>) is a shift and an add:

```systemverilog
if (z[i] >= 0) begin  // turn up
  x[i+1] <= x[i] - (y[i] >>> i);
  y[i+1] <= y[i] + (x[i] >>> i);
  z[i+1] <= z[i] - cordic_atan(i);
end
```

Each turn also stretches the vector a little; X0 = 1 / 1.6468 pays for all 16 in advance. After the last, y is the sine. One stage a step: 16 stages, a new sine sample every clock, 18 clocks late. No table, no multiplier, one more bit of accuracy a step.

<div align="center">
  <img alt="Compute it: CORDIC turns a vector 16 times, one stage each. The vector starts at (X0, 0) and turns by plus or minus atan(2^-i) toward 60 degrees; after 16 turns its y is the sine, 0.866. Stage i: x and y each shifted by i, which is only wiring, cross over into the other's adder; z's sign picks add or subtract in all three adders. 16 stages in a row, 45, 26.6, 14.0, 7.1 degrees and smaller, after a fold stage and before a rounding stage: 18 clocks from a phase to its sine, and a new sine every clock, 18 phases in flight" width="100%" src="../0.doc/lab15-pipeline.png">
</div>

Both work. S1 lets you hear both, and to the ear they are the same. Each was the first idea that worked; Labs 3 and 4 show what each costs, and how to do better.

## Build and run

This step's chip has the pipelined CORDIC: [`lab_15_2`](1.gowin/src/lab_15_2.sv) (`CORDIC_PIPELINED`, `ROTATE` 0). S1's first two waveforms are the two sines: the table, then CORDIC.

```sh
cd 1.gowin && gw_sh ../../1.gowin/run-gowin.tcl   # -> impl/pnr/lab_15_2.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_15_2.fs

bash 3.apicula/run-apicula.sh                     # open tools: -> 3.apicula/build/lab_15_2.fs
```

Gowin: timing met, Fmax 134.7 MHz; 2531 logic (1487 LUT, 1044 ALU: the 16 stages' adders), 2568 registers, 1 block RAM, 2 DSP blocks. Apicula misses 108 MHz at seeds 1 to 5 (105.6 to 107.6 MHz; the script takes 3, the closest): each worst path starts at the reset, which nextpnr times as data ([nextpnr#1864](https://github.com/YosysHQ/nextpnr/issues/1864)); 4456 LUT4, 2228 ALU, 2247 DFF.

The benches are lab 15's, in [`2.sim`](../2.sim): [run them](../README.md#run-it).

[Next: Soundbeeps lab 3: a better sine table >](../LAB_3---BetterTable/README.md)<!-- nav -->

-----------
#### End-of-Document
