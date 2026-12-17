[< Prev: Soundbeeps lab 2: sine-wave generators](../LAB_2---SineGenerators/README.md) · [Back to **Soundbeeps**](../README.md) · [Next: Soundbeeps lab 4: CORDIC, folded >](../LAB_4---CordicFolded/README.md)<!-- nav -->

# Soundbeeps lab 3: a better sine table

The same 256 entries, a better sine: half a step, a straight line, and what a bigger table costs.

Lab 2's two sines work, and each was the first idea that did. Here and in lab 4 each is asked what it really needs. The answers are the everyday tools of DSP design: an offset, interpolation, folding, and one algorithm doing several jobs. The sine now comes five ways, from all memory to all logic, and from a sine sample every clock to one every 379 clocks:

<div align="center">
  <img alt="The sine, five ways: look it up, or compute it. CORDIC turns a vector toward the angle by shifts and adds: start at (X0, 0), X0 = 1/1.6468, turn by +-atan(2^-i): 45, 26.6, 14.0, 7.1 degrees. One stage: if z >= 0 turn up, else down: x' = x -+ (y >>> i), y' = y +- (x >>> i), z' = z -+ atan(2^-i). Pipelined: 16 stages, a sine sample every clock. Rolled: one stage used 16 times, every 17 clocks. Serial: one stage a bit wide, used 16 x 21 times, every 379 clocks. The error against round(32767 sin) over the first quarter turn, from tb_sine: the table up to 101 where the sine is steepest, CORDIC within 2, the table and a line within 1. sine_rom: 24 LUT, 16 ALU, 17 FF, 1 block RAM; every clock, 2 clocks; error 101, RMS 41.05. sine_interp: 34 LUT, 53 ALU, 54 FF, 1 block RAM, 1 DSP; every clock, 3 clocks; error 1, RMS 0.47. cordic_sine: 814 LUT, 1727 ALU, 895 FF, +1137 logic and +889 FF in lab_15; every clock, 18 clocks. Rolled: 341 LUT, 137 ALU, 82 MUX, 102 FF, +461 logic, +90 FF; every 17 clocks, 18 clocks. Serial: 175 LUT, 48 ALU, 66 MUX, 99 FF, +169 logic, +91 FF; every 379 clocks, 380 clocks. All three CORDICs: error 2, RMS 0.64" width="100%" src="../0.doc/lab15-cordic.png">
</div>

**Half a step in: entry i is sin(2π (i + ½) / 1024), not sin(2π i / 1024).** No entry lands on 0° or 90°. Every entry sits in the middle of its 1024th of a turn. That buys two things:

- **The mirror is one row of inverters.** The second quarter is the first, read backwards. With entries in the middle, entry i mirrors to 255 − i, which is `~i`: no adder. With entries on the grid, the mirror of i is 256 − i: a subtractor, and an entry 256, sin(90°), that needs a 257th row (a 512-deep block). The cheap mirror, `~i`, on a grid table is off by a step at every quarter. The table can't tell, the spectrum can: 50.6 dB SINAD instead of 55.0, its largest spur 54.2 dB below instead of 60.2.
- **No lag.** The phase's lower 22 bits are dropped, so the real phase lies anywhere in its step. On the grid, the table answers for the step's start: on average half a step late, and up to 201 off where the sine is steepest. In the middle, it answers for the average: up to 101 off, either way.

<table>
<tr><th><sub>Entries (1024 a period)</sub></th><th><sub>Rows</sub></th><th><sub>Mirror</sub></th><th><sub>SINAD, dB</sub></th><th><sub>Largest spur, dB below</sub></th><th><sub>Largest error</sub></th></tr>
<tr><td><sub><b>in the middle, i + ½</b> (sine_rom)</sub></td><td><sub>256</sub></td><td><sub><code>~i</code>, free</sub></td><td><sub>55.0</sub></td><td><sub>60.2</sub></td><td><sub>101</sub></td></tr>
<tr><td><sub>on the grid, i</sub></td><td><sub>257</sub></td><td><sub>256 − i, a subtractor</sub></td><td><sub>55.0</sub></td><td><sub>60.2</sub></td><td><sub>201: half a step late</sub></td></tr>
<tr><td><sub>on the grid, mirrored cheaply</sub></td><td><sub>256</sub></td><td><sub><code>~i</code>: wrong by a step</sub></td><td><sub>50.6</sub></td><td><sub>54.2</sub></td><td><sub>201</sub></td></tr>
</table>

The purity is the same for the first two: half a step late is the same tone, only delayed. The gain is hardware: a power-of-two table and no adder in the address. A phase that must match another (two voices in quadrature, a sine against its cosine) also wants the lag gone. Negation needs no such care: the third and fourth quarters are the first two, negated, so all three tables cancel every even harmonic and have no DC.

In the code, the offset is the `+ 0.5` in [`sine_rom.py`](../../../2.rtl/1.lib/synth/sine_rom.py), and the free mirror is one line of [`sine_rom`](../../../2.rtl/1.lib/synth/sine_rom.sv):

```python
values = [round(32767 * math.sin(2 * math.pi * (i + 0.5) / (4 * N))) for i in range(N)]
```

```systemverilog
assign addr = phase[8] ? ~phase[7:0] : phase[7:0];  // the second quarter: read backwards
```

Entry 0 is 101, not 0, and entry 255 is 32767: sin(2π × 255.5 / 1024) rounds to it. [`sine_interp`](../../../2.rtl/1.lib/synth/sine_interp.sv) does the opposite, on purpose: a line needs both its ends, so its points sit on the grid, sin(2π j / 1024), and the 257th, sin 90°, lives in entry 255's slope. Its mirror is still `~j`, with the way along the line reversed: 1024 − f.

<div align="center">
  <img alt="A table answers in one read, whatever its size. The phase's top 10 bits: bit 9 the sign, bit 8 the mirror, bits 7 to 0 the address, 0 to 255. A decoder turns 8 bits into 256 row selects, each an AND of the 8 bits or their inverses; exactly one is 1. Row 163, 27629, is lit and read: clock 1 the row read, q; clock 2 the sign, plus or minus q: the sine. One read, 256 rows or 16 384; in software sine[i] is one load, not a loop. What accuracy costs a table, each 4 times the entries 12 dB more: 256 a quarter (sine_rom) 55.0 dB, 1 block RAM, largest error 101; 1024: 67.1 dB, 1 block RAM, 25.6; 4096: 79.1 dB, 4 block RAMs, 6.8; 16 384, CORDIC's accuracy: 90.4 dB, 14 of the chip's 46 block RAMs, 2.1; 65 536: 97.0 dB, 960 Kbit, more than the chip's 828, 0.9; 256 and a line (sine_interp): 95.7 dB, 1 block RAM and 1 multiplier, 1.0. A line between two points t(j) and t(j + 1): sine = t(j) + d(j) x f / 1024, d(j) = t(j + 1) - t(j) in the same entry. Memory or math: the error left is the curve between two points, at most 0.15" width="100%" src="../0.doc/lab15-lookup.png">
</div>

**And memory is what accuracy costs a table.** Each 4 times the entries give 2 more bits, 12 dB (measured by [`sine_spectrum.py`](../2.sim/sine_spectrum.py); block RAMs by Yosys):

<table>
<tr><th><sub>Entries a quarter</sub></th><th><sub>Bits</sub></th><th><sub>Block RAMs (18 Kbit)</sub></th><th><sub>Largest error</sub></th><th><sub>SINAD</sub></th></tr>
<tr><td><sub><b>256</b> (<code>sine_rom</code>)</sub></td><td><sub>4 Kbit</sub></td><td><sub>1</sub></td><td><sub>101</sub></td><td><sub>55.0 dB</sub></td></tr>
<tr><td><sub>1024</sub></td><td><sub>15 Kbit</sub></td><td><sub>1</sub></td><td><sub>25.6</sub></td><td><sub>67.1</sub></td></tr>
<tr><td><sub>4096</sub></td><td><sub>60 Kbit</sub></td><td><sub>4</sub></td><td><sub>6.8</sub></td><td><sub>79.1</sub></td></tr>
<tr><td><sub>16 384: CORDIC's accuracy</sub></td><td><sub>240 Kbit</sub></td><td><sub>14 of the chip's 46</sub></td><td><sub>2.1</sub></td><td><sub>90.4</sub></td></tr>
<tr><td><sub>65 536</sub></td><td><sub>960 Kbit</sub></td><td><sub>does not fit: the chip has 828 Kbit</sub></td><td><sub>0.9</sub></td><td><sub>97.0</sub></td></tr>
<tr><td><sub><b>256 and a line</b> (<code>sine_interp</code>)</sub></td><td><sub>6 Kbit</sub></td><td><sub>1, and 1 multiplier</sub></td><td><sub>1.0</sub></td><td><sub>95.7</sub></td></tr>
</table>

**A table and a line:** [`sine_interp`](../../../2.rtl/1.lib/synth/sine_interp.sv) keeps 256 entries, but draws a straight line between two of them. Its entry j holds a point, t(j), and the slope to the next, d(j) = t(j + 1) − t(j), so one read gives both ends of the line. The phase's low 10 bits, f, say how far along:

```systemverilog
e    <= entry(j);                          // 1: the ROM: {d, t}
dx   <= e[22:15] * f1;                     // 2: d x f, one multiplier
sine <= t2 + 16'((dx + 19'd512) >> 10);    // 3: t + d x f / 1024 (and the sign)
```

The error falls from 101 to 1, better than CORDIC, for one multiplier (a DSP block) and a clock. A little math beats a lot of memory: matching it by brute force takes 64 times the table.

## Build and run

This step has no chip of its own: its tables are checked by `tb_sine` and measured by the model, both in [`2.sim`](../2.sim). To hear the table and its line, see [Try it yourself](../README.md#try-it-yourself), 9.

```sh
python3 ../2.sim/sine_spectrum.py   # how clean each sine is: SINAD, SFDR
```

[Next: Soundbeeps lab 4: CORDIC, folded >](../LAB_4---CordicFolded/README.md)<!-- nav -->

-----------
#### End-of-Document
