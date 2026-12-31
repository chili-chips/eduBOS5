[< Prev: Videosprites lab 6: a Copper and a blitter](../20.videosprites/LAB_6---CopperBlitter/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: 22. Soundmind: music by machine learning >](../22.soundmind/README.md)<!-- nav -->

# TetriSaraj, the full game

Everything together: [TetriSaraj](../08.TetriSaraj-Bare) with the look and sound of a real console game. The piece glides, its ghost shows where it will land, cleared columns burst into sparks, the Sound Blaster plays, and the best scores survive the power switch.

<div align="center">
  <img alt="A game of TetriSaraj on the HDMI screen: the board of coloured blocks, the falling piece, its outlined ghost at the landing place, the score." src="0.doc/lab21-play.png" width="100%">
  <br><sub><i>One frame of the simulated chip, pixel by pixel as it goes to the screen</i></sub>
</div>

**What you'll build:** the game console of all the labs before it. One new block plays the music by itself: the sequencer.

**Where it lives:** a Mega Drive or an SNES was built this way: tiles and sprites in one chip, sound in another, and a slow CPU that only gives orders.

**The real-life concept:** system integration. Many blocks, one bus, one memory, two clocks, and one program that keeps picture and sound in step.

| Part of the game | From lab |
|---|---|
| the board, the walls, the text | tiles: [3](../03.fake-frame-buffer/README.md) |
| the gliding piece, its ghost, the sparks | sprites: [20](../20.videosprites/README.md) |
| the music and the effects | the Sound Blaster: [19, part 8](../19.soundblaster/LAB_8---eduSOC/README.md) |
| the songs and effects on the card | [13](../13.solid-storage/README.md) |
| the game itself | [8](../08.TetriSaraj-Bare/README.md) |

## How it fits

<div align="center">
  <img alt="Lab 21's chip. The CPU (tetris_full.c) reads the keys, moves the piece, keeps the score, 60 times a second, and stores the 5 best scores in the SPI flash. page_split sends its orders by address: changed cells to the tiles, sprite positions through spr_bridge to the sprite engine, one address a song to song_seq, effects through opl_share to the Sound Blaster. song_seq reads events from the SDRAM. Below: a write of the sequencer between the CPU's number and data; without opl_share the CPU's data lands in the wrong register, with it the number is written again." src="0.doc/lab21-chip.png" width="100%">
</div>

| Block | What it does |
|---|---|
| [`page_split`](1.gowin/src/page_split.sv) | the CPU's bus by address: `5` the Sound Blaster, `6` the sprites, `7` the sequencer, the rest eduSOC |
| [`song_seq`](1.gowin/src/song_seq.sv) | plays a song from the SDRAM |
| [`opl_share`](1.gowin/src/opl_share.sv) | the CPU and the sequencer on one OPL3 |
| [`spr_bridge`](1.gowin/src/spr_bridge.sv) | from the CPU's 108 MHz to the pixel clock |
| [`lab_21`](1.gowin/src/lab_21.sv) | the chip |

## The music plays itself

In lab 19 the CPU keyed every note. Here it writes one address, once a game. The sequencer reads a list of events, one 32-bit word each:

| Bits | 31:20 | 19:18 | 17 | 16:8 | 7:0 |
|---|---|---|---|---|---|
| | ms after the event before | what: a register, a key on, a key off, the end | spare | the register, or the channel | the data, or the note |

The first events load the instrument, the rest are notes. [`mid2seq.py`](4.sdcard/mid2seq.py) makes the list from any `.mid` file. The six songs on the card take 368 to 808 bytes each.

**Late, but never later.** An event's time is a sum: the time of the one before, plus its wait. So an event that had to queue does not push back those after it.

**A pause** lifts every key and stops the song's clock. Else the last note would hum until you come back.

**Two writers on one chip.** An OPL3 write is two: the register's number, then its data. The chip remembers one number. If the sequencer writes between the CPU's two halves, the CPU's data lands in the wrong register (the drawing's last rows). `opl_share` puts the CPU's number back after each write of the sequencer.

💡 Any two writers of an index and data pair have this problem: in software, a main loop and an interrupt handler on one I2C or RTC chip. There, a lock does it.

## The picture

**The piece is in both worlds.** While it falls it is four sprites, free to stand between two cells. When it lands, its blocks go into the tiles, in the same place and colours, and the sprites leave: you can't see the change.

| Sprites | What |
|---|---|
| 0 to 23 | sparks, from the columns that clear |
| 24 to 27 | the piece; it glides to its next step |
| 28 to 31 | the ghost: where the piece will land. It lights up with the notes: the CPU reads the sequencer's keys |

The game writes the sprites in the vertical blank, so a frame never shows half of a move.

## The best scores

They live in the SPI flash, next to the bitstream. Flash wears out where it is erased often, so a new record never goes over the old one: it takes the next of 256 places in two sectors, round and round.

- One erase for every 128 records.
- A sector is erased only when the newest record is in the other one. If the power goes at any moment, you lose at most the new score.
- Each record has a number (the highest is the newest) and a check sum (half-written ones don't count).

The code: [`hiscore.h`](../../4.sw/drivers/hiscore.h).

## Build and run

1. The bitstream, in WSL, then on Windows:
   ```sh
   bash 1.gowin/run-gowin.sh prep
   gw_sh.exe run-gowin.tcl        # in 1.gowin
   ```
   Load `1.gowin/build/lab_21/impl/pnr/lab_21.fs`. The game is already in it.
2. The microSD card, FAT32: six songs, five effects.
   ```sh
   python3 4.sdcard/make_card.py <card>
   ```
3. Connect HDMI and the speaker, press RST (the rocker) or Enter.

The controls are lab 8's ([Connect it](../08.TetriSaraj-Bare/README.md#connect-it)). HDMI only: the sprites need its line. No card: the game plays on, silent.

**Your song:** `python3 4.sdcard/mid2seq.py` turns a `.mid` into a `.SEQ`. Name it `SONG6.SEQ` or `SONG7.SEQ`; the game finds it.

## Simulate it

```sh
bash 2.sim/run-sim.sh                 # Verilator: the sequencer, then a whole game (68 min)
SIMS=janushdl bash 2.sim/run-sim.sh   # JanusHDL: the sequencer, and the game to its first note (22 min)
```

`tb_lab_21` plays on the console until all three lives are lost. Nothing in the chip is shortened: HDMI, SDRAM, card, flash.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, Gowin EDA 1.9.12.04, xPack RISC-V GCC 15.2:

| Check | Result |
|---|---|
| `tb_song_seq`: a song, a pause, a loop, a slow memory | ✅ 260 writes in 27 s of song; 12 after the pause; 302 in the loop; with a slow memory, 5 of 66 late |
| `tb_song_seq`, JanusHDL `--strict --xprop merge` | ✅ the same, in 17 min (Verilator: 80 s) |
| `tb_lab_21`, Verilator: 11 s of the board's time, 172 pieces, three lives | ✅ 0 errors, in 68 min |
| the music | ✅ 78 writes as `seq_ref.py`'s, 18 notes, at most 0 ms late |
| the effects | ✅ 173 played by DMA, 117 483 bytes to the DAC |
| the sound | ✅ 531 817 OPL3 samples, 0 differ from Nuked-OPL3; the mix and the I2S pins right |
| the picture | ✅ 41 frames, 37 785 600 pixels, 0 wrong; 56 ghost blocks where the pieces landed |
| the sprites | ✅ 0 writes outside the vertical blank |
| the frames | ✅ 628 in play, 0 missed; a frame's work 475 µs mean, 4521 µs at most |
| the scores | ✅ 209 into the table and the flash: 1 erase, 1 program |
| `tb_lab_21`, JanusHDL `--strict --xprop merge`: to the music's first note (`SHORT`) | ✅ 0 errors; 125 ms of the board's time in 4.1 min: 30 writes as `seq_ref.py`'s, 6216 OPL3 samples as Nuked's, START by DMA. The whole game at this rate: about 6 h |
| Gowin, HDMI | ✅ timing met (below) |

**A bug the bench found.** The game took a key from the console at any time. A drop near the vertical blank held back the frame's sprite writes, and one frame showed half a move. The console now waits for the first 13 ms of a frame, as the gamepad does.

## Size

Gowin EDA 1.9.12, Tang Nano 20K:

<table>
<tr><th><sub>Gowin</sub></th><th><sub>Lab 21</sub></th><th><sub>Of the chip</sub></th></tr>
<tr><td><sub>logic (LUT, ALU)</sub></td><td><sub>15 048 (12 288, 1764)</sub></td><td><sub>73 % of 20 736</sub></td></tr>
<tr><td><sub>RAM16, registers</sub></td><td><sub>166, 7734</sub></td><td><sub>registers 48 % of 15 915</sub></td></tr>
<tr><td><sub>block RAMs, DSP blocks</sub></td><td><sub>42, 7½</sub></td><td><sub>91 % of 46, 31 % of 24</sub></td></tr>
<tr><td><sub>Fmax, CPU</sub></td><td><sub>113.9 MHz at 108 ✅</sub></td><td><sub></sub></td></tr>
<tr><td><sub>Fmax, pixel clock</sub></td><td><sub>81.3 MHz at 74.25 ✅</sub></td><td><sub></sub></td></tr>
</table>

The game takes 16 280 of IMEM's 32 768 bytes.

**Status:** simulated and built; board test pending.

## Try it yourself

1. Change the piece's glide: [`tetris_full_look.h`](../../4.sw/examples/tetris_full_look.h). What if it takes longer than a step?
2. Put your own song on the card. More than 9 voices need the OPL3's second bank: which bits of an event name it?
3. Take `BACK` out of `opl_share` and run the sequencer's bench. How many of the CPU's writes go wrong?
4. Let a new high score play its own song: one address, one line of C.
5. **Bold:** run it as FreeRTOS tasks, as [lab 9](../09.TetriSaraj-RTOS/README.md) does. How much of IMEM's 32 KB do the kernel and its tasks take?

**Licenses:** ours, BSD-3-Clause; the OPL3: LGPL-3.0-or-later ([`opl3.CHILI`](../../2.rtl/1.lib/audio/opl3.CHILI), lab 19 part 11); the instruments: Freedoom, BSD-3-Clause.

[Next: 22. Soundmind: music by machine learning >](../22.soundmind/README.md)<!-- nav -->

-----------
#### End-of-Document
