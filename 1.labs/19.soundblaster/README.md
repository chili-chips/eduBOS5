[< Prev: Soundsprites lab 2: fetch ahead](../18.soundsprites/LAB_2---FetchAhead/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: Soundblaster lab 1: the port, as it is >](LAB_1---PortAsIs/README.md)<!-- nav -->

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

**Software:** a MIDI player from the microSD card, on a free patch bank; a player for VGM files, register writes with their timing. Sampled effects. And [TetriSaraj with a Sound Blaster](LAB_9---TetriSaraj/README.md): the game of [lab 8](../08.TetriSaraj-Bare), its music on the OPL3, its effects through the DSP.

## The steps

Nine steps, each a page. Step 1 ports opl3_fpga as it is and measures it against the real chip. Steps 2 to 7 rebuild it block by block, in the house style, each checked against the same model. Step 8 puts it on eduSOC. Step 9 plays TetriSaraj on it.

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
<tr><td><sub><a href="LAB_7---Mix/README.md">7</a></sub></td><td><sub>the channels, the mix, 49.716 kHz</sub></td><td><sub>registers by slot; four outputs, each clamped; the chip reads each side at its own slot</sub></td><td><sub>none (+ 1 as is)</sub></td></tr>
<tr><td><sub><a href="LAB_8---eduSOC/README.md">8</a></sub></td><td><sub>eduSOC: a Sound Blaster Pro 2</sub></td><td><sub>the PC's ports on a RISC-V; the DSP, its DMA and rate; a mixer: scaling, clipping; a MIDI player from the microSD card, a VGM player</sub></td><td><sub>none (+ 1 as is)</sub></td></tr>
<tr><td><sub><a href="LAB_9---TetriSaraj/README.md">9</a></sub></td><td><sub>TetriSaraj with a Sound Blaster</sub></td><td><sub>a game's sound as DOS games did it: FM music a note at a time, recorded effects by DMA, a mixer that ducks the music; no samples for the CPU</sub></td><td><sub>none (+ 1 as is)</sub></td></tr>
<tr><td><sub><a href="#bonus-the-exact-clock">bonus</a> (planned)</sub></td><td><sub>the exact clock</sub></td><td><sub>the board's MS5351M at the chip's own clock: exactly 49 716 Hz; a fractional PLL; a clock-domain crossing</sub></td><td><sub>0</sub></td></tr>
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
- built in 8 steps, each explained, measured and drawn; open tools end to end (Apicula next to Gowin).

**References:** [VGM specification](https://vgmrips.net/wiki/VGM_Specification), [vgmrips.net](https://vgmrips.net) (VGM files); [Nuked-OPL3](https://github.com/nukeykt/Nuked-OPL3); [ao486](https://github.com/alfikpl/ao486), [ao486_MiSTer](https://github.com/RobertPeip/ao486_MiSTer), [MiSTer forum: OPL3 in ao486](https://misterfpga.org/viewtopic.php?p=85835); [opl3_fpga](https://github.com/gtaylormb/opl3_fpga); [opl3-tang20k](https://github.com/carlosbravoa/opl3-tang20k); [JTOPL](https://github.com/jotego/jtopl); [OPL3_20](https://opencores.org/projects/opl3_20); [es688_isa8](https://github.com/hkzlab/es688_isa8); [Sound Blaster on Wikipedia](https://en.wikipedia.org/wiki/Sound_Blaster).

## Bonus: the exact clock

**Status: planned.**

The YMF262 ran from a 14.31818 MHz crystal: 288 clocks a sample, 49 716 Hz. Part 8 counts eduSOC's 108 MHz down instead: 2176 clocks, 49 632 Hz. That is 0.17 % slow, every note 3 cents flat. The board can do better. Next to the FPGA sits an MS5351M, a clock generator with fractional dividers ([schematic](https://dl.sipeed.com/fileList/TANG/Nano_20K/2_Schematic/v3923/Tang_Nano_20K_3923_Schematics.pdf)). Set it to the chip's own clock, and the OPL3 runs at exactly 49 716 Hz.

<table>
<tr><th><sub></sub></th><th><sub>Plan</sub></th></tr>
<tr><td><sub>🔌 <b>The pin</b></sub></td><td><sub>MS5351M CLK0 → FPGA pin 10, a global clock pin (GCLKT_6). CLK1 goes to pin 11; CLK2 to pin 13, shared with the BL616's SPI clock (eduSOC's <code>hspi_sclk</code>), so not that one</sub></td></tr>
<tr><td><sub>⚙️ <b>The setting</b></sub></td><td><sub>the BL616 sets it over I2C. Its USB serial terminal (115 200 baud; Ctrl+X, Ctrl+C, Enter): <code>pll_clk</code> shows the outputs, <code>pll_clk O0=&lt;f&gt;M -s</code> sets CLK0 and saves it (<a href="https://wiki.sipeed.com/hardware/en/tang/tang-nano-20k/example/unbox.html#pll_clk">Sipeed</a>; the wiki shows whole MHz only: check that a fraction is taken). Its data sheet shows no memory of its own, so the BL616 sets it at each power-up (to check on the board)</sub></td></tr>
<tr><td><sub>🎯 <b>The clock</b></sub></td><td><sub>28.63636 MHz, twice the chip's. Exact from the 25 MHz crystal: VCO 25 × (35 + 28/55) = 887.727 MHz, ÷ 31. Range 2.5 kHz to 200 MHz, period jitter 60 ps typical, 180 ps max (<a href="https://www.qrp-labs.com/images/synth/ms5351m.pdf">data sheet</a>; dividers a + b/c as the Si5351, <a href="https://www.skyworksinc.com/-/media/Skyworks/SL/documents/public/application-notes/AN619.pdf">AN619</a>)</sub></td></tr>
<tr><td><sub>🎵 <b>The audio domain</b></sub></td><td><sub>the OPL3 steps every 2nd clock: 288 steps a sample, as the chip (its 36 slots take 72). I2S: BCLK_HALF 9, 32 BCLK = 576 clocks = one sample; BCLK 1.591 MHz. Why not 14.31818 MHz itself: 288 / 32 = 9 clocks a BCLK, no even halves</sub></td></tr>
<tr><td><sub>🔀 <b>The crossing</b></sub></td><td><sub>register writes from 108 MHz through a small async FIFO (gray pointers, LUT RAM); the DSP channel's samples through a second one; status and IRQ back through 2-flop synchronizers; a reset synchronizer per domain; a "clock present" bit, for a board with CLK0 off</sub></td></tr>
<tr><td><sub>📐 <b>The SDC</b></sub></td><td><sub><code>create_clock -name clk_opl -period 34.921 [get_ports {clk_opl}]</code>, and <code>clk_opl</code> in a group of its own in <code>set_clock_groups -asynchronous</code>, as eduSOC's HDMI clocks</sub></td></tr>
</table>

💡 **What you learn:** a clock generator on the board, outside the FPGA; a fractional PLL, a + b/c; two clock domains and a safe crossing between them.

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
