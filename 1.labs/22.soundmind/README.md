[< Prev: 21. TetriSaraj, the full game](../21.TetriSaraj-Full/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# Soundmind: music by machine learning (planned)

The sound labs so far made the sound; the notes came from MIDI files people wrote. Here small neural networks do two jobs on eduSOC: one **composes**, the other **voices**. Each runs first as C on eduBOS5, measured in CPU clocks, then on a multiply-accumulate (MAC) array in RTL, measured again: the same before and after as in the other sound labs ([lab 08](../08.TetriSaraj-Bare/README.md#the-sound-in-clocks)).

<div align="center">
  <img alt="No score: the tune is made on the spot. On the PC, once: the sevdalinka MIDI library trains a small network in Python, and its weights, thousands of 8-bit integers, go into block RAM. On eduSOC, live: from the notes so far, the composer, C on eduBOS5 then a MAC array in RTL, computes the odds of each next pitch; one is drawn by chance, appended to the notes, and played on the earlier synths, voiced by a second network with a real instrument's timbre" width="100%" src="0.doc/lab22-no-score.png">
</div>

**ML composes.** A small sequence model learns the style of the sevdalinka MIDI library ([`0.data/sevdah-melodies`](0.data/sevdah-melodies)) and writes new tunes in it, note by note: from the notes so far, the odds of each next pitch and length, then one drawn by chance. Trained on the PC (Python); its weights, as 8-bit integers, go into eduSOC. Each tune it writes plays on the earlier synths: the square wave (8), oscillators and envelopes (15), filters (16), sines (17), FM (19).

**ML voices.** A small network in the style of DDSP (differentiable digital signal processing, Google Magenta, 2020) maps a note's pitch and loudness to the levels of the harmonics of [lab 17](../17.soundmath-plus)'s additive synth. Trained on a recording of a real instrument (a saz, an accordion, a violin, a clarinet, a singer; under free licences), it gives the synth that instrument's timbre. The network computes only a few dozen numbers every few milliseconds; the synth makes the samples.

**Training data** ([`0.data`](0.data)), all under free licences, as 24 kHz FLAC ([`prep.sh`](0.data/prep.sh)):

| Folder | What | For |
|---|---|---|
| [`sevdah-melodies`](0.data/sevdah-melodies) | Bosnian sevdalinkas as MIDI, from the Kuhač and Kuba prints | the composer |
| [`accordion`](0.data/accordion) | single notes, held, soft to loud | the voice |
| [`saz`](0.data/saz) | saz, bağlama, šargija: single notes and playing | the voice |
| [`violin`](0.data/violin) | held notes F#3 to C7, soft to forte, and two solos | the voice |
| [`clarinet`](0.data/clarinet) | held notes D3 to F#6, and two solos | the voice |
| [`voice`](0.data/voice) | a mezzo-soprano and a baritone: long vowels, slow scales | the voice |
| [`def`](0.data/def) | frame drum hits and rhythms | later: noise, not harmonics |

**Hardware:**
- **a MAC array:** multipliers and adders that run the networks' layers, many products a clock; weights in block RAM, the activations in registers;
- **its budget:** the GW2AR-18 has 48 multipliers of 18 x 18 bits (eduBOS5's RV32M takes some); the models are sized to fit: thousands of weights, not millions;
- **8-bit integers** instead of floating point: what the networks lose by it, measured against the PC's float version.

**Software:** the two models in C, the same code on the PC (to check against Python) and on eduBOS5; the MAC array's driver; a "compose" key in TetriSaraj.

**Measured:** per note for the composer (a note lasts 75 ms or more: 8 million clocks), per frame for the voice (4 ms: 432,000 clocks): in software, then with the MAC array.

**The real-life concept:** inference on a small chip (TinyML): quantized weights, multiply-accumulate as the one operation that matters, and an accelerator sized to its budget of multipliers, memory and clocks.

## Plan

Our own C first, then hardware, with libraries only to compare against. The models are small enough that the code stays readable: a dense layer is about 30 lines of C, and that inner loop is what the hardware replaces.

| Step | What | Answers |
|---|---|---|
| 0 | a Markov chain composer | what plain note statistics already do |
| 1 | the two networks in our own int8 C | clocks a note and a frame on eduBOS5, in software |
| 2 | the same models in [emlearn](https://github.com/emlearn/emlearn) and [TFLite Micro](https://github.com/tensorflow/tflite-micro) | how our C compares with a small library and with the industry's runtime |
| 3 | a MAC array, through the CSR | the speed-up of a coprocessor |
| 4 | the same MAC as a RISC-V `custom-0` instruction | coprocessor or instruction: which wins, and why |
| 5 | TFLite Micro on our MAC: its dense-layer kernel swapped for ours | how a chip vendor accelerates the industry's runtime |

**Tools** (December 2026): Python 3.14, PyTorch 2.16 (CPU), NumPy, mido 1.3.3 (MIDI), soundfile 0.14 (FLAC), ffmpeg (for [`prep.sh`](0.data/prep.sh)), emlearn 0.23.2, TFLite Micro `main` at `0afb6241`. [CFU Playground](https://github.com/google/CFU-Playground) (Google) is the reference for steps 4 and 5.

### 0. Markov chain

[`markov.py`](LAB_0---MarkovChain/markov.py) (Python, stdlib only) reads the melodies ([`0.data/sevdah-melodies`](0.data/sevdah-melodies)) with our MIDI reader, [`mid2c.py`](../../4.sw/music/mid2c.py), and counts how often each pitch and length follows the last two. The table goes into C ([`markov_table.h`](../../4.sw/examples/markov_table.h)); the composer, [`markov.c`](../../4.sw/examples/markov.c), draws from it. Every network below must sound better than this, or it is not worth its clocks.

```sh
python3 LAB_0---MarkovChain/markov.py table      # the C table from the melodies
python3 LAB_0---MarkovChain/markov.py tune 3     # what the chip composes from seed 3
python3 LAB_0---MarkovChain/markov.py eval       # bits a note, on songs it has not seen
bash LAB_0---MarkovChain/2.sim/run-sim.sh        # firmware on eduSOC (Verilator) = markov.py, note for note
```

**Result:** 58 melodies, 2618 notes; the table is 3496 bytes. About 600 clocks a note on eduBOS5. On a song it has not seen, it needs 3.02 bits a pitch and 1.70 a length (a blind guess: 4.39 and 2.81). With one note of memory instead of two, the pitch is 2.92 bits: 58 songs are too few for two notes of memory, the networks' first target.

### 1. Our int8 C

1. **The composer:** a dense network on a window of the last notes (pitch and length), out the odds of the next pitch and length; one drawn by chance. A window, not a recurrent state: a dense layer is all the hardware has to do. Each code first becomes a small vector of numbers, the same at every place in the window, so 54 songs are enough to learn it.
2. **The voice:** pitch and loudness in, the levels of lab 17's harmonics out. Like DDSP, it runs once a frame (4 ms, 96 samples: 432,000 clocks), not once a sample; the synth makes the samples between.
3. **Training:** PyTorch on the PC, in float. Each layer's size comes from a sweep: 1 to 3 hidden layers of 16 to 128 units, scored against the budget; the composer in bits a note, as `markov.py eval` scores the chain.
4. **Quantization, as in industry:** weights and activations int8, sums int32; each layer's float scale becomes an int32 multiply and a shift, the scheme of TFLite, ONNX and most NPUs. No floats, no division on the chip. A Python copy of the int8 model, in NumPy, is the reference, equal to the C bit for bit.
5. **Export:** a Python script writes the weights as C arrays, as [`mid2c.py`](../../4.sw/music/mid2c.py) writes the songs.
6. **Memories:** IMEM is 16 KB, DMEM 4 KB. The composer's weights fit in IMEM with the code; the voice's, if larger, go in SDRAM, loaded from the SD card. The activations, a few hundred bytes, are in DMEM.

The composer, [`composer.py`](LAB_1---Int8C/composer.py) (PyTorch) and [`quant.py`](LAB_1---Int8C/quant.py) (its int8 twin, NumPy), to [`composer_table.h`](../../4.sw/examples/composer_table.h) and [`composer.c`](../../4.sw/examples/composer.c):

```sh
python3 LAB_1---Int8C/composer.py sweep-embed  # window and layer sizes, bits a note on songs never seen
python3 LAB_1---Int8C/composer.py train        # the chosen size on all songs: composer.pt
python3 LAB_1---Int8C/quant.py eval            # bits a note, float and int8
python3 LAB_1---Int8C/quant.py table           # the C tables
python3 LAB_1---Int8C/quant.py tune 3          # what the chip composes from seed 3
bash LAB_1---Int8C/2.sim/run-sim.sh            # firmware on eduSOC (Verilator) = quant.py, note for note
```

**Result (the composer):** the last 4 notes, each code a vector of 8 numbers, 32 ReLU units: 3310 weights to train; on the chip 4800 int8 weights (the vectors folded into the first layer) and 62 int32 biases. On songs it has not seen: 2.94 bits a pitch and 1.74 a length; the Markov chain, on the same 54 songs, needs 3.08 and 1.68. A longer window or more layers guess worse: 54 songs are too few. int8 costs nothing: 2.028 bits against 2.029 in float, on the songs it learned. On eduBOS5: about 46,500 clocks a note, where the Markov chain needs 600. Most of it is the output layer's 960 multiplies on RV32M; a note lasts 75 ms or more (8 million clocks), so the CPU still has time to spare. These clocks are the "before" of the MAC array (steps 3 and 4).

The voice, [`harmonics.py`](LAB_1---Int8C/harmonics.py) (each recording's frames: the pitch by YIN, the loudness, the 32 harmonics), [`voice.py`](LAB_1---Int8C/voice.py) (PyTorch) and [`vquant.py`](LAB_1---Int8C/vquant.py) (its int8 twin), to [`voice_table.h`](../../4.sw/examples/voice_table.h) and [`voice.c`](../../4.sw/examples/voice.c):

```sh
python3 LAB_1---Int8C/voice.py sweep clarinet   # baselines and sizes, dB off on recordings never seen
python3 LAB_1---Int8C/voice.py train clarinet   # the chosen size: voice.pt
python3 LAB_1---Int8C/vquant.py eval            # what int8 costs
python3 LAB_1---Int8C/vquant.py table           # the C tables
bash LAB_1---Int8C/2.sim/run-voice.sh           # firmware on eduSOC = vquant.py, gain for gain
```

**Result (the voice):** a note and its loudness in, the gains of lab 17's 32 partials out, every 4 ms. Off by, in dB, on the harmonics heard, on recordings it has not seen:

| Model | Clarinet (35 recordings) | Accordion (18) |
|---|---|---|
| one average spectrum, 32 numbers | 12.2 | 21.5 |
| a spectrum a semitone, a table | 8.6 (960 numbers) | 19.4 (1824) |
| network, 2 hidden layers of 16 | **6.0** (1024 weights) | 18.6 (752, one layer) |

Table or network: the clarinet's timbre changes smoothly with pitch and loudness, and the network fills in what the recordings leave out. The accordion has a reed for every note, so its timbre jumps from one note to the next: the table follows that just as well, and the network wins only when its pitch input is given as sines and cosines at several scales (Fourier features). The network is the clarinet's: 1664 int8 weights on the chip (the note's sines and cosines folded into a row a note) and one 129-byte table that turns each output into a gain. int8 costs 0.62 dB, with a scale for each output (per channel, as TFLite); one scale for a whole layer cost 2.3 dB. On eduBOS5: 30,627 clocks a frame, 0.28 ms of the 4 ms at 108 MHz.

### 2. emlearn and TFLite Micro

The same trained models through both, on eduBOS5:

- **emlearn** (MIT): dense layers to plain C, with a fixed-point version; it takes the weights as arrays, so PyTorch's go in directly.
- **TFLite Micro** (Apache-2.0, Google; now LiteRT for Microcontrollers): the int8 runtime industry ships, in C++. The model goes PyTorch to TFLite through [LiteRT Torch](https://github.com/google-ai-edge/litert-torch) (v0.12.0).

Each is measured for clocks, code size (does it fit IMEM beside the firmware?) and outputs against ours. If one does not fit in 16 KB, that is a result too.

### 3. MAC array, through the CSR

1. **RTL:** N multipliers of 8 x 8 bits and an adder tree, int32 sums; it reads weights from SDRAM or block RAM, inputs from its own buffer. N is sized to the GW2AR-18's 48 DSP multipliers, minus RV32M's.
2. **Registers** in `csr.rdl` (PeakRDL): addresses, length, shift, start, done, result. The driver is one function, `mac_dense()`, called where step 1's inner loop was.
3. **Block bench** in [`5.sim/3.blocks`](../../5.sim/3.blocks), against the NumPy model, in JanusHDL and Verilator.

### 4. The same MAC as an instruction

eduBOS5 gets an option, a `custom-0` instruction: 4 int8 products added to a register, in the pipeline, no bus. CFU Playground does this for VexRiscv; here it is eduBOS5's own. The core halts on unknown instructions today, so the option also teaches how a CPU is extended: the decoder, the hazards, and what riscv-formal must be told about an opcode the ISA does not define.

Then the comparison the lab is for: the same layer, through the CSR (step 3) and as an instruction (step 4), in clocks and in LUTs.

### 5. TFLite Micro on our MAC

Chip vendors do not rewrite TFLite Micro; they replace a few of its kernels with their own, in a folder of optimized kernels the build picks: Arm's CMSIS-NN and Cadence's Xtensa work this way. Here the kernel is `FullyConnected`, and ours calls step 3's `mac_dense()` or step 4's instruction. The model, the interpreter and the outputs stay the same, bit for bit; only the clocks change. It needs step 2's TFLite Micro build to run, in a larger IMEM if it does not fit 16 KB.

### Verification, at every step

1. **Bit for bit:** NumPy's int8 model, the C on the PC (`CPU=native`) and the C in the bench give the same outputs for the same inputs.
2. **Clocks** from `CPU=rtl` (exact) and `CPU=iss` (eduBOS5's timing model, faster); `CPU=native` runs on the PC, so it has no clocks of eduBOS5.
3. **Hear it:** `make soc-sound` writes the voice to a `.wav`; the composer's notes print on the console and play on the earlier synths.
4. **The board:** the same clocks, measured with `cycles()`.

-----------
#### End-of-Document
