[< Prev: 21. TetriSaraj, the full game](../21.TetriSaraj-Full/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# Soundmind: music by machine learning (planned)

The sound labs so far made the sound; the notes came from MIDI files people wrote. Here small neural networks do two jobs on eduSOC: one **composes**, the other **voices**. Each runs first as C on eduBOS5, measured in CPU clocks, then on a multiply-accumulate (MAC) array in RTL, measured again: the same before and after as in the other sound labs ([lab 08](../08.TetriSaraj-Bare/README.md#the-sound-in-clocks)).

<div align="center">
  <img alt="No score: the tune is made on the spot. On the PC, once: the sevdalinka MIDI library trains a small network in Python, and its weights, thousands of 8-bit integers, go into block RAM. On eduSOC, live: from the notes so far, the composer, C on eduBOS5 then a MAC array in RTL, computes the odds of each next pitch; one is drawn by chance, appended to the notes, and played on the earlier synths, voiced by a second network with a real instrument's timbre" width="100%" src="0.doc/lab22-no-score.png">
</div>

**ML composes.** A small sequence model learns the style of the sevdalinka MIDI library ([`4.sw/music/library`](../../4.sw/music)) and writes new tunes in it, note by note: from the notes so far, the odds of each next pitch and length, then one drawn by chance. Trained on the PC (Python); its weights, as 8-bit integers, go into eduSOC. Each tune it writes plays on the earlier synths: the square wave (8), oscillators and envelopes (15), filters (16), sines (17), FM (19).

**ML voices.** A small network in the style of DDSP (differentiable digital signal processing, Google Magenta, 2020) maps a note's pitch and loudness to the levels of the harmonics of [lab 17](../17.soundmath-plus)'s additive synth. Trained on a recording of a real instrument (a saz, an accordion, a violin, under a free licence), it gives the synth that instrument's timbre. The network computes only a few dozen numbers every few milliseconds; the synth makes the samples.

**Hardware:**
- **a MAC array:** multipliers and adders that run the networks' layers, many products a clock; weights in block RAM, the activations in registers;
- **its budget:** the GW2AR-18 has 48 multipliers of 18 x 18 bits (eduBOS5's RV32M takes some); the models are sized to fit: thousands of weights, not millions;
- **8-bit integers** instead of floating point: what the networks lose by it, measured against the PC's float version.

**Software:** the two models in C, the same code on the PC (to check against Python) and on eduBOS5; the MAC array's driver; a "compose" key in TetriSaraj.

**Measured:** per note for the composer (a note lasts 75 ms or more: 8 million clocks), per sample for the voice (4,480 clocks at 24 kHz): in software, then with the MAC array.

**The real-life concept:** inference on a small chip (TinyML): quantized weights, multiply-accumulate as the one operation that matters, and an accelerator sized to its budget of multipliers, memory and clocks.

## Plan

| Stage | With | On eduSOC |
|---|---|---|
| 1. CPU baseline | [TinyMaix](https://github.com/sipeed/TinyMaix) (Sipeed) | INT8 models in C on eduBOS5 (RV32IM), weights in SDRAM |
| 2. MAC array | microTVM, AOT C ([Apache TVM v0.18.0](https://github.com/apache/tvm/tree/v0.18.0/python/tvm/micro)) | its `dense` layers call the MAC array's driver |
| 3. Verification | the eduSOC bench ([`5.sim`](../../5.sim/README.md)) | outputs against Python, bit for bit; clocks counted, then the board |

### 1. CPU baseline: TinyMaix

1. **Models TinyMaix can run.** It has dense, conv2d, ReLU, softmax; no RNN. So the composer sees a window of the last notes (16, say), not a recurrent state. The voice is a small dense network: pitch and loudness in, harmonic levels out.
2. **Train on the PC.** Keras, then TFLite INT8, then TinyMaix's converter (`.tmdl`).
3. **Port.** TinyMaix's C goes into `4.sw` (Apache-2.0, REUSE annotated). `tm_port.h`: `TM_ARCH_CPU`, `TM_OPT0`, `TM_GET_US` from `cycles()`, static buffers, no `malloc`. Its INT8 path still uses a few floats (scales): soft float from `-lgcc`, already linked, and measured.
4. **Fit the memories.** IMEM is 16 KB, DMEM 4 KB. TinyMaix's code at `-Os` is measured first: if it and the firmware do not fit in IMEM, that decides the rest. Weights go in SDRAM (8 MB), loaded from the SD card; activations in DMEM if they fit, else SDRAM.
5. **Measure.** Clocks per note (composer) and per sample (voice, budget 4,480).

### 2. MAC array and microTVM (AOT C)

1. **The MAC array in RTL.** Its registers in `csr.rdl` (PeakRDL): weights' and inputs' addresses, length, start, done, result. A block bench in `5.sim/3.blocks` checks it against a C model, in JanusHDL and Verilator.
2. **microTVM.** Removed from Apache TVM after v0.18.0, so the plan pins v0.18.0 in a Python venv on the PC. It only generates code. The AOT executor writes the models as plain C, with no runtime. BYOC sends each `dense` to one C function, `edusoc_mac_dense()`, the MAC array's driver.
3. **Fallback.** If v0.18.0 does not build or run: TinyMaix's dense kernel calls the same driver instead. The same hardware, less tooling.
4. **Compare.** The same models, three ways: TinyMaix on the CPU, AOT C on the CPU, AOT C with the MAC array. Clocks, code size, and the multipliers left for eduBOS5.

### 3. Verification

1. **Python is the reference.** The same INT8 inputs, the outputs equal bit for bit, on the PC (native C) and in the bench.
2. **Clocks** from `CPU=rtl` (exact) and `CPU=iss` (eduBOS5's timing model, faster). `CPU=native` runs on the PC: for logic and debugging, not for clocks.
3. **Hear it.** `make soc-sound` writes the voice to a `.wav`; the composer's notes print on the console.
4. **Then the board** (GW2AR-18): the same clocks, measured with `cycles()`.

-----------
#### End-of-Document
