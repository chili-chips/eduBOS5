[< Prev: Soundblaster lab 8: eduSOC, a Sound Blaster Pro 2](../LAB_8---eduSOC/README.md) · [Back to **Soundblaster**](../README.md) · [Next: Soundblaster lab 10: the exact clock >](../LAB_10---ExactClock/README.md)<!-- nav -->

# Soundblaster lab 9: TetriSaraj with a Sound Blaster

Lab 8's game, now with a real '90s sound card. The songs play as FM on the OPL3, the effects are recordings the DSP plays by DMA, and the mixer ducks the music under them. Still one C program, still no operating system: [`tetris_sb.c`](../../../4.sw/examples/tetris_sb.c), its sound in [`tetris_sb.h`](../../../4.sw/examples/tetris_sb.h).

<div align="center">
  <img alt="Part 9: the superloop of tetris_sb.c (frame_poll, console_poll, buttons_poll, pad_poll, sound_feed). Music: lab 8's song from scores.h, music_poll keys each note on the OPL3's channels 0 and 1 with a GENMIDI instrument (accordion, clarinet, violin). Effects: five game events (a game starts, a piece lands, a column clears, a new level, a life is lost) each start a .RAW file; sound_play masks the 8237, gives the DSP command 14, programs the 8237 and unmasks it; the bytes come from the SDRAM by DMA, a byte every 45 µs. The CT1345 mixer: FM at -4 dB, -11 dB while an effect plays, voice and master 0 dB; I2S at 49 632 Hz to the MAX98357A. The CPU's part: lab 8 computes every sample, 8 % of the CPU; here no sample is the CPU's, and its waits on the card are 0.26 % of it" width="100%" src="../0.doc/lab19-tetris.png">
</div>

**What you'll build:** no new hardware. Part 8's bitstream already holds eduSOC (video, the gamepad port, buttons, console) and the card. A new program puts the two together.

**Where it lives:** this is how DOS games did their sound. Doom's DMX library, for one, played its music on the OPL from the same GENMIDI bank we use, and its effects as 8-bit samples through the DSP.

**The real-life concept:** offload. The CPU of lab 8 computed every sample of the music; here a chip does it, and the CPU only tells it when a note starts.

## Play it

1. Build part 8's bitstream and load it ([part 8: build and run](../LAB_8---eduSOC/README.md#build-and-run)).
2. The microSD card, FAT32: part 8's `GENMIDI.OP2`, and the five effects:
   ```sh
   python3 4.sdcard/make_fx.py <card>          # START.RAW LOCK.RAW LINE.RAW OVER.RAW LEVEL.RAW
   cp ../LAB_8---eduSOC/4.sdcard/GENMIDI.OP2 <card>
   ```
3. The game, over the console (`cd 6.build` in the repo):
   ```sh
   make load APP=tetris_sb
   ```

The controls are lab 8's ([Connect it](../../08.TetriSaraj-Bare/README.md#connect-it)): the 5-way rocker or the DS2 gamepad (after `g`), the console. `m` mutes the music. S1 and S2 step the CT1345's master volume, about 4 dB a step; it starts at full. No card, or a file missing: that sound stays silent, the game plays on.

## The sound

**The music** is lab 8's: each new game, its seed picks one of three sevdalinkas from `scores.h`, the tables of their `.mid` files. Each song has its own instrument from the bank:

| Song | Instrument (GM program) | Voices |
|---|---|---|
| *Što ću, majko?* | accordion (21) | 2: channels 0 and 1 |
| *Od kako je Banjaluka postala* | clarinet (71) | 1: channel 0 |
| *Ja pošetah šefteli sokakom* | violin (40) | 2: channels 0 and 1 |

`music_poll()` runs in every pass of the superloop. When a note's time comes, it writes A0 (the F-number's low bits) and B0 (the block, the rest, the key) for each voice: 2 to 4 register writes. 5 ms before the note ends, it writes B0 again without the key: the note fades on its release, and the next one starts fresh. The time counts only while the game plays: a pause or *GAME OVER* stops the song where it is.

**The F-number**, from the note table of lab 8's synth ([`synth.h`](../../../4.sw/examples/synth.h): 12 frequencies × 16, the top octave). The OPL3 plays f = fnum × rate / 2<sup>20 − block</sup>, so fnum = f × 2<sup>20 − block</sup> / rate. The rate is the chip's real one, 49 632 Hz here, so the notes are in tune. All in 32 bits: no 64-bit division (it would add 1 KB of code).

**The effects** are recordings, 8-bit, 22 050 Hz, made by [`make_fx.py`](4.sdcard/make_fx.py) from sines and noise (ours: no license to track). At the start the firmware loads them from the microSD card into the SDRAM, one 64 KB DMA page each.

| Event | File | Length | What you hear |
|---|---|---|---|
| a game starts | `START.RAW` | 0.40 s | two bells, E5 and A5 |
| a piece lands | `LOCK.RAW` | 0.09 s | a thud and a click |
| a column clears | `LINE.RAW` | 0.50 s | a whoosh, three bells A5 D6 A6 |
| a new level (every 50 pieces) | `LEVEL.RAW` | 0.65 s | four rising bells, A major |
| a life is lost | `OVER.RAW` | 1.00 s | A4 E4 A3, a reed that falls |

`sound_play()` starts one: it masks the 8237 (the effect playing stops), gives the DSP command 14 (a block, single-cycle), sets the 8237's page, address and count, and unmasks it. A new effect cuts the old one short. At the block's end, IRQ 5.

**Why not in memory?** Together the effects are 58 KB. IMEM holds 32 KB, the game and its sound take 15.1 KB of it; and the DMA reads only the SDRAM. So the card holds them, as a DOS game's disk did.

**The mixer** sets the levels once, then ducks: FM down while an effect plays, back up at its IRQ.

| CT1345 | Register | Level |
|---|---|---|
| master | 22 | 0 dB (`ff`) |
| voice: the effects | 04 | 0 dB (`ff`) |
| FM: the music | 26 | −4 dB (`dd`); −11 dB (`99`) while an effect plays |

## The CPU's part

Lab 8's synth computed every sample: 359 clocks, 24 107 times a second, 8 % of the CPU ([the sound in clocks](../../08.TetriSaraj-Bare/README.md#the-sound-in-clocks)). Here the card makes every sample. What is left for the CPU, measured by the bench (`tb_lab_19_9`):

| | Lab 8 (the synth in C) | Part 9 (the card) |
|---|---|---|
| a sample | 359 clocks | none |
| a note | 457 clocks, then 135 a sample | 4 to 6 OPL3 register writes: the key off, A0 and B0 |
| an effect | a voice like the music's | 15 port writes: the 8237, 3 DSP bytes, the mixer |
| the CPU's waits on the card | | 6.1 µs at most; 13.7 ms in 5.27 s: 0.26 % |

**An OPL3 write waits.** The card holds the CPU until the chip is between two samples: up to 7 µs a write ([part 8](../LAB_8---eduSOC/README.md#the-opl3-on-a-bus)). A note is a handful of writes, so the game never feels it.

**No frame missed?** Every frame, after its work, the firmware writes `40` to port 80. The bench measures the time from the frame's start to that mark, and counts the frames without one:

| While the game plays | Result |
|---|---|
| video frames | 311 |
| frames missed | 0 |
| a frame's work: mean, max | 304 µs, 11.1 ms (the first: the whole screen) |

## Size

The bitstream is part 8's: the firmware changes only IMEM's contents. Gowin EDA 1.9.12, Tang Nano 20K, with `tetris_sb` as IMEM's image, the same as [part 8's size](../LAB_8---eduSOC/README.md#size):

| Gowin | Part 9 (`tetris_sb` in IMEM) |
|---|---|
| logic (LUT, ALU) | 13 376 (10 864, 1708): 65 % |
| RAM16, registers | 134, 7202 |
| block RAMs, DSP blocks | 34, 7 |
| Fmax | 109.6 MHz at 108 ✅; the OPL3's 200 multicycle paths all at 4 clocks |

| Firmware | IMEM (of 32 768 bytes) | DMEM (of 4096) |
|---|---|---|
| `tetris` (lab 8) | 10 252 | 1.2 KB + 1 KB stack |
| `tetris_sb` | 15 100 | 1.8 KB + 1 KB stack |

The card's driver is [`drivers/sb.h`](../../../4.sw/drivers/sb.h), shared with part 8's player. The sound is a header the game picks: [`tetris_sound.h`](../../../4.sw/examples/tetris_sound.h) (lab 8's synth, the default) or `tetris_sb.h`. Labs 8 and 9 build to the same bytes as before.

## Simulate it

```sh
bash 2.sim/run-sim.sh                 # Verilator: the game, 5.3 s of the board's time (32 min)
SIMS=janushdl bash 2.sim/run-sim.sh   # JanusHDL: the start only: the title, the game's start, its first note
TRACE=1 bash 2.sim/run-sim.sh         # also lab19_9.csv: every sample of the chip and of Nuked
```

`tb_lab_19_9` runs part 8's SoC with `tetris_sb` and plays on the console: the fixed seed, lab 8's 15 planned pieces (a column clears), then drops until a new level and a lost life. It checks:

- **the OPL3:** every write also goes into Nuked-OPL3; all 261 381 samples match, bit-exact
- **the music:** each key-on is the twin's ([`tetris_sb_ref.py`](2.sim/tetris_sb_ref.py), from the same `.mid` table): the voice, the block, the F-number; each on time, at most 20 ms late (a note waits for the frame's work)
- **the effects:** the one each event wants, in order (64: START, 60 LOCK, LINE, LEVEL, OVER); the DMA's bytes are the file's; a byte every 45 µs; the DSP's FIFO never empty
- **the mix:** each I2S frame is the bench's own CT1345 of the chip and the DSP, with FM down while an effect plays; the pins carry those words
- **the frames:** none missed; the CPU's waits on the card at most 7 µs

**Status:** simulated; board test pending.

## Listen

The game at the I2S pins, stereo, 49 632 Hz: the start, 15 pieces, a column, then drops to a new level and a lost life. The music ducks under each effect. The OPL3 is bit-exact with Nuked, so no difference to hear.

https://github.com/user-attachments/assets/05702e03-55a5-40ce-acfa-1a9142503226

## Try it yourself

1. Give a song another instrument: change its program in `songs[]` (`tetris_sb.h`). The bank's names: [Freedoom's GENMIDI](https://github.com/freedoom/freedoom/tree/master/lumps/genmidi).
2. Record your own effects: 8-bit unsigned, mono, 22 050 Hz, no header (`sox in.wav -r 22050 -c 1 -b 8 -e unsigned out.raw`), named as the table says.
3. Duck harder, or not at all: `MIX_DUCK` in `tetris_sb.h`. When does the music get lost?
4. Play the second voice of a two-voice instrument a few cents higher, as Doom's DMX did (the bank's fine tune). Does the accordion sound wider?
5. **Bold:** play the songs from `.MID` files on the card, with part 8's MIDI player, between two frames: the whole player must never hold a frame.

**Licenses:** the firmware, the bench and the scripts: BSD-3-Clause. The effects: made by `make_fx.py`, ours. `GENMIDI.OP2`: Freedoom, BSD-3-Clause. The OPL3: LGPL-3.0-or-later (part 8).

[Next: Soundblaster lab 10: the exact clock >](../LAB_10---ExactClock/README.md)<!-- nav -->

-----------
#### End-of-Document
