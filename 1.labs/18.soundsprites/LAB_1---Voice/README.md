[< Prev: 18. Soundsprites: wave tables](../README.md) · [Back to **Soundsprites**](../README.md) · [Next: Soundsprites lab 2: fetch ahead >](../LAB_2---FetchAhead/README.md)<!-- nav -->

# Soundsprites lab 1: a voice

Lab 15 played a sine from a table of 256 entries. A wave table plays any sound the same way: the table is a recording, thousands of samples long, and the step through it sets the pitch.

## A position, a step, a line

A voice keeps a **position** in its recording: a sample address and a fraction, 0 to 1023 (1024ths). Each sample it moves by its **step**, a number with 3 bits before the point and 10 after:

| Step | Plays | Why |
|---|---|---|
| 1.0 (1024) | as recorded | one sample a sample |
| 2.0 | an octave up | every second sample: twice as fast |
| 1.498 (1534) | a fifth up | 2^(7/12) |
| 0.5 | an octave down | each sample twice, or a point between |
| 7.999 (8191) | three octaves up | the largest step |

The position falls between two samples, s[i] and s[i+1]. The voice draws a straight line between them:

```
s = s[i] + (s[i+1] − s[i]) × frac / 1024
```

One subtraction, one multiply, one add. Without the line ("nearest"), the voice holds s[i] until the step moves on: stairs, which add a buzz.

<div align="center">
  <img alt="A voice. Top: the string, 3072 samples: the attack, 0 to 2191, plays once; the loop, 2192 to 3071, 16 periods of 55 samples, again and again. Middle: the chip's own samples at step 0.37: a smooth line between two samples, and with the nearest sample instead, stairs. Bottom: two spectra of the chip's output. At step 1.0 only the string's 20 harmonics; at step 7.0 the harmonics past 12 kHz fold back as aliases between them" width="100%" src="../0.doc/lab18-voice.png">
</div>

## A loop and a release

A recording ends, but a held note should not. So a sound has four addresses ([`wavetable_pkg`](../../../2.rtl/1.lib/synth/wavetable_pkg.sv)'s `sound_t`):

| Field | The string | Meaning |
|---|---|---|
| `start` | 0 | the first sample |
| `loop_start` | 2192 | where the loop goes back to |
| `loop_end` | 3072 | past the loop's last sample |
| `stop` | 3072 | past the last sample, with no loop |

The attack plays once, then the loop repeats for as long as the note lasts. Its length is a whole number of periods, 16 × 55 samples, so the jump back makes no click. The drum has no loop: it stops at its last sample.

`stop` lifts the key: the **release** takes the gain down by a fixed amount a sample, to 0, while the loop goes on. The tune's release, 48 a sample, takes 1366 samples (57 ms).

## One datapath, 8 voices

[`synth_wavetable`](../../../2.rtl/1.lib/synth/synth_wavetable.sv) has one datapath for all voices. On each tick it takes voice 0 to 7, one after the other, 8 clocks each:

| Step | What it does |
|---|---|
| `S_PREP` | the voice's FIFO count, its gain, the next position |
| `S_LOOK` | wait if the FIFO has fewer than the samples the step needs |
| `S_RD0`, `S_RD1` | s[i] and s[i+1], the FIFO's first two |
| `S_MUL` | (s[i+1] − s[i]) × frac |
| `S_ADD` | + s[i]: the line |
| `S_GAIN` | × the gain; the next gain, in the release |
| `S_SUM` | + the sum; drop the samples the step went past |

After voice 7, `S_OUT` clips the sum to ±32767: one sample. 8 voices take 64 clocks of the 4480 a sample has. The samples come from a FIFO per voice: [step 2](../LAB_2---FetchAhead/README.md) explains why.

## Aliasing

A recording at 24 107 Hz holds only what is below half that, 12 053 Hz. The string's 20th harmonic is at 8.8 kHz. Play it 7 times faster and that harmonic would be at 61 kHz: no sampled signal can hold it. It folds back, mirrored at 12 053 Hz, again and again, to a tone that is not in the note: an **alias**. The bench measures the largest one:

| Step | The note | Largest tone off the harmonics, below the note |
|---|---|---|
| 1.0 | 438 Hz | −105.1 dB |
| 0.5 | an octave down | −91.2 dB |
| 1.498 | a fifth up | −32.2 dB |
| 2.0 | an octave up | −25.9 dB |
| 7.0 | almost 3 octaves up | −9.4 dB |

Going down is safe; going up folds the top harmonics back. The cure: a second, duller recording for the high notes (a "multisample"), or a filter before the voice. Scene 3 of the chip plays the tune two octaves up: hear it.

The line itself is a filter, a weak one. At step 0.37 its largest stray tone is −56.1 dB below the note; the nearest sample's is −37.3 dB. Scene 4 plays the tune two octaves down with no line: hear the buzz.

## The bench

[`tb_wavetable`](../2.sim/tb_wavetable.sv) drives the engine alone and checks every sample and each voice's sounding flag against [`wavetable_model`](../2.sim/wavetable_model.sv), the same math in plain SystemVerilog:

1. step 1.0: harmonics 1 to 8 of the loop at the level the recording has, within 0.1 dB; the largest alias under −60 dB; the release's length;
2. steps 2.0, 1.498, 0.5: the pitch;
3. step 7.0: aliases (printed);
4. step 0.37 with the line and with the nearest sample (printed);
5. the drum ends at its last sample;
6. the budget: all voices at the top step ([step 2](../LAB_2---FetchAhead/README.md#the-bench)).

It runs three times: block RAM with 8 voices, the SDRAM model with 4 and with 8. The levels come from the sound itself: [`wav_partials.py`](../../../5.sim/0.models/wav_partials.py) takes a Fourier transform at each harmonic's frequency.

## Try it yourself

1. Take the line out (`nearest` on for every note) and listen to `tb_wavetable_bram8.wav`'s first note. Where does the buzz come from?
2. Move `loop_start` by 10 samples in `sounds.py`, so the loop is not a whole number of periods. What do you hear at each jump?
3. Which step plays a 440 Hz A4 from the string? How many cents off is the nearest step the 10-bit fraction allows?

## Build and run

This step uses lab 18's chip: [build and run it](../README.md#run-it).

[Next: Soundsprites lab 2: fetch ahead >](../LAB_2---FetchAhead/README.md)<!-- nav -->

-----------
#### End-of-Document
