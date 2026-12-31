[< Prev: Soundsprites lab 3: a MOD player](../LAB_3---ModPlayer/README.md) · [Back to **Soundsprites**](../README.md) · [Next: Soundsprites lab 5: table tricks >](../LAB_5---TableTricks/README.md)<!-- nav -->

# Soundsprites lab 4: effects from memory

An echo is an old sound played again. So are a chorus and a room: each is the sound's own past, mixed back in. All they need is a memory of the last samples, a **delay line**.

This lab plays lab 18's tune through three effects. S1 picks one, S2 adds the chords.

<div align="center">
  <img alt="Effects from memory. Left: the delay line drawn as a circle of samples; tap 0 is the newest, tap d the one d samples ago; the samples stay and the start moves back one a sample. A table: echo 8192 samples, 8 block RAMs; chorus 1024, 1; reverb 4096, 4. Right, three rows. Echo: a click comes back every 300 ms, half as loud each time. Chorus: the delay swings between 16 and 24 ms over 2 seconds. Reverb: four combs side by side, two all-passes in a row; a click becomes a dense tail that dies away in a second" width="100%" src="../0.doc/lab18-effects.png">
</div>

## The delay line

[`delay_line`](../../../2.rtl/1.lib/audio/effects/delay_line.sv) keeps the last 2ᴺ samples in block RAM. Moving them all by one each sample would take thousands of writes. Instead the samples stay, and the start moves. Tap d is always the sample from d samples ago.

RAM holds anything at power-up, and in a feedback loop that would sound for seconds. So the line writes zeros everywhere first, 76 µs for the longest.

## Echo

y = x + y[−300 ms] / 2

[`effect_echo`](../../../2.rtl/1.lib/audio/effects/effect_echo.sv) feeds its **output** back, so each echo has an echo. The half is a shift, no multiplier.

**Rounding matters here.** A plain shift rounds down: −1 / 2 gives −1 again, and that −1 goes round for ever. Ours rounds towards 0, and the tail ends in true silence.

## Chorus

y = (x + x[−d]) / 2

[`effect_chorus`](../../../2.rtl/1.lib/audio/effects/effect_chorus.sv) mixes in one copy, 16 to 24 ms late. A slow triangle moves the delay, there and back in 2 s. While the delay grows, the copy plays a little flat; while it shrinks, a little sharp: 14 cents at most. The ear hears two players.

The delay moves by parts of a sample, so the copy is read the way [a voice](../LAB_1---Voice/README.md) is: two samples, and a line between them.

## Reverb

A room sends back thousands of echoes. [`effect_reverb`](../../../2.rtl/1.lib/audio/effects/effect_reverb.sv) makes them from six delays, as Schroeder did in 1962:

| Part | Delays | What it does |
|---|---|---|
| 4 combs, side by side | 29.7, 37.1, 41.1, 43.7 ms | each an echo with feedback; the four times hardly ever meet |
| 2 all-passes, in a row | 5.0, 1.7 ms | each turns one echo into many, every pitch as loud as before |

**How long the room rings** is set by the combs' feedback. To fall 60 dB in 1 s, a comb of D samples needs g = 10^(−3 D / 24 107): 0.81 for the shortest, 0.74 for the longest.

**One memory, one multiplier.** The six delays sit in one circle of 4096 samples, each in its own part, and the same multiplier serves them one after another. A sample takes 31 clocks of 4480.

## The bench

- [`tb_effects`](2.sim/tb_effects.sv) feeds each effect a click, a tone, full-scale noise and silence. Every sample must be [`effects_model`](2.sim/effects_model.sv)'s, which keeps the whole past and has no circle.
- [`effects_check.py`](2.sim/effects_check.py) measures what comes out: the echoes' times and sizes, the copy's pitch, the room's decay.
- [`tb_lab_18_4`](2.sim/tb_lab_18_4.sv) checks the chip at its pins, through all four settings.

<img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted) made the check fail.

<table>
<tr><th><sub>Bug</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>the echo's half rounds down: <code>effect_echo.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> sample 55 260: −11 628, not −11 627</sub></td></tr>
<tr><td><sub>no clipping: <code>effects_pkg.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> full-scale noise wraps to the other end</sub></td></tr>
<tr><td><sub>the chorus drops the fraction: <code>effect_chorus.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> sample 387 differs</sub></td></tr>
<tr><td><sub>the delay lines are not cleared: <code>delay_line.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> the first sample differs</sub></td></tr>
<tr><td><sub>two of the reverb's delays overlap: <code>effects_pkg.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> sample 16: 1960, not 0</sub></td></tr>
</table>

## Results

<table>
<tr><th><sub>Check</sub></th><th><sub>Verilator 5.055</sub></th><th><sub>JanusHDL 0.41.0</sub></th></tr>
<tr><td><sub><code>tb_effects</code>: every sample against the model</sub></td><td colspan="2"><sub>✅ 225 300 of each effect</sub></td></tr>
<tr><td><sub>the echo; the chorus; the room</sub></td><td colspan="2"><sub>✅ 300 ms, ½ each time; +13.7 to −13.8 cents; 60 dB in 1.00 s</sub></td></tr>
<tr><td><sub><code>tb_lab_18_4</code>: the chip</sub></td><td colspan="2"><sub>✅ 30 399 samples</sub></td></tr>
<tr><td><sub>the short run: <code>tb_effects</code>; <code>tb_lab_18_4</code></sub></td><td><sub>✅ 8500 samples; 1899 samples</sub></td><td><sub>✅ the same, JanusHDL 0.42.0, 38 s</sub></td></tr>
<tr><td><sub>lint; Gowin: timing at 108 MHz</sub></td><td colspan="2"><sub>✅ 0 findings; ✅ met, 108.7 MHz</sub></td></tr>
<tr><td><sub>Gowin: size</sub></td><td colspan="2"><sub>1920 logic (10 %), 726 registers, 18 block RAMs, 4 DSP blocks</sub></td></tr>
</table>

**Status:** simulated and built; board test pending.

## Build and run

```sh
bash 2.sim/run-sim.sh                            # JanusHDL, the short run: under a minute
SIMS=verilator bash 2.sim/run-sim.sh             # the full run, about 3 minutes
FULL=1 bash 2.sim/run-sim.sh                     # the full run in JanusHDL too, about 2.5 hours
aplay 2.sim/output/lab18_4.wav                   # dry, echo, chorus, reverb, chords

cd 1.gowin && gw_sh run-gowin.tcl                # -> impl/pnr/lab_18_4.fs
openFPGALoader -b tangnano20k impl/pnr/lab_18_4.fs
```

The short run checks every sample too, just fewer. `tb_effects` plays 8500 samples: a click, a tone, and noise on the tone's echo, so it still clips. The tune runs at 50 samples a unit, not 800. `effects_check.py` needs the long run and is skipped. JanusHDL slows down as the reverb model's queues grow: [#57](https://github.com/chili-chips/eduBOS5/issues/57).

| On the board | |
|---|---|
| **S1** | dry, echo, chorus, reverb |
| **S2** | the tune, or the tune in chords |
| LED0, LED1; LED2 | the effect's number; chords |

## Try it yourself

1. Make the echo's half a three-quarters (y/2 + y/4). How long does it last now? What happens at 1?
2. Slow the chorus to 0.1 Hz, then speed it up to 5 Hz. When does it stop being a chorus?
3. Set the reverb's gains for 3 s. Which building is that?
4. Give all four combs the same delay. Listen, and look at `effects.txt`.

## Go further

- [Digital delay line](https://en.wikipedia.org/wiki/Digital_delay_line), [comb filter](https://en.wikipedia.org/wiki/Comb_filter) and [reverb](https://en.wikipedia.org/wiki/Reverb_effect).
- [Physical Audio Signal Processing](https://ccrma.stanford.edu/~jos/pasp/), J. O. Smith's free book: delay lines, Schroeder's reverb and its successors.

[Next: Soundsprites lab 5: table tricks >](../LAB_5---TableTricks/README.md)<!-- nav -->

-----------
#### End-of-Document
