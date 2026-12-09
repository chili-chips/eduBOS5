[Back to **eduBOS5**](../../README.md)

# TetriSaraj on bare metal

The [openXC7-TetriSaraj](https://github.com/chili-chips/openXC7-TetriSaraj) game on eduSOC: eduBOS5 plays, the video frame buffer shows the field, the gamepad, the buttons or the console steer, the speaker beeps. One C program, no operating system: [`tetris.c`](../../5.build/sw/examples/tetris.c).

<div align="center">
  <img alt="TetriSaraj on a monitor: the field, the middle wall, the score in blocks" width="49%" src="../../0.doc/images/TetriSaraj.teaser-1.jpg">
  <img alt="TetriSaraj's lives: three hearts drawn in blocks" width="49%" src="../../0.doc/images/TetriSaraj.teaser-2.jpg">
</div>

TetriSaraj is Tetris with a twist: the pieces enter from the left or the right side, at random, and "fall" sideways to the wall in the middle. A full **column** clears.

**Credit:** the game logic of TetriSaraj (piece rotation, the fit test, the field) follows javidx9's [Code-It-Yourself Tetris](https://github.com/OneLoneCoder/Javidx9/blob/master/SimplyCode/OneLoneCoder_Tetris.cpp) ([OneLoneCoder](https://www.onelonecoder.com), [YouTube](https://www.youtube.com/javidx9)). `tetris.c` is a new program, written for eduSOC.

**The real-life concept:** bare-metal firmware: the superloop, polling, drawing in the blanking, timing by frames and by counting cycles.

## Play it

```sh
cd 5.build
make app APP=tetris        # -> sw_build/tetris/tetris.bin
make load APP=tetris       # into a running eduSOC (HDMI or LCD bitstream), over the UART
```

| | Move | Toward the wall | Rotate | Drop | Start, pause |
|---|---|---|---|---|---|
| DS2 gamepad | D-pad (or left stick) up, down | D-pad left or right | CROSS, CIRCLE | SQUARE, TRIANGLE | START |
| console | `w` `s`, arrows | `a` `d`, arrows | `r`, `x` | space | Enter, `p` |
| buttons | S1 up, S2 down | (gravity) | S1 + S2 together | | any, out of play |

A button acts when it is released, so two buttons give three actions. A held D-pad direction repeats after 200 ms. On the console, `0` makes the next game use the fixed seed: the same pieces every time, good for comparing scores (and for the bench); `m` turns the music off or on.

Score: 1 for each piece, 40 for one column, 80 for two, 160 for three, 320 for four. Every 50 pieces the fall gets faster (0.75 s a step at first, 0.45 s at the most). Three lives: a piece that cannot enter costs one; then *GAME OVER* with the hearts left, and after the last one *THE END*.

## The screen

TetriSaraj draws a 40 x 30 grid of "mega-characters" (16 of them, 32 x 24 pixels each, on the 9K board). eduSOC's video is a text screen instead: cells of 8 x 16 pixels, each a glyph (256, redrawable) in a foreground and a background colour (16, CGA). No new hardware is needed: a **block** of the field is a few cells.

| | HDMI 1280 x 720 | LCD 800 x 480 |
|---|---|---|
| cells | 160 x 45 | 100 x 30 |
| a block | 4 x 2 cells, 32 x 32 pixels | 2 x 1 cells, 16 x 16 pixels |
| field shown | 40 x 22 blocks (the play rows), cell rows 1-44 | 40 x 24 blocks (with the top and bottom walls), cell columns 10-89, rows 2-25 |
| status line | row 0 | row 0; the controls in rows 27-29 |

The field is 40 x 24 blocks: rows 0 and 23 are walls, so are columns 19 and 20. A block's ID picks its colours: the fill is the cells' background, the edge their foreground. The program draws four glyphs at the start (in the free range 0x80-0xff): the top edge (`0x80`), the top and the right edge (`0x81`), the right edge (`0x82`), a dot (`0x83`, an empty block). So a block has TetriSaraj's look, a darker edge on top and on the right, in two colours. Sixteen more glyphs (`0x90`-`0x9f`) show the next piece small, in the status line.

Why not the [fake frame buffer](../03.fake-frame-buffer) of lab 3? It would need 13 more block RAMs and a bus adapter, and eduSOC's video can already do it: the firmware chooses the glyphs. The RTL is unchanged.

## The superloop

```c
for (;;) {
  if (frame changed) {   // csr.video.frame: the vertical blank has begun
    render();            // the blocks that changed, while nothing is shown
    draw_status();       // when the score, the lives or the next piece changed
    frame_step();        // the game's clock: the fall, the flash, the pause screens
  }
  console_poll();        // each key an action
  buttons_poll();        // S1, S2: an action when released
  pad_poll();            // the DS2, every 4 ms, not near the blanking
  sound_feed();          // samples into the I2S FIFO while it has room
}
```

- **Draw in the blanking.** `shown[][]` keeps what the screen shows; `render()` writes only the blocks that differ from `field[][]`. A moving piece is a few blocks, so its update fits in the blanking (0.67 ms on HDMI, 1.4 ms on the LCD). A whole new screen (the title, *GAME OVER*, a clear on a full side) takes longer: one frame shows it half drawn. So does a console line (1.7 ms at 115200 baud) printed just before the blanking. The piece is put into the field to draw, then taken out again.
- **Timing by frames.** 60 frames a second: the fall counts frames, the full columns flash for 6 frames, *GAME OVER* stays 120.
- **Polling.** A gamepad poll takes about 0.45 ms (9 bytes at 250 kHz), so it runs only in the first 13 ms of a frame, never across the blanking.
- **Sound without waiting.** `audio_put()` would wait for room in the FIFO; `sound_feed()` puts samples only while there is room and goes on. A click when a piece lands, a rising arpeggio for a column, a falling one for a lost life, a melody under them ([The sound](#the-sound)).
- **The console** prints each piece (`piece 3: S L y18`: its shape, its side, its row) and each clear (`lines 1: score 55`).

Sizes: 9.1 KB of the 16 KB IMEM (9348 bytes); 2.1 KB of the 4 KB DMEM (the field and what is shown: 1920 bytes), and 1 KB of stack.

## The sound

Four short effects: two rising beeps at the start, a low click when a piece lands, a rising arpeggio when a column clears, a falling one when a life is lost. Each is a list of notes (`{hz, ms}`) in `tetris.c`. Under them, while the game plays, a sevdalinka (a traditional love song of Bosnia and Herzegovina) loops, quieter. Each new game, its seed picks one of three from `songs[]` in [`tetris_music.h`](../../5.build/sw/examples/tetris_music.h); a pause pauses it.

**The input: a song is a score, not a recording.** [`tetris_music.h`](../../5.build/sw/examples/tetris_music.h) holds each song as a table of tones, two bytes each: a pitch and a length. The pitch is a semitone (`C4` ... `F5`), which a second table turns into Hz (`A4` = 440); `REST` is silence. The length counts a song's smallest note value, a sixteenth or a 32nd, and the song gives that unit in ms, from the tempo Kuhač printed. The start of *Što ću, majko?*:

```c
{E4, 4}, {E4, 2}, {A4, 2}, {A4, 1}, {G4, 1}, {F4, 2},   // a quarter, two eighths, two sixteenths, an eighth
```

A song of 40 tones takes 80 bytes. The tables are constants, so they sit with the program in IMEM (`.rodata`, [`link.lds`](../../5.build/sw/link.lds)); a WAV of the same song would take about 2 MB.

**The oscillator, in software.** `music_sample()` turns that score into samples, 48214 a second (the I2S rate), one call each. At a new tone it works out how many samples the tone lasts, and a phase step: the pitch in Hz x 65536 / the sample rate. Every sample it adds the step to a 16-bit phase, and the phase's top bit picks the sign: +level or -level, a square wave at the tone's pitch. That is a numerically controlled oscillator (DDS), the same one a sound chip has in hardware ([15.soundbeeps](../15.soundbeeps)), here as a few lines of C. The level starts at 1200 and loses 1/64 of itself every 128 samples (2.7 ms): it halves in about 120 ms, a pluck that rings out softer. The CPU does all of it between the game's steps; the hardware only plays the samples.

How they are made, in software, in `sound_feed()`, and where each idea is explained:

| Technique | Here | In depth |
|---|---|---|
| phase accumulator (DDS) | one adder per sample sets the pitch | [15.soundbeeps](../15.soundbeeps) |
| square wave | the phase's top bit, an "8-bit" sound | [15.soundbeeps](../15.soundbeeps) |
| note length | counted in samples: the I2S rate is the clock | [14.I2S_master](../14.I2S_master) |
| sample FIFO | filled only while it has room: the game never waits | [14.I2S_master](../14.I2S_master) |
| a second voice | the melody has its own phase accumulator; a note is two bytes, a pitch and a length | [15.soundbeeps](../15.soundbeeps) |
| mixing | the two voices added: effects at 3000, music at most 1200, so no clipping | [15.soundbeeps](../15.soundbeeps) |
| envelope | music only: a note starts at 1200 and loses 1/64 every 128 samples, a pluck that ends softer; the effects have none | [15.soundbeeps](../15.soundbeeps), [16.soundmath-minus](../16.soundmath-minus) |

The songs are the tunes alone (no accompaniment, no ornaments), at the printed tempo, from Franjo Kuhač, *Južno-slovjenske narodne popievke*, vol. I, Zagreb, 1878 ([scan](https://archive.org/details/juzno_slovjenske_narodne_popievke_1_knjiga_1878-fr_s_kuhac)):

- no. 141, *Što ću, majko?*, from Sarajevo, page 111 ([listen](TetriSaraj-song-1-sto-cu-majko.wav));
- no. 159, *Toga još nije bilo* (*Od kako je Banjaluka postala*), from Banja Luka, page 125 ([listen](TetriSaraj-song-2-od-kako-je-banjaluka-postala.wav));
- no. 241, *Moja je šeftelija bolja* (*Ja pošetah šefteli sokakom*), from Bosnia (a singer of Travnik), page 196 ([listen](TetriSaraj-song-3-ja-posetah.wav)).

Hear them without the board: `make songs` in `4.sim` renders one loop of each to these files, from the firmware's own music code ([`song_wav.c`](../../4.sim/0.models/song_wav.c)).

**The same three songs, richer from lab to lab.** This is their first and simplest rendition: one square wave and a plain envelope, in software. The later sound labs play the same three songs with each new technique, in hardware: sines by CORDIC, subtractive ([16](../16.soundmath-minus)) and additive ([17](../17.soundmath-plus)) synthesis, FM ([19.soundblaster](../19.soundblaster)), and all of it in [21.TetriSaraj-Full](../21.TetriSaraj-Full). Each lab keeps its own "listen" files of the three, so you can play one song lab after lab and hear what each step adds.

## What changed from TetriSaraj

| There | Here | Why |
|---|---|---|
| a piece partly off the field fits | off the field does not fit | it wrote outside `field[]` when it landed |
| a clear moves the columns, column 0 stays | the outer column becomes empty | a full outer column was copied, not cleared |
| the pieces in a fixed order, `count % 7` | xorshift for the piece, as for the side and the row | less predictable; the next piece is shown |
| faster every 50 steps of the fall | faster every 50 pieces | a steadier climb |
| one move per tick | moves at once; a drop; repeat after a delay | quicker to play |
| the Basys3's 5 buttons | the gamepad, the console, S1 and S2 | eduSOC's inputs |
| no sound | I2S beeps and a melody | eduSOC has a speaker |

## Simulate it

```sh
cd 4.sim
make soc-tetris                                   # LCD and HDMI, two frames of each to PNG files
APPS=tetris CPU=native bash 2.soc-rtl/run-soc.sh  # the firmware on VProc; CPU=iss: on the rv32 ISS
```

The bench (`check_tetris` in [`tb_soc.sv`](../../4.sim/2.soc-rtl/tb_soc.sv)) plays a short game with the fixed seed. The moves for its first 15 pieces were planned so that piece 15 fills column 18. On the LCD build it starts the game and plays piece 1 on the gamepad, piece 2 on the buttons, the rest on the console. HDMI is several times slower to simulate: there it checks the title and piece 1, played on the console, until it falls. It reads the screen from the frame buffer and checks:

- the title in blocks;
- each piece's shape, side and row on the console;
- piece 1 falls: 5 steps toward the wall move it 5 columns;
- the pieces stack: 14 landed and piece 15, 60 blocks on the screen, the middle wall whole;
- piece 15 clears column 18: `lines 1: score 55`; 38 blocks left (42 with piece 16), moved to the wall;
- the sound of the clear at the amplifier, the music mixed under it.

The LCD frames at the pins: the title, and the field after the clear (the status line on top, the controls below).

<div align="center">
  <img alt="Simulated LCD frame: the TetriSaraj title in blocks" width="49%" src="sim-title.png">
  <img alt="Simulated LCD frame: the field after column 18 cleared" width="49%" src="sim-line-clear.png">
</div>

On HDMI, decoded at the TMDS pins: piece 1 after its 5 steps, blocks of 32 x 32 pixels.

<div align="center">
  <img alt="Simulated HDMI frame: piece 1 near the right edge, the middle wall" width="80%" src="sim-hdmi-play.png">
</div>

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, Gowin EDA 1.9.12.04, 2026-12-08 (with the music):

| Check | Result |
|---|---|
| `make soc-tetris`, LCD: the whole game above, 0.49 s of the board's time | PASS |
| `make soc-tetris`, HDMI: the title, piece 1 and its fall | PASS |
| the same with `CPU=native` (VProc), LCD and HDMI | PASS |
| Gowin, HDMI and LCD, with `tetris` as IMEM's image (2026-12-07, before the music) | timing met; LUT, FF, BSRAM and Fmax the same as with `main.c` ([`5.build`](../../5.build/README.md#bitstream)): the firmware changes only IMEM's contents |
| `run-lint.sh`, `run-format.sh --check`, `reuse lint` | clean |

Not yet played on the board.

## Try it yourself

1. Change the colours in `block_fill` and `block_edge`, or the edge glyphs: a bevel, a frame, a pattern.
2. Make the pieces fall faster, or give more points for a column at a higher level.
3. Add a hold piece: a key that swaps the piece with one kept aside.
4. Two players: one steers the pieces from the left, the other those from the right.
5. Add a song: a `tone_t` table transcribed from a public-domain print (Kuhač's volumes hold many more from Bosnia and Herzegovina), and a line in `songs[]`.

## Next

[09.TetriSaraj-RTOS](../09.TetriSaraj-RTOS): the same game on FreeRTOS.

-----------
#### End-of-Document
