[< Prev: Soundblaster lab 7: the channels, the mix, 49.716 kHz](../LAB_7---Mix/README.md) · [Back to **Soundblaster**](../README.md) · [Next: Soundblaster lab 9: TetriSaraj with a Sound Blaster >](../LAB_9---TetriSaraj/README.md)<!-- nav -->

# Soundblaster lab 8: eduSOC, a Sound Blaster Pro 2

Parts 1 to 7 built the OPL3 and checked it against Nuked-OPL3. This part puts it on a card, the Sound Blaster Pro 2, and the card on eduSOC's bus. The CPU sees the ports a DOS game saw: the OPL3 at 220 and 388, the DSP at 226 to 22E, the mixer at 224, a DMA channel and IRQ 5. Its firmware reads a MIDI song from the microSD card and plays it on the OPL3, with an effect through the DSP. A VGM player comes as a bonus.

<div align="center">
  <img alt="lab_19_8: eduBOS5 runs sb_player.c; io_split sends page 5 to the card, pages 1 to 4 to soc_fabric. sb_card (2.rtl/1.lib/audio/sb) decodes the ports: sb_fm (part 11's small OPL3, opl3.CHILI, a data write held until the chip is between sweeps), sb_dsp (DSP 3.02, a 4-byte FIFO, the DAC), isa_dma (the 8237's channel 1, reading the SDRAM through sdram_arb), sb_mixer (the CT1345: master, voice, FM; the mix, clipped), ports 20 (IRQ 5) and 80 (POST). i2s_audio sends the mix to the MAX98357A at 49 632 Hz; synth_audio is the PC speaker. The bench checks the OPL3 against Nuked-OPL3, the writes against sb_player_ref.py, the DMA bytes, the DAC timing and every I2S frame" width="100%" src="../0.doc/lab19-soc.png">
</div>

## The card's ports

The register map is the Sound Blaster Pro 2's (CT1600: OPL3, DSP 3.02, the CT1345 mixer) at base 220, from Creative's [Hardware Programming Guide](https://pdos.csail.mit.edu/6.1810/2004/readings/hardware/SoundBlaster.pdf). eduSOC has no I/O space, so `io_split` gives the card page 5: port p sits at `0x5000_0000 + 4p`, a byte in bits 7..0. All 64 K ports fit, so the AdLib's 388 works too.

<table>
<tr><th><sub>Port</sub></th><th><sub>Write</sub></th><th><sub>Read</sub></th></tr>
<tr><td><sub>220, 221; 222, 223</sub></td><td><sub>OPL3 bank 0, bank 1: register number, data</sub></td><td><sub>220: the OPL3's status (the timers); 222: ff</sub></td></tr>
<tr><td><sub>228, 229; 388..38B</sub></td><td><sub>OPL3 again: the FM-only ports, the AdLib's</sub></td><td><sub>the status</sub></td></tr>
<tr><td><sub>224, 225</sub></td><td><sub>the mixer: index, data</sub></td><td><sub>225: the register, as the card reads it back</sub></td></tr>
<tr><td><sub>226</sub></td><td><sub>the DSP's reset: 1, then 0; aa follows</sub></td><td><sub>ff</sub></td></tr>
<tr><td><sub>22A</sub></td><td><sub>-</sub></td><td><sub>the DSP's answer</sub></td></tr>
<tr><td><sub>22C</sub></td><td><sub>a DSP command or its byte</sub></td><td><sub>bit 7: busy</sub></td></tr>
<tr><td><sub>22E</sub></td><td><sub>-</sub></td><td><sub>bit 7: an answer to read; the read answers IRQ 5</sub></td></tr>
<tr><td><sub>02, 03, 08..0F, 83</sub></td><td><sub>the 8237's channel 1: address, count, mode, mask, page</sub></td><td><sub>address, count, status (TC)</sub></td></tr>
<tr><td><sub>20</sub></td><td><sub>dropped (an EOI)</sub></td><td><sub>the 8259's IRR: bit 5, IRQ 5</sub></td></tr>
<tr><td><sub>80</sub></td><td><sub>the POST code: the firmware's marks</sub></td><td><sub>the code</sub></td></tr>
</table>

Any other port reads ff, as an empty ISA bus. The guide leaves some read-backs open (the status bytes' low bits, the mixer's unused bits); the card reads them as [DOSBox-X](https://github.com/joncampbell123/dosbox-x/blob/master/src/hardware/sblaster.cpp) emulates an SB Pro 2: 2a with bit 7, the volumes with bits 4 and 0 set.

## The OPL3 on a bus

The chip of [part 11](../LAB_11---SmallChip/README.md) ([`opl3.CHILI`](../../../2.rtl/1.lib/audio/opl3.CHILI)) runs on eduSOC's 108 MHz with a clock enable: a step every 4th clock, 27 MHz. A sample is 544 steps, 2176 clocks: one I2S frame at `BCLK_HALF` 34. **The rate is 49 632 Hz**, 0.17 % under the YMF262's 49 716. The firmware reads it (`csr.i2s.rate`) and works its F-numbers out from it, so the MIDI notes are in tune. A VGM file's F-numbers are for 49 716 Hz: 3 cents flat here. [Part 10](../LAB_10---ExactClock/README.md) fixes that with the board's own clock chip.

**A write waits for its window.** Nuked-OPL3 takes a register write between two samples. So `sb_fm` passes a register number at once, but holds a data write until the chip is done with its sweep. Meanwhile the card keeps the bus waiting, as an ISA card pulls IOCHRDY: the CPU's store takes up to 7 µs. A busy bit in the status would not do: the AdLib detection test wants status bits 4..0 at 0.

## The DSP and the DMA

<div align="center">
  <img alt="The sampled channel: SDRAM (FX.RAW, 8-bit unsigned, 22 050 Hz) to isa_dma (the 8237's channel 1), DACK into a 4-byte FIFO, a pop every 256 - TC microseconds to the DAC, (byte - 128) x 256 into the mix while the speaker is on. TC = 256 - 1 000 000 / (channels x rate). Auto-init: the 8237 counts two blocks and starts over; IRQ 5 after each block; DA makes the block playing the last" width="100%" src="../0.doc/lab19-dsp.png">
</div>

The DSP plays 8-bit samples. It does not read memory: it raises DRQ, and the PC's DMA controller, an Intel 8237, brings it one byte per DACK. `isa_dma` is that controller's channel 1, with the 8237's registers: the address and count (each two writes, through a flip-flop), the page, the mode, the mask. It reads the bytes from the SDRAM through `sdram_arb`, which serves the DMA before the CPU. At the end of the count (TC) it masks itself, or starts over in auto-init mode.

<table>
<tr><th><sub>Command</sub></th><th><sub>What the DSP does</sub></th></tr>
<tr><td><sub>40 tc</sub></td><td><sub>the rate: a byte every 256 − TC µs; TC = 256 − 1 000 000 / (channels × rate)</sub></td></tr>
<tr><td><sub>48 lo hi</sub></td><td><sub>the block: count + 1 bytes</sub></td></tr>
<tr><td><sub>14 lo hi; 1C</sub></td><td><sub>8-bit DMA: one block, then IRQ; 1C auto-init: block after block, IRQ after each</sub></td></tr>
<tr><td><sub>90; 91</sub></td><td><sub>high-speed, auto-init; single: busy, no commands until the end (91) or a reset (90)</sub></td></tr>
<tr><td><sub>10 b</sub></td><td><sub>direct: the byte to the DAC now</sub></td></tr>
<tr><td><sub>D0, D4; DA</sub></td><td><sub>pause, continue; leave auto-init after this block</sub></td></tr>
<tr><td><sub>D1, D3; D8</sub></td><td><sub>speaker on, off; its state (ff or 00)</sub></td></tr>
<tr><td><sub>80 lo hi</sub></td><td><sub>silence: count + 1 bytes of 80 at the rate, no DMA, then IRQ</sub></td></tr>
<tr><td><sub>E0 b; E4 b, E8</sub></td><td><sub>identification: ~b back; the test register: write b, read it back</sub></td></tr>
<tr><td><sub>E1; 20; F2</sub></td><td><sub>the version, 3 then 2; the ADC, here silence (80); an IRQ now (as DOSBox-X)</sub></td></tr>
</table>

The real DSP 3.02 also plays Creative ADPCM (74 to 7F, 16, 17): 4-, 2.6- and 2-bit codes, each a step from the previous sample, for files 2 to 4 times smaller. It is one of the early sound compression techniques; this lab does not implement it.

**Stereo** is mixer register 0E, bit 1: the bytes go left, right, left, at twice the rate. A write to 0E sends the next byte left.

**The FIFO** holds 4 bytes. At the fastest legal rate, TC 233 (44.1 kHz mono), a byte is due every 23 µs. The DMA goes first on the SDRAM, so a read waits at most about 0.44 µs (48 clocks: a CPU access and a refresh ahead of it; `tb_lab_19_8` sees 17 at most). One byte would do; 4 ride out a 69 µs stall. If the FIFO still runs dry, the DAC holds its last byte, as a real card does, and `sb_dsp` sets a sticky `underrun` flag until the DSP's reset. No LED is free (LED2 to LED5 carry the gamepad), so both benches check the flag instead.

## The mix: rate, scaling, clipping

Three sources meet in `sb_mixer`: the OPL3's A and B, the DSP's DAC, and eduSOC's own beeper as the PC speaker.

- **Rate.** The mix runs once an I2S frame, 49 632 Hz. The OPL3 makes one sample a frame. The DAC has its own rate: each frame takes its byte as it is then. At 22 050 Hz a byte lasts 2.2 frames: a sample-and-hold, as the card's DAC.
- **Scaling.** The OPL3's outputs are 16 bits already. A DSP byte is 8-bit unsigned: (b − 128) × 256 makes it 16-bit signed, full scale either way. Each CT1345 volume is a level 0 to 7 a side, -46 dB to 0 dB, about 4 dB a step: a gain out of 256 (1, 18, 29, 45, 72, 102, 161, 256).
- **The mix**, each side: s = (FM × g<sub>FM</sub> + PCM × g<sub>voice</sub>) / 256, plus the PC speaker; out = s × g<sub>master</sub> / 256. One multiplier, six products a frame.
- **Clipping.** Once, at the end: out saturates at ±32 767, as in [16.soundmath-minus](../../16.soundmath-minus). FM and PCM, each full scale, add to twice full scale. The defaults, -11 dB each (72/256), leave room; the firmware turns master and FM up to 0 dB for a loud song, and an effect over a loud chord clips.

## The firmware

[`4.sw/examples/sb_player.c`](../../../4.sw/examples/sb_player.c) does what a DOS game's sound code did:
1. resets the DSP (aa), reads its version (3.02), resets the mixer;
2. reads the patch bank from the microSD card: `GENMIDI.OP2`, [Freedoom](https://freedoom.github.io)'s, 175 instruments, BSD-3-Clause;
3. starts the effect, `FX.RAW`, by DMA: auto-init, two blocks, DA at the first IRQ;
4. plays each `.MID`, a Standard MIDI File, type 0 or 1;
5. plays each `.VGM` (the bonus): its OPL3 writes and waits, the loop once more.

**The MIDI player.** 6 four-operator voices (the pairs of channels 0-5 and 9-14) and 6 two-operator ones (6-8, 15-17). A patch with two voices plays on a pair; the rest on a 2-op channel. A note takes the first free voice of its kind, else the oldest. MIDI channel 10 plays the bank's drums. Programs, notes, volume, pan, all notes off and tempo; no pitch bend. The level is (127 − velocity × volume / 127)² / 256 more attenuation; pan picks left, right or both.

**Its twin.** [`2.sim/sb_player_ref.py`](2.sim/sb_player_ref.py) is the same player in Python: from a `.MID` or `.VGM` file it lists the OPL3 writes, each with its time. The bench checks the firmware against it.

## Against Nuked-OPL3, and against the twin

`tb_lab_19_8` runs the whole SoC in Verilator: eduBOS5 with the firmware, the microSD card (`make_sd.py`: `TEST.MID`, `TEST.VGM`, `FX.RAW`, the bank), the SDRAM, the amplifier. 0.98 s of the board's time:

<table>
<tr><th><sub>Check</sub></th><th><sub>Against</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>every OPL3 sample, all four outputs</sub></td><td><sub>Nuked-OPL3, fed every write on the chip's bus</sub></td><td><sub>✅ 48 615 samples, every section 0 differ</sub></td></tr>
<tr><td><sub>the CPU's OPL3 writes, the song</sub></td><td><sub><code>sb_player_ref.py</code>: the same writes, in order, each on time</sub></td><td><sub>✅ 812 writes, at most 620 µs late</sub></td></tr>
<tr><td><sub>the CPU's OPL3 writes, the VGM</sub></td><td><sub>the same</sub></td><td><sub>✅ 31 writes, at most 149 µs late</sub></td></tr>
<tr><td><sub>the PCM</sub></td><td><sub><code>FX.RAW</code>: each DMA byte; the DAC a byte every 45 µs exactly; two IRQs</sub></td><td><sub>✅ 2000 bytes, 2000 to the DAC</sub></td></tr>
<tr><td><sub>every I2S frame; the pins</sub></td><td><sub>the bench's own CT1345 mix; the words, at the amplifier</sub></td><td><sub>✅ 48 617 frames, 48 326 at the pins</sub></td></tr>
</table>

A write is late when the CPU is busy: a store waits for the chip's window, and the player is one loop for the song and the effect. MIDI's own resolution is much coarser: a tick at this tempo is over 1 ms.

`tb_sb_card` checks the card alone, on its bus, each port and command the firmware does not use: the reset's timing, D8, 20, F2, the mixer's read-backs, the AdLib test at 388, the 8237's registers and TC, single-cycle, auto-init with DA, stereo order, pause and continue, a 14 queued during auto-init, high-speed, the direct DAC; no underrun at TC 233 with 48-clock memory reads, and one planted (the DMA masked mid-block) that must set the flag; E0, E4 then E8, and 80's IRQ to the clock, with no DRQ. 150 checks.

## Planted bugs

<img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted) made the bench fail.

<table>
<tr><th><sub>Bug (a changed copy of the block)</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>no write window: <code>sb_fm.sv</code> writes the data at once, mid-sweep</sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_lab_19_8</code> (<code>MIDI_MS=3</code>): Nuked-OPL3, 129 of the song's first 149 samples differ</sub></td></tr>
<tr><td><sub>a gain: <code>sb_mixer.sv</code>, 0 dB as 255, not 256</sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_sb_card</code>: the mix 10 263, not 10 304</sub></td></tr>
<tr><td><sub>the rate a µs slow: <code>sb_dsp.sv</code>, 257 − TC</sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_sb_card</code>: a byte after 1836 clocks, not 1728</sub></td></tr>
<tr><td><sub>auto-init without the reload: <code>isa_dma.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_sb_card</code>: block 3 plays the wrong bytes</sub></td></tr>
<tr><td><sub>the version 3.1: <code>sb_dsp.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_sb_card</code>: E1 3.1, not 3.2</sub></td></tr>
<tr><td><sub>E0 answers b, not ~b: <code>sb_dsp.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_sb_card</code>: E0 aa reads aa, not 55</sub></td></tr>
<tr><td><sub>E4 drops its byte: <code>sb_dsp.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_sb_card</code>: E4 3c, then E8 reads 00</sub></td></tr>
<tr><td><sub>80's IRQ a byte early: <code>sb_dsp.sv</code></sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> <code>tb_sb_card</code>: the IRQ after 15 456 clocks, not 17 280</sub></td></tr>
</table>

## Size

Gowin EDA, the whole chip on the Tang Nano 20K, against part 11 (the OPL3 alone, with its I2S and VGM player) and eduSOC alone:

<table>
<tr><th><sub>Gowin</sub></th><th><sub>Part 11</sub></th><th><sub>eduSOC</sub></th><th><sub>Part 8</sub></th><th><sub>Part 8 − eduSOC</sub></th></tr>
<tr><td><sub>logic (LUT, ALU)</sub></td><td><sub>1308 (1034, 226)</sub></td><td><sub>11 084 (8835, 1445)</sub></td><td><sub>13 376 (10 864, 1708)</sub></td><td><sub>+2292 (+2029, +263)</sub></td></tr>
<tr><td><sub>RAM16, registers</sub></td><td><sub>8, 657</sub></td><td><sub>134, 5947</sub></td><td><sub>134, 7202</sub></td><td><sub>+0, +1255</sub></td></tr>
<tr><td><sub>block RAMs, DSP blocks</sub></td><td><sub>4, ½</sub></td><td><sub>31, 6</sub></td><td><sub>34, 7</sub></td><td><sub>+3, +1</sub></td></tr>
<tr><td><sub>Fmax</sub></td><td><sub>89.3 MHz at 35</sub></td><td><sub>109.7 MHz at 108</sub></td><td><sub>109.6 MHz at 108 ✅</sub></td><td><sub></sub></td></tr>
</table>

The card (DSP, mixer, 8237, the port decode and the SDRAM arbiter) is about 1450 of the 2292, the OPL3 about 850; the mixer's multiplier is the new DSP block, the chip's registers, state and tables the three new block RAMs. Part 8 uses 65 % of the chip's logic. Part 7's chip made it 14 843 logic, 246 RAM16, 32 block RAMs.

**108 MHz for an 89 MHz chip.** The OPL3 steps every 4th clock, so its paths get 4 clocks (37 ns) in [`timing.sdc`](1.gowin/constraints/timing.sdc). `run-gowin.tcl` checks that Gowin took them all with 4 clocks. Gowin's `get_regs` takes a `*` across hierarchy levels only at the start of a pattern: `*u_fm/u_opl3/*` matches the chip's flops, `u_sb/u_fm/u_opl3/*/*/*` none (an error, TA2003).

**Apicula:** eduSOC's 4 KB DMEM maps to block RAM there only with `(* no_rw_check *)` ([soc_ram.sv](../../../2.rtl/3.eduSOC/soc_ram.sv), [yosys#6687](https://github.com/YosysHQ/yosys/issues/6687)). eduSOC builds there, but misses 108 MHz: nextpnr has no multicycle paths ([nextpnr#1910](https://github.com/YosysHQ/nextpnr/issues/1910), [top_build.Apicula](../../../6.build/top_build.Apicula/README.md#edusoc)). Part 11's OPL3 reaches 50.1 MHz there.

## Results

<table>
<tr><th><sub>Check</sub></th><th><sub>Verilator 5.055</sub></th><th><sub>JanusHDL 0.41.0</sub></th></tr>
<tr><td><sub><code>tb_sb_card</code>: 150 checks</sub></td><td><sub>✅</sub></td><td><sub>✅</sub></td></tr>
<tr><td><sub><code>tb_lab_19_8</code>: the SoC, 0.98 s (Verilator), to 15 ms into the song (JanusHDL)</sub></td><td><sub>✅ 0.98 s in 295 s</sub></td><td><sub>✅ 51 ms in 59 min</sub></td></tr>
<tr><td><sub>Nuked-OPL3, all sections</sub></td><td><sub>✅ 0 samples differ</sub></td><td><sub>✅ 0 of 2525 differ</sub></td></tr>
<tr><td><sub>lint (<code>run-lint.sh</code>, the lab's top); Gowin: timing at 108 MHz</sub></td><td colspan="2"><sub>✅ 0 findings; ✅ met, 109.6 MHz</sub></td></tr>
</table>

**Status:** simulated; board test pending.

## Listen

Four videos, stereo, 49 632 Hz: the song (TEST.MID), then the VGM. The OPL3's A and B, the RTL:

https://github.com/user-attachments/assets/61199b38-caa0-4a44-9eb6-bbff3e19a333

Nuked-OPL3, the golden model:

https://github.com/user-attachments/assets/3822c446-6ed0-40f8-b2cb-b21bba5aa90d

The difference × 256, silent where the two are bit-exact:

https://github.com/user-attachments/assets/87688ba1-6af5-4a65-a24f-e9015be8d825

The card's output at the I2S pins: the mixer's FM, the effect over the song's start, the PC speaker:

https://github.com/user-attachments/assets/640a3b61-287e-4706-a1aa-61551d306424

## Try it yourself

1. Write 0E bit 1, then play 8 bytes. Which go left? What if you write 0E again halfway?
2. Set TC for 44 100 Hz mono. What rate do you get, and why can't TC hit it?
3. Turn voice and FM down to 4, master to 7. Does the effect over a chord still clip?
4. Take the window out of `sb_fm` and run the bench. Which section differs first, and why that one?

## Build and run

Simulation (WSL or Linux; [Verilator](https://verilator.org) 5, `g++`, Python 3; the RISC-V gcc to rebuild the firmware):

```sh
bash 2.sim/run-sim.sh                 # the SD files, the twin's lists, lint, tb_sb_card, the SoC: 0.98 s (6 min)
SIMS=janushdl bash 2.sim/run-sim.sh   # JanusHDL: tb_sb_card, and the SoC up to 15 ms into the song (1 hour)
TRACE=1 bash 2.sim/run-sim.sh         # also lab19_8.csv: every sample of both
```

Board (Gowin EDA 1.9.12): the build's files in Linux (WSL), then Gowin on a Windows path:

```sh
cd 1.gowin
bash run-gowin.sh prep                       # build/: the file list, the pins, the timing, the firmware in IMEM
gw_sh run-gowin.tcl                          # -> build/lab_19_8/impl/pnr/lab_19_8.fs; fails if timing is missed
openFPGALoader -b tangnano20k build/lab_19_8/impl/pnr/lab_19_8.fs
```

Copy `4.sdcard/GENMIDI.OP2` and your `.MID`, `.VGM` and `FX.RAW` (8-bit unsigned, 22 050 Hz) to a FAT32 microSD card. The console (115 200 baud) names each song.

**Licenses:** the OPL3 ([`opl3.CHILI`](../../../2.rtl/1.lib/audio/opl3.CHILI)) derives from opl3_fpga: LGPL-3.0-or-later. `GENMIDI.OP2`: Freedoom, BSD-3-Clause. The card, the firmware, benches and scripts: BSD-3-Clause.

**References:** Creative Labs, [Sound Blaster Series Hardware Programming Guide](https://pdos.csail.mit.edu/6.1810/2004/readings/hardware/SoundBlaster.pdf) (the ports, the DSP commands, the CT1345); [DOSBox-X `sblaster.cpp`](https://github.com/joncampbell123/dosbox-x/blob/master/src/hardware/sblaster.cpp) (the read-backs, F2); [Freedoom](https://github.com/freedoom/freedoom) (the GENMIDI bank); [VGM 1.71](https://vgmrips.net/wiki/VGM_Specification).

[Next: Soundblaster lab 9: TetriSaraj with a Sound Blaster >](../LAB_9---TetriSaraj/README.md)<!-- nav -->

-----------
#### End-of-Document
