[< Prev: 18. Soundsprites: wave tables](../18.soundsprites/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: Soundblaster lab 1: the port, as it is >](LAB_1---PortAsIs/README.md)<!-- nav -->

# Soundblaster

The '90s Sound Blaster card, in the FPGA. It had two halves, and so does this lab. A Yamaha OPL3 (YMF262) FM synthesizer plays the music. A digital channel plays recorded sound: speech, explosions. Both sit on eduSOC's bus, mixed. You hear them through the Tang Nano 20K's own audio chip, the MAX98357A, as in [14.I2S_master](../14.I2S_master). No add-on board.

It brings the sound labs before it together:
- **operators added** to each other: additive synthesis, [17.soundmath-plus](../17.soundmath-plus);
- **operators modulating** each other: FM. One oscillator bends the phase of another, and the harmonics come from the modulation, not a filter. Lab 15 gave a taste of it ([modulation](../15.soundbeeps/LAB_7---EffectsAndTricks/README.md#modulation-fm-pm-am-for-both-sines)); here it is the whole instrument;
- **8 small wave tables** in ROM, one picked per operator, as in [18.soundsprites](../18.soundsprites);
- **recordings** on the sampled channel, as soundsprites play them.

**Hardware:**
- **FM:** a port of [gtaylormb/opl3_fpga](https://github.com/gtaylormb/opl3_fpga), a reverse-engineered OPL3 in SystemVerilog:
  - 36 operators share one datapath, in turn;
  - gain without multipliers: a log-sine table and an exponent table, as Yamaha did;
  - the original's odd sample rate: 14.31818 MHz / 288 = 49.716 kHz. The MAX98357A takes 8 to 96 kHz and needs no master clock;
  - the chip's register interface on eduSOC's bus;
- **sampled sound:** recordings streamed from the [SDRAM](../12.SDRAM) or the [microSD card](../13.solid-storage) through a FIFO. This was the Sound Blaster's "DSP" channel;
- **mixer:** the FM's two stereo halves summed (the MAX98357A is mono), plus the samples, clipped as in [16.soundmath-minus](../16.soundmath-minus); out over I2S.

**Software:** a player for VGM files from the microSD card. A VGM file is register writes with their timing. Sampled effects. Sound for [08.TetriSaraj-Bare](../08.TetriSaraj-Bare).

## The steps

Eight steps, each a page. Step 1 ports opl3_fpga as it is and measures it against the real chip. Steps 2 to 7 rebuild it block by block, in the house style, each checked against the same model. Step 8 puts it on eduSOC.

| Lab | Topic | What you learn |
|---|---|---|
| [1](LAB_1---PortAsIs/README.md) | the port, as it is | someone else's core on our board; one clock for the chip's own rate; a golden model; the baseline: every difference, with a first explanation |
| 2 (planned) | the host bus, registers, timers | the YMF262's two-step writes; two register banks; the timers and their IRQ |
| 3 (planned) | the phase generator, vibrato | F-number, block and multiplier; a phase that adds a step, 36 times a sample |
| 4 (planned) | the log-sine and exponent tables | gain without a multiplier: add in the log domain, then one table |
| 5 (planned) | the envelope, KSL, KSR, tremolo | ADSR in decibels; rates that grow with the note |
| 6 (planned) | the operator, FM, feedback, 4-op, rhythm | the operator's pipeline; the connections; five drums from three channels |
| 7 (planned) | the channels, the mix, 49.716 kHz | four outputs, two sides, one clamp |
| 8 (planned) | eduSOC | the CPU writes the registers; a VGM player from the microSD card; the sampled channel |

## Verification and the golden model

**Verification** asks one question. Does the design do what it should, in every case that matters, before it is built? On an FPGA a mistake costs a rebuild. In a chip it costs months and millions. So designers spend as much time checking as designing, often more.

A bench needs to know the right answer. Three ways to get it:

| How the bench knows | Example in these labs | Good for |
|---|---|---|
| hand-written expected values | GPIO lab 0: "S2 let go: all six LEDs toggle at once, a step every 16 clocks" | small blocks, corner cases |
| properties: rules that must always hold | the RTC never goes backwards; lab 3's FSM writes only in the blanking | catching what no one thought to test |
| a **golden model**: a second, independent design of the same thing | the ISS against eduBOS5 ([06.CPU123](../06.CPU123), lab 11); Nuked-OPL3 against the OPL3 here | big designs, where no one can write the expected values by hand |

**The golden model** is a trusted reference, written another way. It is usually in C: simpler, slower, without the hardware's tricks. The bench feeds both the same input and compares the outputs. When they differ, one of the two is wrong. The first difference points at the spot. A model is only worth something if it is right. It has to be checked against the real thing. And it has to come from somewhere else than the RTL, or both share the same mistake.

**Here:** [Nuked-OPL3](https://github.com/nukeykt/Nuked-OPL3) is a C model of the YMF262. Its author built it with the help of photographs of the real chip's die. Emulators use it as the most exact model there is. opl3_fpga was built from published analyses of the chip's math.

The two are not fully independent. Both use the same sine and exponent tables, read out of a decapped chip's ROM. A wrong value in those tables would pass unnoticed: a golden model catches only the mistakes it does not share. Everything else, the logic around the tables, was written twice, separately. That makes Nuked-OPL3 the right reference:
1. the bench plays the same register writes into the RTL and into Nuked-OPL3, the C code linked into the simulation;
2. each sample of the RTL is compared with Nuked-OPL3's. Both aim to be bit-exact, so the goal is an exact match, not "sounds about right". Every difference gets an explanation. The ones that are not bugs, a known shortcut of either model, are written down;
3. at the first mismatch the bench prints the time, the side and both values. Open the waveform there in [WaveCrux](https://wavecrux.app).

The same three steps check the CPU against the ISS. They will check any block that has a trusted model.

**Hear it in simulation:** the bench also writes a `.wav` file. You hear your RTL before you build a bitstream, as the HDMI visualizer lets you see it. The models: [`i2s_wav.sv`](../../5.sim/0.models/i2s_wav.sv), [`video_png.sv`](../../5.sim/0.models/video_png.sv).

**The real-life concept:** FM synthesis; one datapath time-shared over many channels; how 1990s chip designers saved silicon; checking hardware against a reference model.

**Licenses:**

| What | Where | License |
|---|---|---|
| opl3_fpga, upstream commit [93f8bcb](https://github.com/gtaylormb/opl3_fpga/tree/93f8bcb) | [`opl3_fpga/`](opl3_fpga) | LGPL-3.0-or-later |
| Nuked-OPL3 1.8, commit [267ec68](https://github.com/nukeykt/Nuked-OPL3/tree/267ec68), the bench only | [`0.common/nuked-opl3/`](0.common/nuked-opl3) | LGPL-2.1-or-later |
| our glue, bench, scripts and music | everything else | BSD-3-Clause |

**Reference:** [openCologne, Advanced 4: Yamaha OPL3 FM Synth](https://github.com/chili-chips/openCologne/tree/main/4.Advanced--4--Yamaha-OPL3-FM-Synth): our port of the same design to Yosys and GateMate (sv2v), work in progress, with an external codec board. [carlosbravoa/opl3-tang20k](https://github.com/carlosbravoa/opl3-tang20k): another port to the Tang Nano 20K.

[Next: Soundblaster lab 1: the port, as it is >](LAB_1---PortAsIs/README.md)<!-- nav -->

-----------
#### End-of-Document
