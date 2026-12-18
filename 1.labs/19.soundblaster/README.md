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

**Two rules for our RTL, from step 2 on.** A flop gets its start value from its reset, never from an initial value. A memory up to 64 words deep goes to LUT RAM, however wide; a deeper one to block RAM, in both Gowin and Yosys. Part 4 shows [the memories](LAB_4---LogSineExp/README.md).

**`.ORIG.` in a file name** marks upstream's file, lightly changed (`channels.ORIG.sv`); "as is" counts upstream's files used unchanged. The lint waives `.ORIG.` files by name. Each part replaces some with blocks of ours; the goal is no `.ORIG.` left by the last part.

<table>
<tr><th><sub>Lab</sub></th><th><sub>Topic</sub></th><th><sub>What you learn</sub></th><th><sub>.ORIG. left</sub></th></tr>
<tr><td><sub><a href="LAB_1---PortAsIs/README.md">1</a></sub></td><td><sub>the port, as it is</sub></td><td><sub>someone else's core on our board; one clock for the chip's own rate; a golden model; the baseline: every difference, with a first explanation</sub></td><td><sub>none: all 31 files upstream, as is</sub></td></tr>
<tr><td><sub><a href="LAB_2---HostRegsTimers/README.md">2</a></sub></td><td><sub>the host bus, registers, timers</sub></td><td><sub>the YMF262's two-step writes; two register banks; the timers and their IRQ</sub></td><td><sub>2 (+ 20 as is)</sub></td></tr>
<tr><td><sub><a href="LAB_3---PhaseGen/README.md">3</a></sub></td><td><sub>the phase generator, vibrato</sub></td><td><sub>F-number, block and multiplier; a phase that adds a step, 36 times a sample</sub></td><td><sub>4 (+ 16 as is)</sub></td></tr>
<tr><td><sub><a href="LAB_4---LogSineExp/README.md">4</a></sub></td><td><sub>the log-sine and exponent tables</sub></td><td><sub>gain without a multiplier: add in the log domain, then one table; one ROM, shared in time</sub></td><td><sub>4 (+ 14 as is)</sub></td></tr>
<tr><td><sub><a href="LAB_5---Envelope/README.md">5</a></sub></td><td><sub>the envelope, KSL, KSR, tremolo</sub></td><td><sub>ADSR in decibels; rates that grow with the note</sub></td><td><sub>4 (+ 10 as is)</sub></td></tr>
<tr><td><sub><a href="LAB_6---Operator/README.md">6</a></sub></td><td><sub>the operator, FM, feedback, 4-op, rhythm</sub></td><td><sub>the operator's pipeline; the connections; five drums from three channels</sub></td><td><sub>2 (+ 8 as is)</sub></td></tr>
<tr><td><sub>7 (planned)</sub></td><td><sub>the channels, the mix, 49.716 kHz</sub></td><td><sub>four outputs, two sides, one clamp</sub></td><td><sub>0</sub></td></tr>
<tr><td><sub>8 (planned)</sub></td><td><sub>eduSOC</sub></td><td><sub>the CPU writes the registers; a VGM player from the microSD card; the sampled channel</sub></td><td><sub>0</sub></td></tr>
</table>

## Listen: part by part

Each part's bench writes the RTL's sound and Nuked-OPL3's for the same test tune (`TRACE=1`). Three WAVs a part, stereo, 49 716 Hz: the RTL, Nuked, and the difference × 256. The difference is silent where the two are bit-exact. Download them from the release [lab19-listen-2026-12-17](https://github.com/chili-chips/eduBOS5/releases/tag/lab19-listen-2026-12-17).

<table>
<tr><th><sub>Part</sub></th><th><sub>What changed</sub></th><th><sub>Differ from Nuked</sub></th><th><sub>Audible?</sub></th><th><sub>Listen</sub></th></tr>
<tr><td><sub>1</sub></td><td><sub>the port, as it is</sub></td><td><sub>197 909</sub></td><td><sub>the baseline</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_1-rtl.wav">RTL</a>, <a href="https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_1-nuked.wav">Nuked</a>, <a href="https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_1-diff.wav">diff</a></sub></td></tr>
<tr><td><sub>1 → 2</sub></td><td><sub>host bus, registers, timers; OPL2 volume</sub></td><td><sub>195 297</sub></td><td><sub>✅ the OPL2 section 6 dB quieter, as the chip</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_2-rtl.wav">RTL</a>, <a href="https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_2-nuked.wav">Nuked</a>, <a href="https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_2-diff.wav">diff</a></sub></td></tr>
<tr><td><sub>2 → 3</sub></td><td><sub>the phase generator</sub></td><td><sub>54 679</sub></td><td><sub>barely: every note's phase a step late</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_3-rtl.wav">RTL</a>, <a href="https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_3-nuked.wav">Nuked</a>, <a href="https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_3-diff.wav">diff</a></sub></td></tr>
<tr><td><sub>3 → 4</sub></td><td><sub>the tables</sub></td><td><sub>54 679</sub></td><td><sub>❌ none, by design: the same samples</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_4-rtl.wav">RTL</a>, <a href="https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_4-nuked.wav">Nuked</a>, <a href="https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_4-diff.wav">diff</a></sub></td></tr>
<tr><td><sub>4 → 5</sub></td><td><sub>the envelope</sub></td><td><sub>53 470</sub></td><td><sub>❌ a step a sample apart: the diff hears it, you don't</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_5-rtl.wav">RTL</a>, <a href="https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_5-nuked.wav">Nuked</a>, <a href="https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_5-diff.wav">diff</a></sub></td></tr>
<tr><td><sub>5 → 6</sub></td><td><sub>the operator, rhythm</sub></td><td><sub>48 513</sub></td><td><sub>✅ the drums: the left side exact; the right waits for the mix</sub></td><td><sub><a href="https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_6-rtl.wav">RTL</a>, <a href="https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_6-nuked.wav">Nuked</a>, <a href="https://github.com/chili-chips/eduBOS5/releases/download/lab19-listen-2026-12-17/lab19_6-diff.wav">diff</a></sub></td></tr>
<tr><td><sub>6 → 7 (planned)</sub></td><td><sub>the channels, the mix</sub></td><td><sub></sub></td><td><sub>✅ the mix, C and D</sub></td><td><sub></sub></td></tr>
</table>

On the board: `openFPGALoader -b tangnano20k LAB_<n>---*/1.gowin/impl/pnr/lab_19_<n>.fs`, one part after another.

## Tips: measuring fixes you can't hear

Most fixes here change a sample by one step, or a sample's timing by one. The ear misses them; these catch them:

1. **Count the mismatches.** `bash 2.sim/run-sim.sh` prints each section's count against Nuked-OPL3; `baseline.txt` holds them. A fix lowers a number; anything else fails the bench.
2. **Listen to the difference.** `python3 ../0.common/make_listen.py 2.sim/output/lab19_<n>.csv <n> out/` (after `TRACE=1`) writes the RTL − Nuked × 256. A one-step error becomes a loud tick.
3. **Go to the first mismatch.** The bench prints its sample and side. `WAVES=1 VSAMPLES=<a bit past it>` writes `tb_lab_19_<n>.fst`; open it in [WaveCrux](https://wavecrux.app) at that time (sample × 20.11 µs).
4. **Trace one operator.** A unit bench checks one block against Nuked's own variables through DPI-C: `tb_opl3_env` every operator's level every sample, `tb_opl3_wave` every input. Its first error names the sample and the slot.
5. **Look at the spectrum.** WaveCrux's Audio Waveform widget, or `numpy.fft.rfft` of the difference: SNR = 20 log10(rms(Nuked) / rms(diff)) in dB. A real fix raises it; exact is infinite.
6. **Check the level.** Peak and clipping per section (`max |d|` in the bench's table; `clipped` in its last lines). The OPL2 +6 dB of part 1 shows as a doubled peak.
7. **Find the clicks.** The largest sample-to-sample step at each key-on: `max(abs(numpy.diff(x)))` around it. A note that starts wrong shows here first.
8. **Time the envelope.** Attack and decay in samples: the first sample under level 0x100 and back over it, for the RTL and for Nuked. `tb_opl3_env` compares every level every sample, so a step a sample late fails it at once.
9. **On the board.** A logic analyzer on the I2S pins 54, 55, 56: fCAPZ (lab 5) or an external one. Decode I2S, save the samples, and compare them with the simulation's WAV.

## Verification and the golden model

**Verification** asks one question. Does the design do what it should, in every case that matters, before it is built? On an FPGA a mistake costs a rebuild. In a chip it costs months and millions. So designers spend as much time checking as designing, often more.

A bench needs to know the right answer. Three ways to get it:

<table>
<tr><th><sub>How the bench knows</sub></th><th><sub>Example in these labs</sub></th><th><sub>Good for</sub></th></tr>
<tr><td><sub>hand-written expected values</sub></td><td><sub>GPIO lab 0: "S2 let go: all six LEDs toggle at once, a step every 16 clocks"</sub></td><td><sub>small blocks, corner cases</sub></td></tr>
<tr><td><sub>properties: rules that must always hold</sub></td><td><sub>the RTC never goes backwards; lab 3's FSM writes only in the blanking</sub></td><td><sub>catching what no one thought to test</sub></td></tr>
<tr><td><sub>a <b>golden model</b>: a second, independent design of the same thing</sub></td><td><sub>the ISS against eduBOS5 (<a href="../06.CPU123">06.CPU123</a>, lab 11); Nuked-OPL3 against the OPL3 here</sub></td><td><sub>big designs, where no one can write the expected values by hand</sub></td></tr>
</table>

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

<table>
<tr><th><sub>What</sub></th><th><sub>Where</sub></th><th><sub>License</sub></th></tr>
<tr><td><sub>opl3_fpga, upstream commit <a href="https://github.com/gtaylormb/opl3_fpga/tree/93f8bcb">93f8bcb</a></sub></td><td><sub><a href="opl3_fpga"><code>opl3_fpga/</code></a></sub></td><td><sub>LGPL-3.0-or-later</sub></td></tr>
<tr><td><sub>Nuked-OPL3 1.8, commit <a href="https://github.com/nukeykt/Nuked-OPL3/tree/267ec68">267ec68</a>, the bench only</sub></td><td><sub><a href="0.common/nuked-opl3"><code>0.common/nuked-opl3/</code></a></sub></td><td><sub>LGPL-2.1-or-later</sub></td></tr>
<tr><td><sub>our glue, bench, scripts and music</sub></td><td><sub>everything else</sub></td><td><sub>BSD-3-Clause</sub></td></tr>
</table>

**Reference:** [openCologne, Advanced 4: Yamaha OPL3 FM Synth](https://github.com/chili-chips/openCologne/tree/main/4.Advanced--4--Yamaha-OPL3-FM-Synth): our port of the same design to Yosys and GateMate (sv2v), work in progress, with an external codec board. [carlosbravoa/opl3-tang20k](https://github.com/carlosbravoa/opl3-tang20k), by Carlos B ([@carlosbravoa](https://github.com/carlosbravoa)): another port to the Tang Nano 20K, a look-alike of the RetroWave OPL3 Express (USB, real YMF262). He found five accuracy bugs in opl3_fpga against Nuked-OPL3 and a real chip, and sent the fixes upstream as [opl3_fpga #53](https://github.com/gtaylormb/opl3_fpga/pull/53): vibrato depth, the tremolo slot and period, 4-op pan, and OPL2 volume. The first four are in the 93f8bcb we port; [part 2](LAB_2---HostRegsTimers/README.md) fixes the fifth ([opl3_fpga #57](https://github.com/gtaylormb/opl3_fpga/issues/57)).

[Next: Soundblaster lab 1: the port, as it is >](LAB_1---PortAsIs/README.md)<!-- nav -->

-----------
#### End-of-Document
