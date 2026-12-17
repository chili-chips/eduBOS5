[< Prev: Soundbeeps lab 2: sine-wave generators](../LAB_2---SineGenerators/README.md) · [Back to **Soundbeeps**](../README.md) · [Next: Soundbeeps lab 4: CORDIC, folded >](../LAB_4---CordicFolded/README.md)<!-- nav -->

# Soundbeeps lab 3: a better sine table

The same 256 entries, a better sine: half a step, a straight line, and what a bigger table costs.

Lab 2's two sines work, and each was the first idea that did. Here and in lab 4 each is asked what it really needs. The answers are the everyday tools of DSP design: an offset, interpolation, folding, and one algorithm doing several jobs. The sine now comes five ways, from all memory to all logic, and from a sine sample every clock to one every 379 clocks:

<div align="center">
  <img alt="The sine, five ways: how close each comes, and what it costs. The error against round(32767 sin) over the first quarter turn, from tb_sine: the table up to 101, CORDIC (all three) 2, the table and a line 1. A table of costs: sine_rom 1 block RAM, a sample every clock, 2 clocks; sine_interp 1 block RAM and 1 DSP, 3 clocks; cordic_sine pipelined, every clock, 18 clocks; rolled, every 17 clocks; serial, every 379 clocks" width="100%" src="../0.doc/lab15-cordic.png">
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
  <img alt="What accuracy costs a table: memory, or a line. SINAD bars: 256 a quarter 55.0 dB, 1 block RAM; 1024 67.1 dB; 4096 79.1 dB, 4 block RAMs; 16 384 90.4 dB, 14 block RAMs; 65 536 97.0 dB, more than the chip has; 256 and a line (sine_interp) 95.7 dB, 1 block RAM and 1 multiplier. A line between two points: sine = t(j) + d(j) times f / 1024" width="100%" src="../0.doc/lab15-lookup.png">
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
