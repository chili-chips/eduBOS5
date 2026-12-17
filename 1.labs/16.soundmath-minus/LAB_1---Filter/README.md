[< Prev: 16. Sound math, minus: subtractive synthesis](../README.md) · [Back to **Sound math, minus**](../README.md) · [Next: Sound math, minus lab 2: noise, ring modulation, hard sync >](../LAB_2---NoiseRingSync/README.md)<!-- nav -->

# Sound math, minus lab 1: the filter

A filter takes away part of a sound. Here are two, and the one rule that keeps the second from turning into an oscillator.

## The filter: two integrators in a loop

<div align="center">
  <img alt="The state-variable filter: two integrators in a loop. x minus low minus q times band is high; high times f into the band integrator; band times f into the low integrator. low, band and high come out. The equations: low += f band; high = x - low - q band; band += f high; f = 2 sin(pi fc / rate), q = 1/Q; the one-pole beside it: lp1 += a (x - lp1). One multiplier, four times a sample, three clocks a product: S_LP1, S_LOW, S_DAMP, S_BAND, S_ADD1-3, S_OUT. The states hold a sample x 16 with room for 16 x a full sample, saturated. The f, q plane: the curve f^2 + 2fq = 4, past it unstable; q = 0 rings forever; the limits box f <= 0.875, 1/16 <= q <= 1.5" width="100%" src="../0.doc/lab16-svf.png">
</div>

**The one-pole low-pass** is the simplest filter. Each sample, the output moves part of the way toward the input:

lp1 += a × (x − lp1)

With a small `a` it moves slowly, so the high tones, which change fast, are smoothed away. Above its cutoff it takes away 6 dB an octave.

**The state-variable filter** (Chamberlin, 1985) is two such integrators in a loop. Each sample:

```
low  += f × band
high  = x − low − q × band
band += f × high
```

f = 2 sin(π f<sub>c</sub> / rate) sets the cutoff f<sub>c</sub>, and q = 1/Q sets the resonance. Low-, band- and high-pass come out at once, and low + high is a notch. The low- and high-pass take away 12 dB an octave. With a small q the loop rings at the cutoff, a peak of Q times the input.

[`synth_filter`](../../../2.rtl/1.lib/synth/synth_filter.sv) runs both filters on the same input. The mode bits pick the outputs, which are added:

| Mode bit | Output | LED |
|---|---|---|
| 0 | high-pass | LED0 |
| 1 | band-pass | LED1 |
| 2 | low-pass | LED2 |
| 3 | one-pole low-pass | LED3 |

**The numbers** are fixed point, as in lab 15. A state is a sample × 16, so a low cutoff still moves it. It is 24 bits wide, with room for 16 full samples, the peak of Q 16. A state that would go past that **saturates**; it never wraps. The cutoff is f × 2<sup>16</sup> (16 bits), the damping q × 128 (8 bits).

**One multiplier** does all four products of a sample: a × (x − lp1), f × band, q × band and f × high. Each takes three clocks: operands in, multiply, add. Then come three adds and the clip, 17 clocks of the 4480 in a sample.

## Its limits: when a filter becomes an oscillator

The loop feeds band back to itself through f twice, and q damps it. It is stable while

q > 0 and f² + 2fq < 4

At q = 0 nothing damps, and a click rings forever. That is a sine oscillator, not a filter. Past the curve the ringing grows each sample until the states saturate. So `filter_limit` in [`synth_pkg`](../../../2.rtl/1.lib/synth/synth_pkg.sv) keeps what the player asks inside a box:

| Number | Limit | Why |
|---|---|---|
| cutoff | f ≤ 0.875 (57 344), f<sub>c</sub> ≤ 3474 Hz | f² + 2fq stays below 4 |
| damping | q ≥ 1/16 (8): Q ≤ 16, a 24 dB peak | it rings, but dies away; the peak fits the states |
| damping | q ≤ 1.5 (192) | f² + 2fq ≤ 0.77 + 2.63 = 3.39 at most |

The bench asks for damping 0 and cutoff 65 535. The filter stays stable, and the click's ringing dies away.

## The response, measured

<div align="center">
  <img alt="The filter's response, measured by tb_filter: a sine at each frequency through the RTL, its gain against the equations' (dashed), fc 1000 Hz. Q 0.7: no peak; the low-pass falls 12 dB an octave above 1 kHz, the one-pole 6 dB, the high-pass its mirror, the band-pass 6 dB an octave both ways; each SVF output -3 dB at the cutoff. Near 12 kHz the low-pass levels off at -34 dB and the high-pass rises 2 dB. Q 8: a peak of 8 x, 18 dB, at the cutoff in the low-, band- and high-pass. Measured and computed agree within 0.01 dB" width="100%" src="../0.doc/lab16-response.png">
</div>

`tb_filter` plays a sine through the RTL at each frequency and measures the gain. The dashed lines are the same equations in real numbers. Every gain matches them to 0.01 dB.

| Filter, f<sub>c</sub> 1000 Hz | 247 Hz | 1001 Hz | 4002 Hz |
|---|---|---|---|
| one-pole | −0.26 dB | −2.99 dB | −11.91 dB |
| low-pass, Q 0.7 | −0.11 dB | −3.01 dB | −21.55 dB |
| band-pass, Q 0.7 | −12.22 dB | −3.01 dB | −9.88 dB |
| high-pass, Q 0.7 | −24.34 dB | −3.00 dB | +1.79 dB |
| notch, Q 0.7 | −0.66 dB | −62.65 dB | +1.18 dB |
| low-pass, Q 8 | +2.37 dB (494 Hz) | +18.07 dB: 8.00 × | −9.20 dB (2001 Hz) |

<details><summary>The equations behind the dashed lines</summary>

|H(e<sup>jω</sup>)| of

low = f² z<sup>−1</sup> / D, band = f (1 − z<sup>−1</sup>) / D, high = (1 − z<sup>−1</sup>)² / D, with D = (1 − z<sup>−1</sup>)² + f q z<sup>−1</sup> (1 − z<sup>−1</sup>) + f² z<sup>−1</sup>

</details>

## Try it yourself

1. On the board, press S2 for the peak, then S1 through the modes. Which one sounds like a wah, which like a telephone?
2. Set the damping to 0 in `lab_16_pkg` (`DAMP_PEAK`). What does `filter_limit` make of it? Remove the limit and run `tb_filter`: what happens to the click?

## Build and run

This step uses lab 16's chip: [build and run it](../README.md#run-it).

[Next: Sound math, minus lab 2: noise, ring modulation, hard sync >](../LAB_2---NoiseRingSync/README.md)<!-- nav -->

-----------
#### End-of-Document
