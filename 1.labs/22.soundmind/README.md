[< Prev: 21. TetriSaraj, the full game](../21.TetriSaraj-Full/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# Soundmind: music by machine learning (planned)

The sound labs so far made the sound; the notes came from MIDI files people wrote. Here small neural networks do two jobs on eduSOC: one **composes**, the other **voices**. Each runs first as C on eduBOS5, measured in CPU clocks, then on a multiply-accumulate (MAC) array in RTL, measured again: the same before and after as in the other sound labs ([lab 08](../08.TetriSaraj-Bare/README.md#the-sound-in-clocks)).

<div align="center">
  <img alt="No score: the tune is made on the spot. On the PC, once: the sevdalinka MIDI library trains a small network in Python, and its weights, thousands of 8-bit integers, go into block RAM. On eduSOC, live: from the notes so far, the composer, C on eduBOS5 then a MAC array in RTL, computes the odds of each next pitch; one is drawn by chance, appended to the notes, and played on the earlier synths, voiced by a second network with a real instrument's timbre" width="100%" src="0.doc/lab22-no-score.png">
</div>

**ML composes.** A small sequence model learns the style of the sevdalinka MIDI library ([`0.data/sevdah-melodies`](0.data/sevdah-melodies)) and writes new tunes in it, note by note: from the notes so far, the odds of each next pitch and length, then one drawn by chance. Trained on the PC (Python); its weights, as 8-bit integers, go into eduSOC. Each tune it writes plays on the earlier synths: the square wave (8), oscillators and envelopes (15), filters (16), sines (17), FM (19).

**ML voices.** A small network in the style of DDSP (differentiable digital signal processing, Google Magenta, 2020) maps a note's pitch and loudness to the levels of the harmonics of [lab 17](../17.soundmath-plus)'s additive synth. Trained on a recording of a real instrument (a saz, an accordion, a violin, under a free licence), it gives the synth that instrument's timbre. The network computes only a few dozen numbers every few milliseconds; the synth makes the samples.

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

**Tools** (December 2026): Python 3.14, PyTorch 2.16 (CPU), NumPy, mido 1.3.3 (MIDI), emlearn 0.23.2, TFLite Micro `main` at `0afb6241`. [CFU Playground](https://github.com/google/CFU-Playground) (Google) is the reference for steps 4 and 5.

### 0. Markov chain

The sevdalinka library ([`0.data/sevdah-melodies`](0.data/sevdah-melodies)), read with mido, counted in Python: how often each pitch and length follows the last two. The table goes into C; the composer draws from it. About 20 lines on eduBOS5. Every network below must sound better than this, or it is not worth its clocks.

### 1. Our int8 C

1. **The composer:** a dense network on a window of the last 16 notes (pitch and length), out the odds of the next pitch and length; softmax, then one drawn by chance. A window, not a recurrent state: a dense layer is all the hardware has to do.
2. **The voice:** pitch and loudness in, the levels of lab 17's harmonics out. Like DDSP, it runs once a frame (4 ms, 96 samples: 432,000 clocks), not once a sample; the synth makes the samples between.
3. **Training:** PyTorch on the PC, in float. Each layer's size comes from a sweep: 1 to 3 hidden layers of 16 to 128 units, scored against the budget; the composer in bits a note, as `markov.py eval` scores the chain.
4. **Quantization, as in industry:** weights and activations int8, sums int32; each layer's float scale becomes an int32 multiply and a shift, the scheme of TFLite, ONNX and most NPUs. No floats, no division on the chip. A Python copy of the int8 model, in NumPy, is the reference, equal to the C bit for bit.
5. **Export:** a Python script writes the weights as C arrays, as [`mid2c.py`](../../4.sw/music/mid2c.py) writes the songs.
6. **Memories:** IMEM is 16 KB, DMEM 4 KB. The weights go in SDRAM, loaded from the SD card; the activations, a few hundred bytes, in DMEM.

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
