[< Prev: Soundsprites lab 5: table tricks](../18.soundsprites/LAB_5---TableTricks/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: Soundblaster lab 1: the port, as it is >](LAB_1---PortAsIs/README.md)<!-- nav -->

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
- **sampled sound:** recordings from the [microSD card](../13.solid-storage), kept in the [SDRAM](../12.SDRAM), brought to a small FIFO by DMA, as a PC's 8237 did. This was the Sound Blaster's "DSP" channel;
- **mixer:** the card's CT1345: FM, the samples and the PC speaker, each scaled, then clipped as in [16.soundmath-minus](../16.soundmath-minus); out over I2S. (Parts 1 to 7 play the FM alone, its two sides summed to mono.)

**Software:** a MIDI player from the microSD card, on a free patch bank; a player for VGM files, register writes with their timing. Sampled effects. And [TetriSaraj with a Sound Blaster](LAB_9---TetriSaraj/README.md): the game of [lab 8](../08.TetriSaraj-Bare), its music on the OPL3, its effects through the DSP.

<div align="center">
  <img alt="Where the steps lead, part 8: eduBOS5 runs the player; io_split gives the card page 5. sb_card (2.rtl/1.lib/audio/sb) holds sb_fm (part 11's small OPL3, opl3.CHILI), sb_dsp (DSP 3.02 and its DAC), isa_dma (the 8237, reading the SDRAM) and sb_mixer (the CT1345), with ports 20 (IRQ 5) and 80 (POST). i2s_audio sends the mix to the MAX98357A at 49 632 Hz. The bench checks the OPL3 against Nuked-OPL3, the writes against a Python twin, the DMA bytes and every I2S frame" width="100%" src="0.doc/lab19-soc.png">
</div>

**Final versions:** part 11's OPL3 in [`2.rtl/1.lib/audio/opl3.CHILI`](../../2.rtl/1.lib/audio/opl3.CHILI/README.md), the card in [`2.rtl/1.lib/audio/sb`](../../2.rtl/1.lib/audio/README.md#sound-blaster-lab-19), `io_split` and `sdram_arb` in [`2.rtl/3.eduSOC`](../../2.rtl/3.eduSOC).

## The steps

Twelve steps, each a page. Step 1 ports opl3_fpga as it is and measures it against Nuked-OPL3, a C model of the real chip. Steps 2 to 7 rebuild it block by block, in the house style, each checked against the same model. Step 8 puts it on eduSOC. Step 9 plays TetriSaraj on it. Step 10 gives it its own clock. Steps 11 and 12 make it small: one datapath for all 36 operators, then serial arithmetic.

**Two rules for our RTL, from step 2 on.** A flop gets its start value from its reset, never from an initial value. One reset everywhere: `srst_n`, active low, asynchronous in every flop. It works with no clock, and `opl3_pll` releases it in step with the clock. A memory up to 64 words deep goes to LUT RAM, however wide; a deeper one to block RAM, in both Gowin and Yosys. Part 4 shows [the memories](LAB_4---LogSineExp/README.md).

**Upstream's changed files** keep upstream's name (`channels.sv`) and list each change, dated, in their header; "as is" counts upstream's files used unchanged, in [`opl3_fpga/`](opl3_fpga). A changed file follows our rules: the lint checks it in full, and it takes `srst_n`. Upstream's blocks used as is keep their synchronous reset; a flop makes it from `srst_n`. Each part replaces some with blocks of ours; by part 7 only the package, `opl3_pkg.sv`, is left.

<table>
<tr><th><sub>Lab</sub></th><th><sub>Topic</sub></th><th><sub>What you learn</sub></th><th><sub>upstream, changed</sub></th></tr>
<tr><td><sub><a href="LAB_1---PortAsIs/README.md">1</a></sub></td><td><sub>the port, as it is</sub></td><td><sub>someone else's core on our board; one clock for the chip's own rate; a golden model; the baseline: every difference, with a first explanation</sub></td><td><sub>none: all 31 files upstream, as is</sub></td></tr>
<tr><td><sub><a href="LAB_2---HostRegsTimers/README.md">2</a></sub></td><td><sub>the host bus, registers, timers</sub></td><td><sub>the YMF262's two-step writes; two register banks; the timers and their IRQ</sub></td><td><sub>3 (+ 18 as is)</sub></td></tr>
<tr><td><sub><a href="LAB_3---PhaseGen/README.md">3</a></sub></td><td><sub>the phase generator, vibrato</sub></td><td><sub>F-number, block and multiplier; a phase that adds a step, 36 times a sample</sub></td><td><sub>4 (+ 15 as is)</sub></td></tr>
<tr><td><sub><a href="LAB_4---LogSineExp/README.md">4</a></sub></td><td><sub>the log-sine and exponent tables</sub></td><td><sub>gain without a multiplier: add in the log domain, then one table; one ROM, shared in time</sub></td><td><sub>4 (+ 13 as is)</sub></td></tr>
<tr><td><sub><a href="LAB_5---Envelope/README.md">5</a></sub></td><td><sub>the envelope, KSL, KSR, tremolo</sub></td><td><sub>ADSR in decibels; rates that grow with the note</sub></td><td><sub>4 (+ 9 as is)</sub></td></tr>
<tr><td><sub><a href="LAB_6---Operator/README.md">6</a></sub></td><td><sub>the operator, FM, feedback, 4-op, rhythm</sub></td><td><sub>the operator's pipeline; the connections; five drums from three channels</sub></td><td><sub>2 (+ 7 as is)</sub></td></tr>
<tr><td><sub><a href="LAB_7---Mix/README.md">7</a></sub></td><td><sub>the channels, the mix, 49.716 kHz</sub></td><td><sub>registers by slot; four outputs, each clamped; the chip reads each side at its own slot</sub></td><td><sub>none (+ 1 as is)</sub></td></tr>
<tr><td><sub><a href="LAB_8---eduSOC/README.md">8</a></sub></td><td><sub>eduSOC: a Sound Blaster Pro 2</sub></td><td><sub>the PC's ports on a RISC-V; the DSP, its DMA and rate; a mixer: scaling, clipping; a MIDI player from the microSD card, a VGM player</sub></td><td><sub>none (+ 1 as is)</sub></td></tr>
<tr><td><sub><a href="LAB_9---TetriSaraj/README.md">9</a></sub></td><td><sub>TetriSaraj with a Sound Blaster</sub></td><td><sub>a game's sound as DOS games did it: FM music a note at a time, recorded effects by DMA, a mixer that ducks the music; no samples for the CPU</sub></td><td><sub>none (+ 1 as is)</sub></td></tr>
<tr><td><sub><a href="LAB_10---ExactClock/README.md">10</a></sub></td><td><sub>the exact clock</sub></td><td><sub>the board's MS5351M at the chip's own clock: exactly 49 716 Hz; a fractional PLL; a clock-domain crossing</sub></td><td><sub>none (+ 1 as is)</sub></td></tr>
<tr><td><sub><a href="LAB_11---SmallChip/README.md">11</a></sub></td><td><sub>the small OPL3</sub></td><td><sub>one datapath, 4 steps a slot; registers and state in block RAM; one adder, one table port, one multiplier; still bit-exact</sub></td><td><sub>none (+ 1 as is)</sub></td></tr>
<tr><td><sub><a href="LAB_12---SmallestChip/README.md">12</a></sub></td><td><sub>the smallest OPL3</sub></td><td><sub>byte-serial: one 8-bit adder, 51 clocks a slot; operands in LUT RAM, a step table; a write log, a sample later; still bit-exact, at 108 MHz</sub></td><td><sub>none (+ 1 as is)</sub></td></tr>
</table>

## Listen: part by part

Each part's bench writes the RTL's sound and Nuked-OPL3's for the same test tune (`TRACE=1`); part 8's for the firmware's songs. Three videos a part, stereo, 49 716 Hz: the RTL, Nuked, and the difference × 256. The difference is silent where the two are bit-exact. Each part's page plays them, in its Listen section.

<table>
<tr><th><sub>Part</sub></th><th><sub>What changed</sub></th><th><sub>Differ from Nuked</sub></th><th><sub>Audible?</sub></th><th><sub>Listen</sub></th></tr>
<tr><td><sub>1</sub></td><td><sub>the port, as it is</sub></td><td><sub>197 909</sub></td><td><sub>the baseline</sub></td><td><sub><a href="LAB_1---PortAsIs/README.md#listen">RTL, Nuked, diff</a></sub></td></tr>
<tr><td><sub>1 → 2</sub></td><td><sub>host bus, registers, timers; OPL2 volume</sub></td><td><sub>195 297</sub></td><td><sub>✅ the OPL2 section 6 dB quieter, as the chip</sub></td><td><sub><a href="LAB_2---HostRegsTimers/README.md#listen">RTL, Nuked, diff</a></sub></td></tr>
<tr><td><sub>2 → 3</sub></td><td><sub>the phase generator</sub></td><td><sub>54 679</sub></td><td><sub>barely: every note's phase a step late</sub></td><td><sub><a href="LAB_3---PhaseGen/README.md#listen">RTL, Nuked, diff</a></sub></td></tr>
<tr><td><sub>3 → 4</sub></td><td><sub>the tables</sub></td><td><sub>54 679</sub></td><td><sub>❌ none, by design: the same samples</sub></td><td><sub><a href="LAB_4---LogSineExp/README.md#listen">RTL, Nuked, diff</a></sub></td></tr>
<tr><td><sub>4 → 5</sub></td><td><sub>the envelope</sub></td><td><sub>53 470</sub></td><td><sub>❌ a step a sample apart: the diff hears it, you don't</sub></td><td><sub><a href="LAB_5---Envelope/README.md#listen">RTL, Nuked, diff</a></sub></td></tr>
<tr><td><sub>5 → 6</sub></td><td><sub>the operator, rhythm</sub></td><td><sub>48 513</sub></td><td><sub>✅ the drums: the left side exact; the right waits for the mix</sub></td><td><sub><a href="LAB_6---Operator/README.md#listen">RTL, Nuked, diff</a></sub></td></tr>
<tr><td><sub>6 → 7</sub></td><td><sub>the channels, the mix</sub></td><td><sub>0</sub></td><td><sub>✅ the right side of the drums, the outputs section: bit-exact</sub></td><td><sub><a href="LAB_7---Mix/README.md#listen">RTL, Nuked, diff</a></sub></td></tr>
<tr><td><sub>7 → 8</sub></td><td><sub>on eduSOC: a MIDI song, a VGM file, an effect</sub></td><td><sub>0</sub></td><td><sub>✅ the firmware drives the chip: still bit-exact</sub></td><td><sub><a href="LAB_8---eduSOC/README.md#listen">RTL, Nuked, diff, I2S</a></sub></td></tr>
<tr><td><sub>8 → 9</sub></td><td><sub>TetriSaraj: FM music, effects by DMA</sub></td><td><sub>0</sub></td><td><sub>✅ the game's sound, the music ducked under each effect</sub></td><td><sub><a href="LAB_9---TetriSaraj/README.md#listen">I2S</a></sub></td></tr>
<tr><td><sub>7 → 11</sub></td><td><sub>the small chip: one datapath</sub></td><td><sub>0</sub></td><td><sub>❌ none, by design: the same samples</sub></td><td><sub><a href="LAB_11---SmallChip/README.md#results">bench</a></sub></td></tr>
</table>

On the board, one part after another: `openFPGALoader -b tangnano20k LAB_<n>---*/1.gowin/impl/pnr/lab_19_<n>.fs` for parts 1 to 7 and 11; parts 8 and 10 build into `1.gowin/build/lab_19_<n>/impl/pnr/`; part 9 runs on part 8's bitstream.

## Tips: measuring fixes you can't hear

Most fixes here change a sample by one step, or a sample's timing by one. The ear misses them; these catch them:

1. **Count the mismatches.** `bash 2.sim/run-sim.sh` prints each section's count against Nuked-OPL3; `baseline.txt` holds them. A fix lowers a number. Any change fails the bench, a fix too: `BASELINE= bash 2.sim/run-sim.sh` writes the new counts to `output/lab19_<n>.baseline`, for `baseline.txt`.
2. **Listen to the difference.** `python3 ../0.common/make_listen.py 2.sim/output/lab19_<n>.csv <n> out/` (after `TRACE=1`) writes the RTL − Nuked × 256. A one-step error becomes a loud tick.
3. **Go to the first mismatch.** The bench prints its sample and side. `WAVES=1 VSAMPLES=<a bit past it>` writes `tb_lab_19_<n>.fst`; open it in [WaveCrux](https://wavecrux.app) at that time (sample × 20.11 µs).
4. **Trace one operator.** A unit bench checks one block against Nuked's own variables through DPI-C: `tb_opl3_env` every operator's level every sample, `tb_opl3_wave` every input. Its first error names the sample and the slot.
5. **Look at the spectrum.** WaveCrux's Audio Waveform widget, or `numpy.fft.rfft` of the difference: SNR = 20 log10(rms(Nuked) / rms(diff)) in dB. A real fix raises it; exact is infinite.
6. **Check the level.** Peak and clipping per section (`max |d|` in the bench's table; `clipped` in its last lines). The OPL2 +6 dB of part 1 shows as a doubled peak.
7. **Find the clicks.** The largest sample-to-sample step at each key-on: `max(abs(numpy.diff(x)))` around it. A note that starts wrong shows here first.
8. **Time the envelope.** Attack and decay in samples: the first sample under level 0x100 and back over it, for the RTL and for Nuked. `tb_opl3_env` compares every level every sample, so a step a sample late fails it at once.
9. **On the board.** A logic analyzer on the I2S pins 54, 55, 56: fCAPZ (lab 5) or an external one. Decode I2S, save the samples, and compare them with the simulation's WAV.

## The VGM file

**Not MIDI.** MIDI sends musical events: note on, note off, which instrument, how loud. Each synthesizer turns them into its own sound, so one MIDI file sounds different on every card. VGM ("Video Game Music") is a log of the writes to one sound chip's registers, with the waits between them. Played back into the same chip, it gives the original sound, sample for sample.

The file (spec: [VGM 1.71](https://vgmrips.net/wiki/VGM_Specification)):
- **header**, 256 bytes: the magic `Vgm `, the version, the total length in samples, the loop point, the clock of each chip used (YMF262 at offset 0x5C: 14 318 180 Hz), and where the data starts;
- **data:** one command byte, then its operands:

| Command | Meaning |
|---|---|
| `5E aa dd` | YMF262, port 0 (registers 0x000-0x0FF): write `dd` to `aa` |
| `5F aa dd` | YMF262, port 1 (registers 0x100-0x1FF) |
| `5A aa dd` | YM3812 (OPL2) |
| `61 nn nn` | wait `nnnn` samples (16 bits, little-endian) |
| `62`, `63` | wait 735 or 882 samples: one frame at 60 or 50 Hz |
| `7n` | wait n + 1 samples |
| `66` | end of data (loop if a loop point is set) |

- **GD3 tag**, at the end: title, game, system and author, in UTF-16.

All waits count samples at 44.1 kHz, whatever the chip's own rate: the player keeps the time, the chip keeps its 49.716 kHz. `.vgz` is the same file gzipped; we store `.vgm` unpacked on the card.

**The DSP channel is not in VGM.** VGM has no command for the Sound Blaster's DSP. It carries PCM only for chips with a DAC register (the YM2612 in the Sega Mega Drive: data blocks `67` and `8n`, DAC streams `90`-`95`). Rips of DOS games log the OPL writes only, so a game's speech and effects are not in them. Here the sampled channel plays its own recordings: raw PCM files on the microSD card, started by the firmware, for example on a TetriSaraj event.

## Done before?

The whole card, FM and DSP, has been done in an FPGA before, inside a full PC: [ao486](https://github.com/alfikpl/ao486), a 486 PC for the DE2-115, lists "Sound Blaster 2.0 with DSP and OPL2". Its [MiSTer port](https://github.com/RobertPeip/ao486_MiSTer) offers Sound Blaster Pro and 16 with OPL3, [adapted](https://misterfpga.org/viewtopic.php?p=85835) from gtaylormb's opl3_fpga, the design our part 1 ports. The other open cores are the FM half only: [opl3_fpga](https://github.com/gtaylormb/opl3_fpga), [opl3-tang20k](https://github.com/carlosbravoa/opl3-tang20k), [JTOPL](https://github.com/jotego/jtopl) (OPL, OPL2), [OPL3_20](https://opencores.org/projects/opl3_20). Card projects such as [es688_isa8](https://github.com/hkzlab/es688_isa8) use real chips, not FPGA logic.

What this lab adds:
- the card on its own, on a small board, with our own RISC-V SoC instead of a PC around it;
- bit-exact against Nuked-OPL3 at every step: part 7 differs in 0 samples, in every section;
- 13 upstream bugs found (opl3_fpga #56 to #67), each with a test that catches it;
- built in 12 steps, each explained, measured and drawn; open tools end to end (Apicula next to Gowin for parts 1 to 7, 11 and 12);
- a small build: part 11 runs the 36 operators on one datapath, bit-exact still.

**References:** [VGM specification](https://vgmrips.net/wiki/VGM_Specification), [vgmrips.net](https://vgmrips.net) (VGM files); [Nuked-OPL3](https://github.com/nukeykt/Nuked-OPL3); [ao486](https://github.com/alfikpl/ao486), [ao486_MiSTer](https://github.com/RobertPeip/ao486_MiSTer), [MiSTer forum: OPL3 in ao486](https://misterfpga.org/viewtopic.php?p=85835); [opl3_fpga](https://github.com/gtaylormb/opl3_fpga); [opl3-tang20k](https://github.com/carlosbravoa/opl3-tang20k); [JTOPL](https://github.com/jotego/jtopl); [OPL3_20](https://opencores.org/projects/opl3_20); [es688_isa8](https://github.com/hkzlab/es688_isa8); [Sound Blaster on Wikipedia](https://en.wikipedia.org/wiki/Sound_Blaster).

## Bonus: the exact clock

The YMF262 ran from a 14.31818 MHz crystal: 288 clocks a sample, 49 716 Hz. Part 8 counts eduSOC's 108 MHz down instead: 49 632 Hz, every note 3 cents flat. [Part 10](LAB_10---ExactClock/README.md) runs the OPL3 from the board's clock chip, an MS5351M, at the exact rate.

💡 **What you learn:** a clock generator outside the FPGA, with a fractional PLL; two clock domains, and a safe crossing between them.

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
<tr><td><sub>opl3.CHILI: part 11's chip and part 2's host bus, registers and timers, from opl3_fpga's design (opl3s_pkg, opl3s_sdp and the tables: BSD-3-Clause)</sub></td><td><sub><a href="../../2.rtl/1.lib/audio/opl3.CHILI"><code>2.rtl/1.lib/audio/opl3.CHILI/</code></a></sub></td><td><sub>LGPL-3.0-or-later</sub></td></tr>
<tr><td><sub>our glue, bench, scripts and music</sub></td><td><sub>everything else</sub></td><td><sub>BSD-3-Clause</sub></td></tr>
</table>

**Reference:** [openCologne, Advanced 4: Yamaha OPL3 FM Synth](https://github.com/chili-chips/openCologne/tree/main/4.Advanced--4--Yamaha-OPL3-FM-Synth): our port of the same design to Yosys and GateMate (sv2v), work in progress, with an external codec board. [carlosbravoa/opl3-tang20k](https://github.com/carlosbravoa/opl3-tang20k), by Carlos B ([@carlosbravoa](https://github.com/carlosbravoa)): another port to the Tang Nano 20K, a look-alike of the RetroWave OPL3 Express (USB, real YMF262). He found five accuracy bugs in opl3_fpga against Nuked-OPL3 and a real chip, and sent the fixes upstream as [opl3_fpga #53](https://github.com/gtaylormb/opl3_fpga/pull/53): vibrato depth, the tremolo slot and period, 4-op pan, and OPL2 volume. The first four are in the 93f8bcb we port; [part 2](LAB_2---HostRegsTimers/README.md) fixes the fifth ([opl3_fpga #57](https://github.com/gtaylormb/opl3_fpga/issues/57)).

[Next: Soundblaster lab 1: the port, as it is >](LAB_1---PortAsIs/README.md)<!-- nav -->

-----------
#### End-of-Document
