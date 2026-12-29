[< Prev: Soundsprites lab 4: effects from memory](../LAB_4---Effects/README.md) · [Back to **Soundsprites**](../README.md) · [Next: 19. Soundblaster >](../../19.soundblaster/README.md)<!-- nav -->

# Soundsprites lab 5: table tricks

A wave table is a sine table grown up. Lab 15's sine has 256 entries, and its error is a set of faint extra tones. A bigger table is the simple cure, and the dear one. Here are four cheaper tricks, in hardware, each measured.

**Hear the difference.** A tone glides up and down. S1 picks how its sine is made. S2 plays **only the error**, 64 times louder: the table whistles, the dither hisses, the other two are almost silent.

<div align="center">
  <img alt="Four spectra of the same 1502 Hz tone, from the RTL's own samples. The table: many extra tones, the largest 60.2 dB below the tone. Phase dither: a flat hiss, the largest line 98.2 dB down. Coarse and fine tables: extra tones at 84.3 dB. A Taylor step: a floor near 120 dB, the largest line 113.8 dB down" width="100%" src="../0.doc/lab18-tricks.png">
</div>

## Measured

<table>
<tr><th><sub>Sine</sub></th><th><sub>Memory</sub></th><th><sub>SINAD, dB</sub></th><th><sub>SFDR, dB</sub></th><th><sub>Largest error</sub></th></tr>
<tr><td><sub>the table (<code>sine_rom</code>)</sub></td><td><sub>256 × 15</sub></td><td><sub>55.0</sub></td><td><sub>60.2</sub></td><td><sub>101</sub></td></tr>
<tr><td><sub>the table, <b>phase dithered</b></sub></td><td><sub>256 × 15</sub></td><td><sub>52.0</sub></td><td><sub><b>98.2</b></sub></td><td><sub>301</sub></td></tr>
<tr><td><sub>a table of 4096 a quarter, brute force</sub></td><td><sub>4096 × 15</sub></td><td><sub>79.1</sub></td><td><sub>84.3</sub></td><td><sub>6.8</sub></td></tr>
<tr><td><sub><b>coarse and fine</b>: the same 4096, from two tables</sub></td><td><sub>256 × 15 + 256 × 8</sub></td><td><sub>78.2</sub></td><td><sub>84.3</sub></td><td><sub>8.2</sub></td></tr>
<tr><td><sub>the table + <b>a Taylor step</b></sub></td><td><sub>256 × 15, 1 multiplier</sub></td><td><sub>94.7</sub></td><td><sub>113.8</sub></td><td><sub>1.1</sub></td></tr>
</table>

All but the brute-force table are the RTL's samples, 2²⁰ of them. **SINAD** is the tone against all the error together; **SFDR** against the largest extra tone.

## The tricks

**Phase dithering: trade spurs for noise.** The table's error repeats with the waveform, so it comes out as spurs: faint extra tones that the ear picks out. Add a little noise to the phase before its low bits are dropped, up to one entry, and the error no longer repeats. It spreads into a flat hiss instead. The largest spur falls from 60.2 to 98.2 dB below the tone; the total noise rises a little (SINAD 55.0 to 52.0), and one sample can now be 300 off instead of 101. Spurs are what a listener or a radio receiver notices; a hiss 52 dB down mostly is not. The noise costs an LFSR, lab 16's noise generator, and one adder in front of the table. RTL: [`sine_dither`](1.gowin/src/sine_dither.sv).

**Coarse and fine tables (Sunderland).** A bigger table is purer ([lab 15](../../15.soundbeeps/LAB_3---BetterTable/README.md): 4096 a quarter gives 79 dB) but costs 16 times the memory. Split the 12-bit address into three 4-bit parts, a, b and c, from coarse to fine:

sin(a + b + c) ≈ sin(a + b) + cos(a) · sin(c)

The first term needs only a and b: a table of 256. The second needs only a and c: another 256, and since sin(c) is tiny, its entries fit in 8 bits. One adder joins them. 5.75 Kbit instead of 60 Kbit, for 78.2 dB instead of 79.1. The dropped part, b's share in the second term, is the small price. Sunderland's DDS chip of 1984 did this, when memory on a chip was dear. RTL: [`sine_sunder`](1.gowin/src/sine_sunder.sv).

**The peak overflows.** Near the top the two tables add up to 32 771. In 16 bits that wraps to −32 765: a click at every peak. On paper the formula is fine; the chip needs a clip, and the bench found it.

**A Taylor step.** Between two entries, the sine moves as fast as its slope, and a sine's slope is its cosine:

sin(t + d) ≈ sin t + d · cos t

The cosine is the same table, a quarter of a turn on: a second read, one clock after the first. A new sample is due only every 4480 clocks, so one port is plenty. d is the phase's next 10 bits, and d · cos t is one multiply. 94.7 dB from lab 15's own 256 entries: as clean as `sine_interp`'s line (95.7), but the table stays plain, 15 bits a row, with no slope stored beside each point. RTL: [`sine_taylor`](1.gowin/src/sine_taylor.sv).

**Store sin − x.** Over the first quarter the sine rises from 0 to 32767, and a straight line from 0 to 32767 is free: it is the address itself, shifted 7 bits (128 an entry). Store only the difference, sin − x: it runs from 37 to 6897, which fits in 13 bits instead of 15. One adder puts x back, and the numbers come out the same, exactly. The idea carries: store only the error of any cheap guess. The better the guess, the fewer bits the table needs. RTL: [`sine_less_x`](1.gowin/src/sine_less_x.sv).

**An eighth of a wave.** Within 0° to 45°, sin(90° − t) = cos t: a sine table and a cosine table over 0° to 45° cover the quarter between them. For one sine this saves nothing, since two eighths are one quarter. It pays when sin and cos are wanted together (a radio's I and Q, a pan): each angle reads each table once, then swaps or negates. And the smaller angle range helps the other tricks: a Taylor step or sin − x works better over 45° than over 90°.

[`sine_tables.py`](1.gowin/src/sine_tables.py) writes the tables.

## The bench

- [`tb_tricks`](2.sim/tb_tricks.sv) runs all four sines, and lab 15's, over 2²⁰ different phases.
- [`tricks_check.py`](2.sim/tricks_check.py) checks every value against its formula, then the spectrum against the table above.
- [`tb_lab_18_5`](2.sim/tb_lab_18_5.sv) checks the chip at its pins: each sine, and each error.

<img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted) made the check fail.

<table>
<tr><th><sub>Bug</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>coarse and fine without the clip: <code>sine_sunder.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> a sample 65 535 off; SINAD 16.8 dB, not 78.2</sub></td></tr>
</table>

## Results

<table>
<tr><th><sub>Check</sub></th><th><sub>Verilator 5.055</sub></th><th><sub>JanusHDL 0.41.0</sub></th></tr>
<tr><td><sub><code>tb_tricks</code>: every value</sub></td><td><sub>✅ 1 048 576 of each sine</sub></td><td><sub>✅ 16 384 of each sine</sub></td></tr>
<tr><td><sub><code>tb_lab_18_5</code>: the chip</sub></td><td colspan="2"><sub>✅ 24 012 samples; errors 101, 297, 8, 2</sub></td></tr>
<tr><td><sub>lint; Gowin: timing at 108 MHz</sub></td><td colspan="2"><sub>✅ 0 findings; ✅ met, 143.8 MHz</sub></td></tr>
<tr><td><sub>Gowin: size</sub></td><td colspan="2"><sub>737 logic (4 %), 453 registers, 5 block RAMs, 1.5 DSP blocks</sub></td></tr>
</table>

**Status:** simulated and built; board test pending.

## Build and run

```sh
bash 2.sim/run-sim.sh                            # JanusHDL, about 15 minutes; SIMS=verilator: all 2^20 phases, about 3 minutes
aplay 2.sim/output/lab18_5.wav                   # the four sines, then their four errors

cd 1.gowin && gw_sh run-gowin.tcl                # -> impl/pnr/lab_18_5.fs
openFPGALoader -b tangnano20k impl/pnr/lab_18_5.fs
```

| On the board | |
|---|---|
| **S1** | the table (as sin − x), dither, coarse and fine, Taylor |
| **S2** | the tone, or its error × 64 |
| LED0, LED1; LED2 | the sine's number; the error |

## Try it yourself

1. Dither the coarse and fine tables too. What happens to the largest extra tone, and to the hiss?
2. The Taylor step uses 10 bits of d. Try 4. Which number in the table drops first?
3. Add the next Taylor term, −d² / 2 · sin t. Does it help, with 16-bit samples?

## Go further

- [Direct digital synthesis](https://en.wikipedia.org/wiki/Direct_digital_synthesis) and [dither](https://en.wikipedia.org/wiki/Dither).
- [Spurious-free dynamic range](https://en.wikipedia.org/wiki/Spurious-free_dynamic_range) and [SINAD](https://en.wikipedia.org/wiki/SINAD).

[Next: 19. Soundblaster >](../../19.soundblaster/README.md)<!-- nav -->

-----------
#### End-of-Document
