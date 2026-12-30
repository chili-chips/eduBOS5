[< Prev: Soundbeeps lab 3: a better sine table](../LAB_3---BetterTable/README.md) · [Back to **Soundbeeps**](../README.md) · [Next: Soundbeeps lab 5: the envelopes >](../LAB_5---Envelopes/README.md)<!-- nav -->

# Soundbeeps lab 4: CORDIC, folded

The same CORDIC in a sixth of the logic, how clean each sine is, and what else a CORDIC does.

## CORDIC, folded: rolled and serial

**CORDIC, rolled:** [`cordic_sine_rolled`](../../../2.rtl/1.lib/audio/cordic_sine_rolled.sv) builds the step once and runs it 16 times, a step a clock. A counter `i` says which step it is; x, y and z go back into the same step:

```systemverilog
if (turn == 1'b1) begin  // up while z >= 0
  x <= add_sub(x, y >>> i, up);
  y <= add_sub(y, x >>> i, ~up);
  z <= add_sub_z(z, cordic_atan(int'(i)), up);
end
```

The same steps in the same order on the same widths: the same sine for every phase (`tb_sine` checks all 65 536). It also comes 18 clocks after its phase, but a new phase goes in only every 17 clocks. [`cordic_rotate`](#cordic-does-more-than-sines), which the chip uses, is built on it.

**CORDIC, bit-serial:** [`cordic_sine_serial`](../../../2.rtl/1.lib/audio/cordic_sine_serial.sv) folds once more: not a step a clock, but one bit of a step. x, y and z are shift registers, lowest bit first. Each clock adds their bit 0 in three adders of one bit, and shifts the new bit in at the top; the carry waits in a flop for the next bit:

```systemverilog
x  <= {xa ^ xb ^ x_sub ^ xc_in, x[L-1:1]};  // the new bit in at the top
xc <= carry(xa, xb ^ x_sub, xc_in);         // its carry, for the next bit
```

The barrel shifter is gone. While x adds its bit k, bit k + i of y sits in place i of y's register: `xb = tap(y, ys, i, k)` picks one bit of 16. A pass of 21 clocks loads x, y and z, 16 passes make the steps, one more rounds: 18 × 21 clocks, the sample 380 clocks after its phase. The same numbers again, for every phase.

<table>
<tr><th><sub></sub></th><th><sub><code>sine_rom</code></sub></th><th><sub><code>sine_interp</code></sub></th><th><sub><code>cordic_sine</code> (pipelined)</sub></th><th><sub><code>cordic_sine_rolled</code></sub></th><th><sub><code>cordic_sine_serial</code></sub></th></tr>
<tr><td><sub>alone (Yosys, <code>synth_gowin</code>)</sub></td><td><sub>24 LUT, 16 ALU, 17 FF, 1 block RAM</sub></td><td><sub>34 LUT, 53 ALU, 54 FF, 1 block RAM, 1 multiplier</sub></td><td><sub>814 LUT, 1727 ALU, 1 MUX, 895 FF</sub></td><td><sub>341 LUT, 137 ALU, 82 MUX, 102 FF</sub></td><td><sub>175 LUT, 48 ALU, 66 MUX, 99 FF</sub></td></tr>
<tr><td><sub>in lab_15 (Gowin), more than without it</sub></td><td><sub>1 block RAM</sub></td><td><sub></sub></td><td><sub>+1137 logic, +889 registers</sub></td><td><sub>+461 logic, +90 registers</sub></td><td><sub>+169 logic, +91 registers</sub></td></tr>
<tr><td><sub>a new sine sample</sub></td><td><sub>every clock</sub></td><td><sub>every clock</sub></td><td><sub>every clock</sub></td><td><sub>every 17 clocks</sub></td><td><sub>every 379 clocks</sub></td></tr>
<tr><td><sub>clocks from a phase to its sample</sub></td><td><sub>2</sub></td><td><sub>3</sub></td><td><sub>18</sub></td><td><sub>18</sub></td><td><sub>380</sub></td></tr>
<tr><td><sub>largest error, RMS (of 32767)</sub></td><td><sub>101, 41.05</sub></td><td><sub>1, 0.47</sub></td><td><sub>2, 0.64</sub></td><td><sub>2, 0.64</sub></td><td><sub>2, 0.64</sub></td></tr>
</table>

Which one wins? On this FPGA, with block RAM and multipliers to spare, the table and its line: 1 block RAM, 1 multiplier, a sine sample every clock, the error 1. CORDIC wins where there is no RAM and no multiplier, for an angle no table can hold (32 bits), or when you want more than a sine (see Modulation, below). S1 lets you hear the table and the CORDIC: to the ear they are the same. eduSOC keeps only the table (`CORDIC_NONE`): the pipelined CORDIC cost the full SoC its 108 MHz.

## Parallel or sequential: area against throughput

<div align="center">
  <img alt="Parallel or sequential: area against throughput. Pipelined, cordic_sine: 16 stages side by side, each shift fixed wires, each angle a constant. Rolled, cordic_sine_rolled: one 20-bit step fed back 16 times, a counter i, 2 barrel shifters (20 bits, 16 ways), an atan ROM of 16 angles. Serial, cordic_sine_serial: a load pass of 21 clocks, 3 adders of 1 bit with their carries in flops, x, y, z as 21-bit shift registers, 16 x 21 clocks plus 21 to round; counters k and p, 2 taps of 1 bit of 16, the atan ROM read a bit at a time. Sines a second: needed 96 428; serial 285 000, 3 times, 289 logic and 99 registers alone, +169 logic and +91 registers in lab_15; rolled 6 353 000, 66 times, 560 and 102, +461 and +90; pipelined 108 000 000, 1120 times, 2542 and 895, +1137 and +889. When folded: the operators fold, 1727 ALUs, 137, 48; the choosers (barrel shifters, taps, the angle ROM) are added; the state, x, y, z, 61 bits and the sine out, does not fold, the registers stop at about 100; the ends, folding the angle in, rounding and clipping, counting, start and done, do not fold. Why not 16 times smaller: folding divides only what repeats; pipelined to rolled the logic falls 4.5 times (Yosys), 2.5 in the chip; rolled to serial 1.9 and 2.7, the registers the same. The rule: build only the throughput you need; serial is the smallest that does the job; one fold more would be too slow for 4 voices" width="100%" src="../0.doc/lab15-fold.png">
</div>

The three CORDICs are three points on one choice that every DSP design makes: **parallel** (unrolled: each step its own hardware, all working at once) or **sequential** (rolled, folded: one piece of hardware, used again and again).

- **Throughput** is how many results a second. **Area** is what it takes in the FPGA. **Latency** is how long one result takes.
- Pipelined to rolled costs throughput (17 times), not latency (18 clocks both). Rolled to serial costs both: 380 clocks from a phase to its sample.

<table>
<tr><th><sub></sub></th><th><sub>pipelined</sub></th><th><sub>rolled</sub></th><th><sub>serial</sub></th></tr>
<tr><td><sub>built</sub></td><td><sub>16 steps × 20 bits</sub></td><td><sub>1 step × 20 bits</sub></td><td><sub>1 step × 1 bit</sub></td></tr>
<tr><td><sub>a new sine sample every</sub></td><td><sub>clock</sub></td><td><sub>17 clocks</sub></td><td><sub>379 clocks</sub></td></tr>
<tr><td><sub>sine samples a second; × what 4 voices need (96 428)</sub></td><td><sub>108 000 000; 1120</sub></td><td><sub>6 353 000; 66</sub></td><td><sub>285 000; 3</sub></td></tr>
<tr><td><sub>logic alone (Yosys: LUT + ALU + MUX)</sub></td><td><sub>2542</sub></td><td><sub>560: 4.5 times less</sub></td><td><sub>289: 1.9 times less</sub></td></tr>
<tr><td><sub>registers alone</sub></td><td><sub>895</sub></td><td><sub>102: 8.8 times less</sub></td><td><sub>99: the same</sub></td></tr>
<tr><td><sub>in lab_15 (Gowin): logic, registers</sub></td><td><sub>+1137, +889</sub></td><td><sub>+461, +90</sub></td><td><sub>+169, +91</sub></td></tr>
</table>

Folding by 16 did not make it 16 times smaller, and folding by 21 more did not either. **Folding divides only what repeats:**

- **What folds: the operators.** 16 adders of each kind become 1, then 1 bit wide: the ALUs fall from 1727 to 137 to 48. This part shrinks as promised.
- **What folding adds: the choosers.** In the pipeline, the shift `>>> i` of stage i is fixed, only wires, and each angle a constant. Rolled, `i` changes every clock: the shifts become two **barrel shifters**, a mux on every bit, and the 16 angles a ROM. Serial, the barrel shifters shrink to two taps of one bit, 16 ways.
- **What does not fold: the state.** x, y and z are 61 bits, whatever the speed; the sine out is 16 more. The registers stop at about 100: rolled and serial hold the same numbers, in words or in shift registers.
- **What does not fold: the ends.** Folding the angle in, rounding and clipping the sine, the counters, start and done: once in every version.

So each fold pays less than the one before: what remains is the part that does not fold. Folding the serial CORDIC's three adders into one would take 3 × 379 clocks a sample, too slow for 4 voices in a sample (Try it yourself, 7), and save only a few LUTs.

What the job needs decides. Four voices want one sine sample each per output sample: 96 428 sine samples a second. The pipelined CORDIC takes a new phase every clock and gets one every 24: 1119 of its 1120 sines are never asked for. The rolled one still makes 66 times what is needed, the serial one 3 times: the smallest that does the job. The same trade runs through this lab: [`synth_voices`](../../../2.rtl/1.lib/audio/synth_voices.sv) folds four voices onto one data path (below). A filter, an FFT or a modem's mixer is built the same way: as parallel as the throughput needs, no more.

## Accuracy: how clean a sine

<div align="center">
  <img alt="How clean a sine: the spectrum of a 1502 Hz tone, a million samples. The table, 256 a quarter: SINAD 55.0 dB, the largest spur 60.2 dB below. The table and a line: SINAD 95.7 dB, the largest spur 113.2 dB below. CORDIC, 16 steps: SINAD 92.1 dB, the largest spur 104.9 dB below. SINAD: CORDIC 8 steps 47.0, 12 steps 71.0, 16 steps 92.1; table 256 a quarter 55.0, 1024 (the same block RAM) 67.1, 16 384 (14 block RAMs) 90.4; table 256 and a line 95.7; ideal 16 bits 98.1. Each CORDIC step is about 6 dB; each 4 times the table 12 dB, and past 1024 entries 4 times the block RAM. Across the notes, 220 Hz to 2 kHz, the largest spur stays 60 dB below the tone for the table, 105 dB for CORDIC" width="100%" src="../0.doc/lab15-accuracy.png">
</div>

A sine's errors do not vanish: they repeat with the waveform, so they sound as faint extra tones, **spurs**, at the harmonics of the note. Two numbers say how clean a sine is. **SINAD** is the tone against everything else; **SFDR** (spurious-free dynamic range) is the tone against the largest spur. [`sine_spectrum.py`](../2.sim/sine_spectrum.py) models the RTL's arithmetic number for number and measures both, on a tone of a million samples whose phases fall between every table's entries:

<table>
<tr><th><sub>Sine</sub></th><th><sub>SINAD</sub></th><th><sub>SFDR</sub></th><th><sub>Largest error</sub></th><th><sub>Costs</sub></th></tr>
<tr><td><sub>ideal 16 bits (only the rounding)</sub></td><td><sub>98.1 dB</sub></td><td><sub>132.3 dB</sub></td><td><sub>0.5</sub></td><td><sub></sub></td></tr>
<tr><td><sub>CORDIC, 8 steps</sub></td><td><sub>47.0</sub></td><td><sub>56.2</sub></td><td><sub>256</sub></td><td><sub>half the stages (pipelined); 9 clocks (rolled)</sub></td></tr>
<tr><td><sub>CORDIC, 12 steps</sub></td><td><sub>71.0</sub></td><td><sub>79.0</sub></td><td><sub>16.9</sub></td><td><sub></sub></td></tr>
<tr><td><sub><b>CORDIC, 16 steps</b> (this lab)</sub></td><td><sub>92.1</sub></td><td><sub>104.9</sub></td><td><sub>2.5</sub></td><td><sub>16 stages, or 17 clocks, or 379</sub></td></tr>
<tr><td><sub><b>table, 256 a quarter</b> (this lab)</sub></td><td><sub>55.0</sub></td><td><sub>60.2</sub></td><td><sub>101</sub></td><td><sub>4 Kbit of one 18 Kbit block RAM</sub></td></tr>
<tr><td><sub>table, 1024 a quarter</sub></td><td><sub>67.1</sub></td><td><sub>72.2</sub></td><td><sub>25.6</sub></td><td><sub>15 Kbit of the same block RAM</sub></td></tr>
<tr><td><sub>table, 16 384 a quarter</sub></td><td><sub>90.4</sub></td><td><sub>96.3</sub></td><td><sub>2.1</sub></td><td><sub>14 block RAMs</sub></td></tr>
<tr><td><sub><b>table, 256 and a line</b> (<code>sine_interp</code>)</sub></td><td><sub>95.7</sub></td><td><sub>113.2</sub></td><td><sub>1.0</sub></td><td><sub>1 block RAM, 1 multiplier</sub></td></tr>
</table>

What to play with:

- **CORDIC's steps:** each one adds about 6 dB, one bit. Pipelined, a step is a 16th of the area: accuracy costs logic. Rolled or serial, a step is a few clocks and one ROM entry: accuracy is almost free, and the clocks are there. More steps need wider x and y too; 16 already sits 6 dB under the 16-bit limit.
- **The table's size:** it reads only the phase's top 10 bits, 1024 values a turn. Four times as many entries, 1024 of 15 bits, still fit in the one 18 Kbit block RAM: +12 dB for nothing. Past that, each 12 dB costs 4 times the block RAM.
- **The line:** 95.7 dB from the same 256 entries, for one multiplier.

The note barely matters. Across the tune's range, 220 Hz to 2 kHz, the table's largest spur stays 60 dB under the tone, CORDIC's 105 dB. The table's spurs at −60 dB can be heard on a pure, loud sine in a quiet room; CORDIC's sit under the 16-bit noise.

## CORDIC does more than sines

The sine is one use of CORDIC. It turns a vector, any vector, by any angle, with shifts and adds. [`cordic_rotate`](../../../2.rtl/1.lib/audio/cordic_rotate.sv) is the rolled CORDIC made general. The chip uses it for everything below, in three steps, each building on the one before; a fourth, the stereo pan, is an effect: [lab 7](../LAB_7---EffectsAndTricks/README.md#stereo-pan-a-turn-between-two-speakers).

<p align="center">
  <img alt="CORDIC does more than sines: cordic_rotate. A vector (a, 0) turned by an angle ends at (a cos, a sin): x = a cos, y = a sin. 1, the cosine for free: x was there all along; past 90 degrees the angle is folded to 180 minus it, the sine stays, the cosine flips, so x is negated. 2, the gain by the same adder: x = x plus or minus x shifted by k, five times, (1 - 1/2)(1 + 1/4)(1 - 1/32)(1 + 1/512)(1 + 1/1024) = 0.60724, the bars from 1 to 0.5, 0.625, 0.60547, 0.60665, 0.60724, against 1 / 1.6468 = 0.60725. 3, AM with no multiplier: start at (envelope, 0), y = envelope times sin. 4, the pan: a voice's sample turned by its pan angle, 0 left, 90 degrees right: left = s cos, right = s sin. The pan law: left squared plus right squared is 1, as loud anywhere; a straight pan gives 0.5 each in the middle, -6 dB, this one 0.71, -3 dB; voice 1 at 22.5 degrees, voices 0 and 2 at 45, voice 3 at 67.5. One voice, 54 clocks: LOAD, PREP, PICK, SINE, WAIT 23, VCA, LEVEL, PAN, PANW 23, MIX; four voices 218 of 4480 clocks, room for 82. One block, four jobs: 522 LUT, 186 ALU against the rolled sine's 341, 137" width="100%" src="../0.doc/lab15-rotate.png">
</p>

**1. The cosine, for free.** The vector ends at (cos, sin): x is the cosine, and it was there all along. `cordic_sine` threw it away. One catch: to reach angles past ±90°, the angle is folded to 180° − a. That keeps the sine but flips the cosine, so `cordic_rotate` remembers the fold and negates x. Not after the rounding, which would be a second adder in a row: `~xw` is −xw − 1, a row of inverters into the rounding's own adder.

```systemverilog
x <= cordic_out(flip ? ~xw : xw);  // cos(180 - a) = -cos(a)
y <= cordic_out(yw);
```

**2. The gain, undone by the same adder.** Each CORDIC step makes the vector longer: 16 steps, 1.6468 times. `cordic_sine` starts at the constant X0 = 1 / 1.6468, so the sine comes out right. A vector whose length is an input needs the length times 0.60725 at run time. A multiplier would do it; five more passes of the adder do it too:

<pre>
(1 − 2<sup>−1</sup>)(1 + 2<sup>−2</sup>)(1 − 2<sup>−5</sup>)(1 + 2<sup>−9</sup>)(1 + 2<sup>−10</sup>) = 0.607244   (1 / 1.64676 = 0.607253)
</pre>

Each pass is x = x ± (x >>> k): the step's own adder, fed x in place of y. 5 clocks, 16 bits right. A one-hot register, `sh`, says which pass it is; each of its bits picks a fixed shift, so nothing is decoded on the way to the adder. And no mux after the barrel shifter: y is still 0 in the gain's passes, and `sh` is 0 after them, so an OR does.

```systemverilog
m[k] = $signed({W{sh[k]}});                     // all 1s at the pass sh points at
assign xs    = (m[0] & (xw >>> 1)) | (m[1] & (xw >>> 2)) | ...;  // the gain's x
assign xb    = xs | (yw >>> i);                 // the gain, or a step
assign x_sub = scaling ? xs_sub : up;
```

Why `$signed` on the mask: in SystemVerilog an expression is signed only if every operand is. `{W{sh[0]}} & (xw >>> 1)` mixes an unsigned mask with signed x, so the whole of it is unsigned, and then `>>>` shifts in 0s, not the sign. Every negative length came out wrong. `tb_sine` caught it: 28 674 errors of 65 536, each one it printed at a < 0.

These three are timing fixes, one slow path each (Gowin, 108 MHz). With a pass count, `i = p − 5`, in front of the shifter, a negation after the rounding and a mux after the shifter: 108.2 MHz. With the one-hot `sh`, `~xw` and the OR: 114.6 MHz. Each fix takes logic off the path, not a clock off the job.

**3. AM with no multiplier.** Start at (a, 0), and the vector ends at (a cos, a sin): the sine at loudness a. With a = the envelope, the CORDIC voice comes out already shaped, and `S_VCA` passes it through. AM is a multiplication; here it rides along inside the rotation, at no cost in clocks or adders.

<table>
<tr><th><sub>Use</sub></th><th><sub>Start (x, y)</sub></th><th><sub>Angle</sub></th><th><sub>Out</sub></th><th><sub>In lab_15</sub></th></tr>
<tr><td><sub>sine</sub></td><td><sub>(1, 0)</sub></td><td><sub>the phase</sub></td><td><sub>y = sin</sub></td><td><sub>cordic_sine*</sub></td></tr>
<tr><td><sub>cosine</sub></td><td><sub>(1, 0)</sub></td><td><sub>the phase</sub></td><td><sub>x = cos</sub></td><td><sub>the pan's left</sub></td></tr>
<tr><td><sub>AM</sub></td><td><sub>(envelope, 0)</sub></td><td><sub>the phase</sub></td><td><sub>y = env × sin</sub></td><td><sub><code>S_SINE</code>, CORDIC voices</sub></td></tr>
<tr><td><sub>pan</sub></td><td><sub>(sample, 0)</sub></td><td><sub>0° to 90°</sub></td><td><sub>left, right</sub></td><td><sub><code>S_PAN</code>, every voice</sub></td></tr>
<tr><td><sub>vectoring: length and angle</sub></td><td><sub>(x, y)</sub></td><td><sub>turn y to 0</sub></td><td><sub>x = √(x² + y²), z = atan2</sub></td><td><sub><a href="../README.md#try-it-yourself">Try it yourself</a>, 8</sub></td></tr>
</table>

**What it costs.** Alone (Yosys): 522 LUT, 186 ALU, 175 MUX and 125 flops, against the rolled sine's 341, 137, 82 and 102. Most of the extra is the second output: x rounded, clipped and negated, where the sine kept only y. Then the gain's five fixed shifts into the step's adder. In return, one block does the sine, the cosine, AM and the pan; each voice takes 54 clocks in place of 24: a sample still has room for 82 voices.

## Build and run

This step's chip has the rolled CORDIC: [`lab_15_4`](1.gowin/src/lab_15_4.sv) (`CORDIC_ROLLED`, `ROTATE` 0). For the serial one, set `CORDIC_SERIAL` in it.

```sh
cd 1.gowin && gw_sh ../../1.gowin/run-gowin.tcl   # -> impl/pnr/lab_15_4.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_15_4.fs

bash ../3.apicula/run-apicula.sh                  # open tools: -> ../3.apicula/build/lab_15_4.fs
```

Gowin: timing met, Fmax 123.6 MHz; 1871 logic (1620 LUT, 251 ALU), 1769 registers, 1 block RAM, 2 DSP blocks. Apicula (seed 1): met, 117.9 MHz; 2194 LUT4, 506 ALU, 1449 DFF. Against lab 2's chip: a quarter of the ALUs, two thirds of the registers.

The benches are lab 15's, in [`2.sim`](../2.sim): [run them](../README.md#run-it).

[Next: Soundbeeps lab 5: the envelopes >](../LAB_5---Envelopes/README.md)<!-- nav -->

-----------
#### End-of-Document
