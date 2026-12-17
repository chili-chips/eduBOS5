[< Prev: 18. Soundsprites: wave tables](../18.soundsprites/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: 20. Videosprites >](../20.videosprites/README.md)<!-- nav -->

# Soundblaster (planned)

The '90s Sound Blaster card in the FPGA. It had two halves, and so does this lab: a Yamaha OPL3 (YMF262) FM synthesizer for music, and a digital channel that plays recorded sound (speech, explosions). Both on eduSOC's bus, mixed, and heard through the Tang Nano 20K's own audio chip, the MAX98357A (an I2S DAC with a class-D amplifier), as in [14.I2S_master](../14.I2S_master). No add-on board.

It brings the sound labs before it together. Its operators can be added (additive, [17.soundmath-plus](../17.soundmath-plus)) or modulate each other (FM: one oscillator bends the phase of another, and harmonics come from the modulation instead of a filter; lab 15 gave a taste of it, [modulation](../15.soundbeeps/LAB_7---EffectsAndTricks/README.md#modulation-fm-pm-am-for-both-sines), here it is the whole instrument), and each picks its wave from 8 small tables in ROM (wave tables, [18.soundsprites](../18.soundsprites)). Its sampled channel plays recordings, as soundsprites do.

**Hardware:**
- **FM:** a port of [gtaylormb/opl3_fpga](https://github.com/gtaylormb/opl3_fpga), a reverse-engineered OPL3 in SystemVerilog:
  - 36 operators time-shared by one datapath: about 8 clocks per operator per sample;
  - gain without multipliers: a log-sine table plus an exponent table, as Yamaha did;
  - the original's odd sample rate: 14.31818 MHz / 288 = 49.716 kHz (the MAX98357A takes 8 to 96 kHz and needs no master clock);
  - the chip's register interface on eduSOC's bus;
- **sampled sound:** recorded samples streamed from the [SDRAM](../12.SDRAM) or the [microSD card](../13.solid-storage) through a FIFO, the Sound Blaster's "DSP" channel;
- **mixer:** FM (its two stereo halves summed: the MAX98357A is mono) plus samples, with clipping ([16.soundmath-minus](../16.soundmath-minus)), out over I2S.

**Software:** a player for VGM files (register writes with their timing, captured from real games) from the microSD card; sampled effects; sound for [08.TetriSaraj-Bare](../08.TetriSaraj-Bare).

## Verification and the golden model

**Verification** answers one question: does the design do what it should, in every case that matters, before it is built? On an FPGA a mistake costs a rebuild; in a chip it costs months and millions. So designers spend as much time checking as designing, often more.

A bench needs to know the right answer. Three ways to get it:

| How the bench knows | Example in these labs | Good for |
|---|---|---|
| hand-written expected values | GPIO lab 0: "S2 let go: all six LEDs toggle at once, a step every 16 clocks" | small blocks, corner cases |
| properties: rules that must always hold | the RTC never goes backwards; lab 3's FSM writes only in the blanking | catching what no one thought to test |
| a **golden model**: a second, independent design of the same thing | the ISS against eduBOS5 ([06.CPU123](../06.CPU123), lab 11); Nuked-OPL3 against the OPL3 here | big designs, where no one can write the expected values by hand |

**The golden model** is a trusted reference, written differently: usually in C, simpler, slower, without the hardware's tricks. The bench feeds both the same input and compares the outputs. When they differ, one of the two is wrong, and the first difference points at the spot. The model is only worth something if it is right: it has to be checked against the real thing, and it has to come from somewhere else than the RTL, or both share the same mistake.

**Here:** [Nuked-OPL3](https://github.com/nukeykt/Nuked-OPL3) is a C model of the YMF262 that its author built with the help of photographs of the real chip's die; emulators use it as the most exact model there is. opl3_fpga was built from published analyses of the chip's math. The two are not fully independent: both use the same sine and exponent tables, read out of a decapped chip's ROM. So a wrong value in those tables would pass unnoticed: a golden model catches only the mistakes it does not share. Everything else, the logic around the tables, was written twice, separately. That makes Nuked-OPL3 the right reference:
1. the bench plays the same register writes (a VGM file) into the RTL and into Nuked-OPL3, the C code linked into the Verilator simulation;
2. each sample from the RTL is compared with Nuked-OPL3's: both aim to be bit-exact, so the goal is an exact match, not "sounds about right"; every difference gets an explanation, and the ones that are not bugs (a known shortcut of either model) are written down;
3. on the first mismatch the bench stops and prints the time, the channel and both values: open the waveform there in [WaveCrux](https://wavecrux.app).

The same three steps check the CPU with the ISS, and they will check any block that has a trusted model.

**Hear it in simulation:** the bench also writes a `.wav` file, so you hear your RTL before building a bitstream, as the HDMI visualizer lets you see it. The models: [`i2s_wav.sv`](../../5.sim/0.models/i2s_wav.sv), [`video_png.sv`](../../5.sim/0.models/video_png.sv).

**The real-life concept:** FM synthesis; time-sharing one datapath over many channels; how 1990s chip designers saved silicon; checking hardware against a reference model.

**Licenses:** opl3_fpga is LGPL-3.0: its files stay in a folder of their own, with that license. Nuked-OPL3 (LGPL-2.1) is used in the bench only. Our glue, bench and software are BSD-3-Clause.

**Reference:** [openCologne, Advanced 4: Yamaha OPL3 FM Synth](https://github.com/chili-chips/openCologne/tree/main/4.Advanced--4--Yamaha-OPL3-FM-Synth): our port of the same design to Yosys and GateMate (sv2v), work in progress, with an external codec board.

[Next: 20. Videosprites >](../20.videosprites/README.md)<!-- nav -->

-----------
#### End-of-Document
