[< Prev: Soundmind bonus 1: which instrument? A correlator first](../BONUS_1---Correlator/README.md) · [Back to **Soundmind**](../README.md) · [Next: Soundmind bonus 3: ring counters in hardware >](../BONUS_3---RingCounters/README.md)<!-- nav -->

# Soundmind bonus 2: a spectrogram on the MAC

[Bonus 1](../BONUS_1---Correlator/README.md)'s fingerprint came from the PC: a pitch tracker, then the level of each harmonic. Here the chip makes its own features, from the raw samples: a **spectrogram**. Each frame of 64 samples is windowed, turned into 32 frequency bins, and each bin into a level. The same two models then name the instrument, and do much better.

<div align="center">
  <img alt="A spectrogram on the MAC. 1. Why a window: a tone between two bins. With no window the frame's edges cut the tone, so it leaks into every bin, about -26 dB at the far end. With a Hann window the edges fade to 0, and 4 bins away the leak is 43 dB down, further 49 dB and more. The window costs nothing on the MAC: it is folded into the DFT's weights. 2. Two ways to the spectrum. The MAC: a DFT as one layer, 64 rows, the cos and -sin of 32 bins times the window, int8; a push a sample into step 6's ring, and every 32 pushes the 64 rows run: 9,218 clocks a frame, the CPU's part included. The CPU: a radix-2 FFT, 6 stages of 32 butterflies, its own ring read in bit-reversed order (for 8 points: 0 4 2 6 1 5 3 7), the window on the way in: 54,127 clocks a frame; a DFT in C 106,949. Then the level, the same both ways: re squared plus im squared, its log2 in 1/8 steps from the leading one and the 3 bits after it. A note's feature: each bin's level averaged over its 23 frames. 3. What the models gain: a violin note's spectrogram, 23 frames by 32 bins; test notes right, network and correlator: raw samples 38 and 26 %, the spectrum without a window 53 and 46 %, with Hann 77 and 62 %, bonus 1's harmonics 60 and 46 %" width="100%" src="../0.doc/lab22-bonus-spectrogram.png">
</div>

## Frames, windows, bins

A note here is 768 samples, 32 ms of bonus 1's notes, scaled so its loudest sample is 127 (as an input gain would). A **frame** is 64 samples, 2.7 ms; a new one starts every 32 samples, so each note has 23. Each frame gives 32 bins of 375 Hz, from 0 to 12 kHz.

**Why a window.** A frame is a slice of a longer sound. Its hard edges are a jump, and a jump holds every frequency: a pure tone between two bins leaks into all 32. A window fades the frame in and out, so the edges vanish. The Hann window (a raised cosine) trades a wider peak for a leak 43 to 77 dB down. On the MAC the window is free: it multiplies the DFT's weights once, on the PC.

| | The tone's bin | 4 bins away | 16 bins away |
|---|---|---|---|
| no window | 0 dB | -18 dB | -26 dB |
| Hann | 0 dB | -43 dB | -56 dB |

## Two ways to the spectrum

[`spectrogram.py`](spectrogram.py) has an integer twin of each, bit for bit.

- **The MAC: a DFT as a layer.** A spectrum bin is a dot product: the frame times a cosine, and times a sine. So 32 bins are 64 rows of a dense layer, 64 weights each, the window folded in: 4 KB of W. The samples go into step 6's ring, one push each; the layer runs on every 32nd push (in between, a one-chunk layer whose output nobody reads). Then 64 reads of R: re and im of each bin, rounded to int16.
- **The CPU: a radix-2 FFT.** It splits the 64 points in halves, again and again: 6 stages of 32 butterflies, 192 complex multiplies instead of the DFT's 4,096 real ones. Its inputs go in **bit-reversed** order: read i takes sample rev(i), the 6 bits of i mirrored. The CPU keeps its own ring of 64 samples and reads it at those places, windowing each on the way: no copy, no shuffle. The twiddles are Q14; each product is rounded half up.
- **The level**, the same for both: re² + im², and its log2 in 1/8 steps, from the place of the leading one and the 3 bits after it. No logarithm, no square root. A note's feature: each bin's level, averaged over its 23 frames, halved: 0 to 123.

The FFT and the DFT round differently, so their levels differ by a step here and there; each matches its own twin exactly.

## Run it

```sh
python3 BONUS_2---Spectrogram/spectrogram.py leak     # a tone between two bins, both windows
python3 BONUS_2---Spectrogram/spectrogram.py eval     # bonus 1's models on each feature
python3 BONUS_2---Spectrogram/spectrogram.py table    # the C tables: spectrum_table.h
bash BONUS_2---Spectrogram/2.sim/run-sim.sh           # the firmware on step 6's chip (Verilator)
```

The firmware, [`spectrum.c`](../../../4.sw/examples/spectrum.c), takes a test note of each instrument (5 x 768 bytes: they fit IMEM). It makes each spectrogram on the MAC and with the FFT, checks the MAC's DFT against a DFT in C, then names the notes with bonus 1's two models, trained on these features, on the MAC. [`run-sim.sh`](2.sim/run-sim.sh) checks both spectrograms and the picks against `spectrogram.py expect`. It runs on step 6's chip, [`lab_22_6.sv`](../LAB_6---MacRing/1.gowin/src/lab_22_6.sv), and its bench: no new RTL, so step 6's bitstream runs it.

## Results

Bit for bit: the MAC's DFT, the DFT in C and Python; the FFT in C and Python; the picks. Clocks from the chip bench, N = 8; a frame is 32 new samples, 1.33 ms at 24 kHz: 143,000 clocks.

<table>
  <tr><th></th><th>⏱️ Clocks a frame</th><th>⏱️ Share of the 1.33 ms</th><th>💾 Tables</th></tr>
  <tr><td>🛠️ a DFT in C</td><td>106,949</td><td>75 %</td><td>4 KB of weights</td></tr>
  <tr><td>🛠️ the FFT in C</td><td>54,127: 2x</td><td>38 %</td><td>64 B of window, 128 B of twiddles</td></tr>
  <tr><td>⚡ <b>the DFT on the MAC</b></td><td><b>9,218: 11.6x</b></td><td><b>6 %</b></td><td>4 KB in W</td></tr>
</table>

**Where the MAC's clocks go.** The layer itself is busy 521 clocks a frame (64 rows x 8 chunks, and 9). The rest is the CPU's: 32 pushes, 64 reads of R and 32 levels. The FFT needs 48 times fewer multiplies than the DFT, but on the CPU it is only twice as fast: every butterfly is loads, 64-bit products and stores. The MAC does the "slow" algorithm, 8 products a clock, and wins.

**What the models gain.** Bonus 1's two models, trained again on each feature; balanced accuracy on its 775 test notes (`spectrogram.py eval`; chance is 20 %):

<table>
  <tr><th>Features</th><th>📐 Correlator</th><th>🧠 Network</th><th>Made</th></tr>
  <tr><td>🔴 raw samples: the note's middle 64</td><td>25.5 %</td><td>38.3 %</td><td>nothing to make</td></tr>
  <tr><td>🟠 spectrogram, no window</td><td>46.3 %</td><td>53.0 %</td><td>on the chip</td></tr>
  <tr><td>🟢 <b>spectrogram, Hann</b></td><td><b>61.5 %</b></td><td><b>76.6 %</b></td><td><b>on the chip</b></td></tr>
  <tr><td>🔵 harmonic envelope (bonus 1)</td><td>46.1 %</td><td>59.7 %</td><td>on the PC: a pitch tracker first</td></tr>
</table>

- **Raw samples** hardly work: the same note, a millisecond later, is a different list of 64 numbers. A spectrum's levels stay the same: they keep the timbre and drop the phase.
- **The window** is worth 24 points to the network. Without it, every bin carries the leak of the loudest harmonics, and the timbre drowns.
- **The spectrogram beats bonus 1's harmonics**, with no pitch tracker. Its bins sit at fixed frequencies, so they see the body of an instrument (its formants) as well as the harmonics.

On the chip, of the 5 notes (one an instrument), the network names 3 and the correlator 2.

💡 **How to choose:** give a model features that keep what the job needs and drop what it does not. For timbre, that is the levels of a windowed spectrum; the phase goes. A learned layer could find such filters too (a 1D convolution, "One circuit, three names"), but only with far more data. On a MAC, the plain DFT is often the best FFT: it is one layer, with the window for free.

## Try it yourself

- Put the bit-reversed read into RTL: an address generator on step 6's ring that hands the CPU windowed samples in FFT order. What does the CPU save?
- Try 128-sample frames: better bins, but W and R must hold 128 rows.
- Spread the bins as the ear does (a mel scale): add neighbouring bins, 2, 4, 8 at a time, up the spectrum.

## Read more

- [Spectrogram](https://en.wikipedia.org/wiki/Spectrogram) and [window function](https://en.wikipedia.org/wiki/Window_function) (Wikipedia), with the leakage pictures.
- [Cooley-Tukey FFT](https://en.wikipedia.org/wiki/Cooley%E2%80%93Tukey_FFT_algorithm), and its [bit-reversal permutation](https://en.wikipedia.org/wiki/Bit-reversal_permutation).
- [Mel-frequency cepstrum](https://en.wikipedia.org/wiki/Mel-frequency_cepstrum): the features most speech and music models start from.

[Next: Soundmind bonus 3: ring counters in hardware >](../BONUS_3---RingCounters/README.md)<!-- nav -->

-----------
#### End-of-Document
