[< Prev: 7. UART](../07.UART/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: 9. TetriSaraj on an RTOS (WIP) >](../09.TetriSaraj-RTOS/README.md)<!-- nav -->

# TetriSaraj on bare metal

The [openXC7-TetriSaraj](https://github.com/chili-chips/openXC7-TetriSaraj) game on eduSOC: eduBOS5 plays, the video frame buffer shows the field, a 5-way rocker, a gamepad or the console steer, the speaker beeps. One C program, no operating system: [`tetris.c`](../../4.sw/examples/tetris.c), the game in [`tetris_game.h`](../../4.sw/examples/tetris_game.h).

<div align="center">
  <img alt="TetriSaraj: real snapshots of the game, the three hearts for the lives, the title screen TETRISARAJ START, and the field on a monitor with the middle wall and the score in blocks, over the openXC7-TetriSaraj team picture, faded: the team's photos and an arrow from openXC7 to eduBOS5" width="70%" src="0.doc/TetriSaraj.banner.png">
  <br><sub>Behind the game: the openXC7-TetriSaraj team (AE Studentski Tim ETF-a, 2023), who first built it on openXC7.</sub>
</div>

TetriSaraj is Tetris with a twist: the pieces enter from the left or the right side, at random, and "fall" sideways to the wall in the middle. A full **column** clears.

<div align="center">
  <img alt="Three simulated fields: piece 1, an O, enters at the right edge in row 6; five steps later it is five columns closer to the middle wall; then piece 1 has dropped to the wall, and piece 2, an O, enters at the left edge in row 11" width="100%" src="0.doc/lab8-entry.png">
</div>

**What you'll build:** nothing new in the RTL. A C program turns eduSOC's text screen into a game field, reads three kinds of input, and plays music while it waits for the next frame.

**Where it lives:** the first Tetris (Alexey Pajitnov, Moscow, 1984) ran on an Elektronika 60, a computer with no graphics: its pieces were brackets and spaces, text characters. Here the blocks are text cells too, with glyphs of our own.

**Credit:** the game logic of TetriSaraj (piece rotation, the fit test, the field) follows javidx9's [Code-It-Yourself Tetris](https://github.com/OneLoneCoder/Javidx9/blob/master/SimplyCode/OneLoneCoder_Tetris.cpp) ([OneLoneCoder](https://www.onelonecoder.com), [YouTube](https://www.youtube.com/javidx9)). `tetris.c` and `tetris_game.h` are new code, written for eduSOC.

**The real-life concept:** bare-metal firmware: the superloop, polling, drawing in the blanking, timing by frames and by counting cycles.

## Play it

```sh
cd 6.build
make app APP=tetris        # -> sw_build/tetris/tetris.bin
make load APP=tetris       # into a running eduSOC (HDMI or LCD bitstream), over the UART
```

### Connect it

<img src="0.doc/lab8-connect.png" alt="Connect it. The PC, with a terminal on the board's USB serial port at 115200 baud 8N1, by a USB-C cable to the Tang Nano 20K. The 5-way rocker module on eight jumper wires, each in its action's colour: UP to pin 73 and DWN to 74 (left header, top), LET to 72 and RHT to 71 (right header), MID to 17, SET to 18, RST to 19, COM to GND (left header, HDMI end). The speaker's red and black leads on the SPEAKER pads P and N. Notes: no resistors, the FPGA's pull-ups hold the pins at 3.3 V; or the DS2 gamepad on Sipeed's adapter in the rocker's place, then g on the console; at power-up pins 17-20 are inputs" width="100%">

1. **The keyboard:** the USB-C cable from the PC to the board. Open its serial port in a terminal, 115200 baud, 8N1 ([Console](../../6.build/README.md#console), as in [lab 7](../07.UART/README.md)). `make load` runs from WSL and needs that port: close the terminal for it, then open it again.
2. **The DS2 gamepad**, in the rocker's place: on Sipeed's joystick adapter, from the Tang Nano 20K's [retro game kit](https://wiki.sipeed.com/hardware/en/tang/tang-nano-20k/example/unbox.html) (its photo shows the adapters on a breadboard). It goes on the left header's last six pins, at the HDMI end: 17 CLK, 20 CMD, 19 DAT, 18 ATT, 3V3, GND ([the pinout](../../0.doc/images/tang-nano-20k.pinout.png); the same pins as [NESTang](https://github.com/nand2mario/nestang/blob/master/src/boards/nano20k.cst)). Then type `g` on the console: the game gives it the pins. LED2-LED5 share them and stay dark. Not the kit's second place, on the right header: eduSOC uses its pins 52 and 53 for the monitor's EDID.
3. **The buttons:** S1 and S2 are on the board: the volume, down and up.
4. **The speaker:** an 8 Ω, 5 W box speaker ([the one we use](https://www.ebay.com/itm/920249701129)), its two wires on the board's speaker pads ([The sound](#the-sound)).
5. **The 5-way rocker:** a small module with a 5-way switch (four directions, and MID when you press it in) and two buttons, SET and RST ([the one we use](https://www.ebay.com/itm/336889241473)). Eight female-to-female jumper wires from its header to the board's:

| Rocker | UP | DWN | LET | RHT | MID | SET | RST | COM |
|---|---|---|---|---|---|---|---|---|
| Board pin | 73 | 74 | 72 | 71 | 17 | 18 | 19 | GND |

73 and 74 are the left header's top pins, at the USB end; 72 and 71 the right header's, under 3V3; 17, 18, 19 and GND the left header's last pins, at the HDMI end (20 stays free). LED2-LED4 light while MID, SET, RST are held.

<div align="center">
  <img alt="The speaker: a black box speaker, 8 ohm 5 W, with two cones and a red and black lead ending in a small white two-pin plug" width="30%" src="0.doc/speaker-8ohm-5watt.jpg">
  <img alt="The 5-way rocker module: a green board with a 5-way switch in the middle (its knob pushes four ways and presses in), two small buttons SET and RST, and an 8-pin header labelled COM, UP, DWN, LET, RHT, MID, SET, RST; a spare round cap next to it" width="30%" src="0.doc/rocker-switch-5way.jpg">
</div>

### The LCD panel, and a better one (planned)

The LCD bitstream (`VIDEO_OUT=LCD`) drives a 5" 800 x 480 panel on the board's 40-pin connector. The plan: an inexpensive IPS panel of the same size, with optional touch.

| | Original: 5" TFT | Improved: 5" IPS, touch optional |
|---|---|---|
| Part number | SH500J01Z (check the label on yours) | BuyDisplay ER-TFT050-6 |
| Datasheet | [SH500J01Z](https://dl.sipeed.com/fileList/TANG/Nano%209K/6_Chip_Manual/EN/LCD_Datasheet/5.0inch_LCD_Datashet%20_RGB_.pdf), from Sipeed | [ER-TFT050-6](https://www.buydisplay.com/download/manual/ER-TFT050-6_Datasheet.pdf) |
| Pixels | 800 x 480 | 800 x 480 |
| Viewing angle | best from one side (6 o'clock) | 80° from all sides |
| Brightness, rated | 220 cd/m² at 40 mA | 450 cd/m² at 60 mA |
| Brightness on this board, estimated | about 200 cd/m² | about 270 cd/m² |
| Backlight voltage | 19.2 V | 18 V |
| Touch | none | optional, capacitive: GSL1680 over I2C |
| Where to buy | sold by Sipeed with the board | [buydisplay.com](https://www.buydisplay.com/ips-5-tft-lcd-display-module-wvga-800x480-high-resolution-for-mp4-gps): about $16, or $22 with capacitive touch (December 2026, without shipping) |

**Ordering the ER-TFT050-6:** choose "No Touch Panel" for this lab, or "Capacitive Touch w/Controller and Connector" for touch later. Skip the "40 Pins ZIF Connector" option: the board has one. The panel's pin table matches the board's, but it is not tested on the board yet.

**The connector** ([schematic](https://dl.sipeed.com/fileList/TANG/Nano_20K/2_Schematic/v3923/Tang_Nano_20K_3923_Schematics.pdf), page 4) has no formal standard, but a name for each part:

| | What it is |
|---|---|
| signals | **MIPI DPI** (Display Pixel Interface), also called "parallel RGB" or "TTL RGB": a pixel clock, HSYNC, VSYNC, DE and the colour bits. The board wires RGB565: R3-R7, G2-G7, B3-B7; the low bits go to GND |
| pinout | the **"40-pin RGB TFT" pinout** of Innolux panels (AT043TN24 4.3", AT050TN43 5"), copied by many makers: 1-2 backlight (LED-, LED+), 3-4 power (GND, 3V3), 5-28 R, G, B, 30 CLK, 31 DISP (tied to 3V3), 32-34 HSYNC, VSYNC, DE, 37-40 resistive touch |
| connector | 40 pins, 0.5 mm pitch FPC (ZIF) |
| backlight | an LP3320 boost converter on the board, from 5 V: a constant current, about 36 mA (estimated from its 5.6 Ω resistor). FPGA pin 49 turns it on |

**What it shares:**
- R5-R7 and G2-G6 are the HDMI lanes' FPGA pins: HDMI or the LCD, one per bitstream.
- The touch pins 37-40 go to FPGA pins 17-20: the rocker's MID, SET, RST, the gamepad and LED2-LED5. They are plain digital pins with no ADC, so resistive touch gives no position without a touch-controller chip.

**Capacitive touch** does not use those pins. The ER-TFT050-6's touch chip is a **GSL1680** ([datasheet](https://www.buydisplay.com/download/ic/GSL1680.pdf)), on its own small cable: I2C at address 0x40, plus an interrupt and a shutdown pin. It keeps no firmware: the host loads it over I2C at every power-up. On eduSOC: [lab 11](../11.I2C_master)'s I2C master, and four pins still to be chosen.

### Pull-ups, no resistors

The rocker module has no resistors: only the switch, SET, RST and the header. A key shorts its pin to COM, and COM goes to GND. The FPGA's own pull-ups hold every released pin at 3.3 V (`PULL_MODE=UP` in [`eduSOC.cst`](../../6.build/eduSOC.cst)). So the assembly is eight jumper wires, nothing to solder.

Check it before you play: with no key pressed, each signal pin reads about 3.3 V against COM; hold a key and its pin reads 0 V.

| | Move | Toward the wall | Rotate | Drop | Start, pause |
|---|---|---|---|---|---|
| 5-way rocker | UP, DWN | LET or RHT | MID (press it in) | SET | RST |
| DS2 gamepad (after `g`) | D-pad (or left stick) up, down | D-pad left or right | CROSS, CIRCLE | SQUARE, TRIANGLE | START |
| console | `w` `s`, arrows | `a` `d`, arrows | `r`, `x` | space | Enter, `p` |

<img src="0.doc/lab8-controls.png" alt="Three ways to play, the five actions in five colours: Move (blue), Toward the wall (orange), Rotate (purple), Drop (red), Start and pause (green). The 5-way rocker: UP and DWN move, LET and RHT toward the wall, MID rotates, SET drops, RST starts and pauses. The DS2 gamepad: D-pad up and down move, left and right toward the wall, circle and cross rotate, square and triangle drop, START. The keyboard: W S and the up and down arrows move, A D and left and right toward the wall, R X rotate, space drops, Enter and P start and pause, G the gamepad. The board's buttons: S1 volume down, S2 volume up" width="100%">

**The rocker or the gamepad, one at a time; the console always.** Both bitstreams (HDMI and LCD) have all three: no build switch. The rocker and the gamepad share pins 17-20, so a register picks one at run time (`csr.gamepad.ctrl.ds2`). It starts with the rocker, every pin an input: a driven pin would short a pressed key to GND, so a plugged-in rocker is never driven. `g` hands the pins to the gamepad, if one answers; `g` again gives them back.

A key acts when it goes down. A held direction, on the rocker or the D-pad, repeats after 200 ms. On the console, `0` makes the next game use the fixed seed: the same pieces every time, good for comparing scores (and for the bench); `m` turns the music off or on.

**The volume:** S1 down, S2 up, 8 steps of about 3 dB and off. The game starts at step 5, a peak of 27 mW; step 8 peaks at 500 mW into 4 Ω (250 mW into 8 Ω), and nothing clips.

Score: 1 for each piece, 40 for one column, 80 for two, 160 for three, 320 for four. Every 50 pieces the fall gets faster (0.75 s a step at first, 0.45 s at the most). Three lives: a piece that cannot enter costs one; then *GAME OVER* with the hearts left, and after the last one *THE END*.

<table align="center"><tr>
<td width="50%"><img width="100%" alt="The original TetriSaraj on a monitor: pieces in red, blue, purple, green, orange and pink on both sides of the white middle wall, the score SCORE 0072 in big blocks below" src="../../0.doc/images/TetriSaraj.teaser-1.jpg"></td>
<td width="50%"><img width="100%" alt="The original TetriSaraj on a monitor: three red pixel hearts, the lives, on a pale patterned background" src="../../0.doc/images/TetriSaraj.teaser-2.jpg"></td>
</tr></table>
<div align="center"><sub>The original, openXC7-TetriSaraj (2023), on a monitor: the field and the score; the three lives.</sub></div>

## The screen

TetriSaraj draws a 40 x 30 grid of "mega-characters" (16 of them, 32 x 24 pixels each, on the 9K board). eduSOC's video is a text screen instead: cells of 8 x 16 pixels, each a glyph (256, redrawable) in a foreground and a background colour (16, CGA). No new hardware is needed: a **block** of the field is a few cells.

| | HDMI 1280 x 720 | LCD 800 x 480 |
|---|---|---|
| cells | 160 x 45 | 100 x 30 |
| a block | 4 x 2 cells, 32 x 32 pixels | 2 x 1 cells, 16 x 16 pixels |
| field shown | 40 x 22 blocks (the play rows), cell rows 1-44 | 40 x 24 blocks (with the top and bottom walls), cell columns 10-89, rows 2-25 |
| status line | row 0 | row 0; the controls in rows 27-29 |

<div align="center">
  <img alt="The field on the two screens: HDMI, 160 x 45 cells, a block 4 x 2 cells; the LCD, 100 x 30 cells, a block 2 x 1 cells; the glyphs 0x80 to 0x83 that draw every block" width="100%" src="0.doc/lab8-cells.png">
</div>

The field is 40 x 24 blocks: rows 0 and 23 are walls, so are columns 19 and 20. A block's ID picks its colours: the fill is the cells' background, the edge their foreground. The program draws four glyphs at the start (in the free range 0x80-0xff): the top edge (`0x80`), the top and the right edge (`0x81`), the right edge (`0x82`), a dot (`0x83`, an empty block). So a block has TetriSaraj's look, a darker edge on top and on the right, in two colours. Sixteen more glyphs (`0x90`-`0x9f`) show the next piece small, in the status line.

Why not the [fake frame buffer](../03.fake-frame-buffer) of lab 3? It would need 13 more block RAMs and a bus adapter, and eduSOC's video can already do it: the firmware chooses the glyphs. The RTL is unchanged.

## The superloop

<div align="center">
  <img alt="The superloop as a flow: a new frame? yes: render, draw_status, frame_step; then, either way, console_poll, buttons_poll, pad_poll, sound_feed, and round again. Nothing waits" width="80%" src="0.doc/lab8-superloop.png">
</div>

```c
int main(void) {
  tetris_init();         // the screen, the sound, the title
  for (;;) {
    frame_poll();        // a new frame? render(), draw_status(), frame_step()
    console_poll();      // each key an action
    buttons_poll();      // S1, S2: the volume
    pad_poll();          // the rocker; the DS2 every 4 ms, not near the blanking
    sound_feed();        // samples into the I2S FIFO while it has room
  }
}
```

`frame_poll()` acts only when `csr.video.frame` has changed: the vertical blank has begun. It draws the blocks that changed (`render()`), the status line if the score, the lives or the next piece changed (`draw_status()`), then runs the game's clock (`frame_step()`: the fall, the flash, the pause screens).

- **Draw in the blanking.** `shown[][]` keeps what the screen shows; `render()` writes only the blocks that differ from `field[][]`. Both hold 4 bits a block, two blocks a byte (`get()`, `put()` in [`tetris_game.h`](../../4.sw/examples/tetris_game.h)): lab 9 needed the room. A moving piece is a few blocks, so its update fits in the blanking (0.67 ms on HDMI, 1.4 ms on the LCD). A whole new screen (the title, *GAME OVER*, a clear on a full side) takes longer: one frame shows it half drawn. So does a console line (1.7 ms at 115200 baud) printed just before the blanking. The piece is put into the field to draw, then taken out again.
- **Timing by frames.** 60 frames a second: the fall counts frames, the full columns flash for 6 frames, *GAME OVER* stays 120.
- **Polling.** A gamepad poll takes about 0.45 ms (9 bytes at 250 kHz), so it runs only in the first 13 ms of a frame, never across the blanking.
- **Sound without waiting.** `audio_put()` would wait for room in the FIFO; `sound_feed()` puts samples only while there is room and goes on. A click when a piece lands, a rising arpeggio for a column, a falling one for a lost life, a melody under them ([The sound](#the-sound)).
- **The console** prints each piece (`piece 3: S L y18`: its shape, its side, its row) and each clear (`lines 1: score 55`).

Sizes: 10.0 KB of the 32 KB IMEM (10252 bytes); 1.2 KB of the 4 KB DMEM (the field and what is shown: 960 bytes), and 1 KB of stack. The game is [`tetris_game.h`](../../4.sw/examples/tetris_game.h); [`tetris.c`](../../4.sw/examples/tetris.c) is the superloop around it.

The game's steps have names. A piece enters (`spawn()`: `piece_enter()`, `piece_log()`), an action moves it (`act()`: `start_or_pause()`, `move()`), it locks (`lock()`: `columns_mark()`, `columns_flash()`), and the full columns go (`collapse()`).

## The sound

Four short effects: two rising beeps at the start, a low click when a piece lands, a rising arpeggio when a column clears, a falling one when a life is lost. Under them, while the game plays, a sevdalinka (a traditional love song of Bosnia and Herzegovina) loops, quieter. Each new game, its seed picks one of three from `songs[]` in [`tetris_music.h`](../../4.sw/examples/tetris_music.h); a pause pauses it.

**The speaker.** The FPGA sends the samples over I2S (BCLK on pin 56, LRCK on 55, DIN on 54) to the MAX98357A amplifier on the board. PA_EN (pin 51) turns the amplifier on. The amplifier drives two speaker pads, SPEAKER_P and SPEAKER_N ("SPK" on the back of the board). The speaker's two wires go to those two pads; neither goes to GND. No wires on the header. Ours is an 8 Ω, 5 W box speaker ([eBay](https://www.ebay.com/itm/920249701129)); any 4 to 8 Ω speaker of 0.5 W or more works: the game peaks at 500 mW into 4 Ω (250 mW into 8 Ω) at full volume ([power per level: lab 14](../14.I2S_master/README.md#connect-it)). Photos of a wired board will follow ([#7](https://github.com/chili-chips/eduBOS5/issues/7)).

<div align="center">
  <img alt="The Tang Nano 20K, top view, USB-C up: the sound pins marked. i2s_bclk on pin 56, i2s_din on 54, pa_en on 51, i2s_lrck on 55; the speaker pads SPEAKER_P and SPEAKER_N next to the right header. Below: the FPGA drives the MAX98357A amplifier on the board, which drives the two speaker pads" width="100%" src="tang-nano-20k.speaker.png">
</div>

**The input: a song is a score, not a recording.** Songs and effects are MIDI files ([`4.sw/music`](../../4.sw/music/README.md)), the format of all the sound labs. A converter on the PC, [`mid2c.py`](../../4.sw/music/mid2c.py), turns each into a C table, [`scores.h`](../../4.sw/music/scores.h): two bytes a note, the MIDI note number (60 = C4, 0 a rest) and a length in units. A song's unit is its shortest note, a sixteenth or a 32nd, in microseconds from the file's tempo. The start of *Što ću, majko?*:

```c
{64, 4}, {64, 2}, {69, 2}, {69, 1}, {67, 1}, {65, 2},   // E4 E4 A4 A4 G4 F4: a quarter, two eighths, two sixteenths, an eighth
```

A song of 40 notes takes 80 bytes. The tables are constants, so they sit with the program in IMEM (`.rodata`, [`link.lds`](../../4.sw/link.lds)); a WAV of the same song would take about 1 MB.

**The synth, in software.** [`synth.h`](../../4.sw/examples/synth.h) makes every sample, 24107 a second (the I2S rate), one function a block. Each block has the name of the hardware that will replace it in a later lab:

```text
score -> seq_next -> osc_step -> wave_square -> vca -> mix -> i2s_out
            |                                   ^
            +--------> env_step ----------------+
```

| Function | Block | What it does | In depth |
|---|---|---|---|
| `seq_next()` | sequencer | counts down the note; at its end, starts the next: the pitch to the oscillator, the start to the envelope | [21.TetriSaraj-Full](../21.TetriSaraj-Full) |
| `pitch_step()` | note table | a MIDI note to the phase step: Hz x 65536 / the sample rate | [15.soundbeeps](../15.soundbeeps) |
| `osc_step()` | oscillator | adds the step to a 16-bit phase: a phase accumulator (DDS) | [15.soundbeeps](../15.soundbeeps) |
| `wave_square()` | waveform | the phase's top bit: +1 or -1, a square wave, an "8-bit" sound | [15.soundbeeps](../15.soundbeeps) |
| `env_step()` | envelope | the level: a note starts at its peak and loses 1/64 every 2.7 ms, a pluck that rings out softer | [15.soundbeeps](../15.soundbeeps), [16.soundmath-minus](../16.soundmath-minus) |
| `vca()` | amplifier | wave x level: one multiply | [15.soundbeeps](../15.soundbeeps) |
| `mix()` | mixer | the two voices added, clipped to 16 bits: effects at 3000, music at most 1200, so it never clips | [15.soundbeeps](../15.soundbeeps) |
| `i2s_out()` | I2S FIFO | the sample into the FIFO, only while it has room: the game never waits | [14.I2S_master](../14.I2S_master) |

A **voice** is a sequencer, an oscillator and an envelope (`voice_t`): the music is one voice, the effects another, with the same code. `sound_feed()` in `tetris_game.h` runs them and the mixer while the FIFO has room.

**Pitch: 12 numbers, not 128.** An octave up doubles the frequency. So `pitch_step()` keeps only the top octave (C9 to B9, in Hz x 16) and shifts it right by the octaves below: 48 bytes instead of the 512 of a table for all 128 notes, and the same table and shifter a hardware note table uses. The low notes lose a few bits: under a cent for the notes we play.

**Why 24 kHz.** eduSOC's I2S runs at 24107 Hz, half of 48 kHz. Every sample the CPU computes must fit in the time between two: at 108 MHz, 4480 clocks at 24 kHz, 2240 at 48. The highest tone is half the rate, 12 kHz: plenty for the board's small speaker. The price shows in the square wave: its sharp edges hold harmonics far above 12 kHz, and sampled they fold back as tones that are not in the music (aliasing). Lab [15](../15.soundbeeps) measures and tames them.

## The sound in clocks

The CPU computes every sample; the I2S hardware only plays them. How much of the CPU does that take? [`synth_clocks.c`](../../4.sw/examples/synth_clocks.c) runs each block alone and counts its clocks with `rdcycle` (Zicntr). Measured on the eduSOC bench with eduBOS5's RTL (the 3-state core, RV32IM, as built for the board): `make soc-clocks` in `5.sim` (12 minutes). The RTL, not the ISS: the ISS would count with a timing model, not the RTL's exact clocks.

<img src="0.doc/lab8-sound-clocks.png" alt="Where a sample's clocks go: a voice's blocks, seq_next 26, osc_step 21, wave_square 9.5, env_step 33.1, vca 15, mix 23, i2s_out 47. Of a sample's 4480 clocks the sound takes 353: two voices of 132, mix 23, i2s_out 47, the rest 18; 4127 free for the game" width="100%">

| Function | Clocks a sample | Of the 4480 | Into hardware in |
|---|---|---|---|
| `seq_next()` | 26.0 | 0.5% | [15](../15.soundbeeps): the note's length counted by the hardware, the CPU acts once a note; [21](../21.TetriSaraj-Full): the whole sequencer |
| `osc_step()` | 21.0 | 0.4% | [15](../15.soundbeeps) |
| `wave_square()` | 9.5 | 0.2% | [15](../15.soundbeeps) |
| `env_step()` | 33.1 | 0.7% | [15](../15.soundbeeps) |
| `vca()` | 15.0 | 0.3% | [15](../15.soundbeeps) |
| `mix()` | 23.0 | 0.5% | [15](../15.soundbeeps) |
| `i2s_out()` (with the room check) | 47.0 | 1.0% | [15](../15.soundbeeps): the synth feeds the I2S block itself |
| a voice: `voice_sample()` | 132.3 | 2.9% | |
| a sample: 2 voices, `mix()`, `i2s_out()` | 352.9 | 7.8% | |
| a new note: `seq_next()` at a note's start | 453.5, once a note | | |

Each block alone costs a call more than it does inside `voice_sample()`, where the compiler inlines them. A new note costs more (its divisions), but once in 75 ms or more: under 0.3 clocks a sample. So one square-wave voice takes 3% of the CPU, the game's two 8%: room for more voices, and for the game. Each sound lab moves blocks from this table into hardware and measures again; a sine, a filter or FM in software would cost far more. [Lab 15](../15.soundbeeps/README.md#the-software-side-edusoc) did it for the voices: a note costs the CPU `hw_play()`, 30 clocks, and a sample none.

The songs are the tunes alone (no accompaniment, no ornaments), at the printed tempo, from Franjo Kuhač, *Južno-slovjenske narodne popievke*, vol. I, Zagreb, 1878 ([scan](https://archive.org/details/juzno_slovjenske_narodne_popievke_1_knjiga_1878-fr_s_kuhac)):

- no. 141, *Što ću, majko?*, from Sarajevo, page 111 ([listen](TetriSaraj-song-1-sto-cu-majko-sa-ovim-junakom.wav));
- no. 159, *Toga još nije bilo* (*Od kako je Banjaluka postala*), from Banja Luka, page 125 ([listen](TetriSaraj-song-2-od-kako-je-banjaluka-postala.wav));
- no. 241, *Moja je šeftelija bolja* (*Ja pošetah šefteli sokakom*), from Bosnia (a singer of Travnik), page 196 ([listen](TetriSaraj-song-3-ja-posetah-sefteli-sokakom.wav)).

Hear them without the board: `make songs` in `5.sim` renders one loop of each to these files, from the firmware's own code (`synth.h`, `tetris_music.h`, the tables of the MIDI files; [`song_wav.c`](../../5.sim/0.models/song_wav.c)).

**The same three songs, richer from lab to lab.** This is their first and simplest rendition: one square wave and a plain envelope, in software. The later sound labs play the same three songs with each new technique, in hardware: sines by CORDIC, subtractive ([16](../16.soundmath-minus)) and additive ([17](../17.soundmath-plus)) synthesis, FM ([19.soundblaster](../19.soundblaster/LAB_9---TetriSaraj/README.md): this game on a Sound Blaster), and all of it in [21.TetriSaraj-Full](../21.TetriSaraj-Full). Each lab keeps its own "listen" files of the three, so you can play one song lab after lab and hear what each step adds.

## What changed from TetriSaraj

| There | Here | Why |
|---|---|---|
| a piece partly off the field fits | off the field does not fit | it wrote outside `field[]` when it landed |
| a clear moves the columns, column 0 stays | the outer column becomes empty | a full outer column was copied, not cleared |
| the pieces in a fixed order, `count % 7` | xorshift for the piece, as for the side and the row | less predictable; the next piece is shown |
| faster every 50 steps of the fall | faster every 50 pieces | a steadier climb |
| one move per tick | moves at once; a drop; repeat after a delay | quicker to play |
| the Basys3's 5 buttons | a 5-way rocker, the gamepad, the console; S1, S2 the volume | eduSOC's inputs; the rocker is the 5 buttons on wires |
| no sound | I2S beeps and a melody | eduSOC has a speaker |

## Simulate it

```sh
bash 2.sim/run-sim.sh                          # JanusHDL: the start on the LCD build, up to the title
SIMS=verilator bash 2.sim/run-sim.sh           # Verilator: HDMI up to piece 1's fall, then the whole game on the LCD
SIMS=verilator PICS=1 bash 2.sim/run-sim.sh    # also two frames of each screen to PNG files, and the field pictures of 0.doc
cd ../../5.sim && make soc-tetris              # the same two builds from 5.sim
APPS=tetris CPU=native bash 2.soc-rtl/run-soc.sh  # the firmware on VProc; CPU=iss: on the rv32 ISS
```

**Two builds, two scripts.** Every pixel is simulated, and a 720p frame has 2.4 times the pixels of an 800x480 one. So the HDMI build, the main screen, plays the start: the title, then piece 1 until it falls, and the status line. The LCD build plays the whole game, about 0.5 s of the board's time: Verilator runs both in 71 min. The game is the same C code on both: only the block size and the screen layout differ. JanusHDL, the 4-state simulator, is far slower ([#10](https://github.com/chili-chips/eduBOS5/issues/10)): it runs the start only (`TETRIS_SHORT`), on the LCD build: its layout and the title, in 27 min. `FULL=1` gives it the whole game too (many hours). CI runs both.

The bench (`check_tetris` in [`tb_soc.sv`](../../5.sim/2.soc-rtl/tb_soc.sv)) plays a short game with the fixed seed. The moves for its first 15 pieces were planned so that piece 15 fills column 18. On HDMI it plays piece 1 on the console. On the LCD it starts the game with the rocker's RST, plays piece 1 on the gamepad (after `g`) and piece 4 on the rocker, the rest on the console. It reads the screen from the frame buffer and checks:

- the title in blocks;
- each piece's shape, side and row on the console;
- piece 1 falls: 5 steps toward the wall move it 5 columns; the status line: score 0, three hearts, the next piece;
- the pieces stack: 14 landed and piece 15, 60 blocks on the screen, the middle wall whole;
- piece 15 fills column 18 (counted from the left edge): it flashes white; `lines 1: score 55`; 38 blocks left (42 with piece 16), moved to the wall; the status line: score 55, one line, still three hearts;
- the sound of the clear at the amplifier, the music mixed under it;
- S2: the volume a step up, the next click peaks over 4200; RST pauses;
- the rocker's pins: a key held at power-up, or in play, reads 0 V: the FPGA never drives it.

On HDMI, decoded at the TMDS pins: the title, and piece 1 after its 5 steps, blocks of 32 x 32 pixels.

<div align="center">
  <img alt="Simulated HDMI frame: the TetriSaraj title in blocks" width="49%" src="sim-hdmi-title.png">
  <img alt="Simulated HDMI frame: piece 1 near the right edge, the middle wall" width="49%" src="sim-hdmi-play.png">
</div>

The field around the clear, as the bench reads it from the frame buffer and drawn as HDMI shows it (the play rows 1 to 22). The clear runs on the LCD build in the bench, but the field is the same 40 x 24 blocks on both screens:

<div align="center">
  <img alt="Three simulated fields. 1: 14 pieces stacked against the left side of the middle wall, piece 15, a Z, enters at the left edge. 2: it landed; column 18 is full and flashes white. 3: the column is gone, everything left of it moved one column toward the wall, piece 16, a T, enters" width="100%" src="0.doc/lab8-clear.png">
</div>

The LCD, the small second screen, at its pins: the title, and the field after the clear (the status line on top, the controls below).

<div align="center">
  <img alt="Simulated LCD frame: the TetriSaraj title in blocks" width="49%" src="sim-title.png">
  <img alt="Simulated LCD frame: the field after column 18 cleared" width="49%" src="sim-line-clear.png">
</div>

## Results

WSL2 Ubuntu 26.04, JanusHDL 0.41.0, Verilator 5.055, Gowin EDA 1.9.12.04:

<img src="../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail, as it must.

| Check | Result |
|---|---|
| `2.sim/run-sim.sh`, JanusHDL `--strict --xprop merge`: the start on the LCD, up to the title | ✅ |
| `SIMS=verilator 2.sim/run-sim.sh`: HDMI up to piece 1, the LCD the whole game, every check above | ✅ 71 min |
| a planted bug: SARAJ in the title drawn in another colour, the short script on both simulators | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "the title on the screen" |
| `make soc-tetris`, LCD: the whole game above, 0.49 s of the board's time | ✅ |
| `make soc-tetris`, HDMI: the title, piece 1 and its fall | ✅ |
| the same with `CPU=native` (VProc), LCD and HDMI | ✅ |
| `CPU=femtorv 2.sim/run-sim.sh`: the same on [FemtoRV](#bonus-femtorv), Verilator, HDMI and LCD | ✅ 98 min |
| Gowin, HDMI and LCD, with `tetris` as IMEM's image | timing met (HDMI: 109.7 MHz); LUT, FF, BSRAM and Fmax the same as with `main.c` ([`6.build`](../../6.build/README.md#bitstream)): the firmware changes only IMEM's contents |
| `make soc-clocks`: the table above | ✅ |
| `run-lint.sh`, `run-format.sh --check`, `reuse lint` | clean |

Not yet played on the board.

## Bonus: FemtoRV

The same game on another RISC-V core: [FemtoRV32](https://github.com/BrunoLevy/learn-fpga/tree/master/FemtoRV) "electron", by Bruno Levy and Matthias Koch. Same SoC, same `tetris.bin`, byte for byte: only `u_cpu` changes. Electron is the FemtoRV that runs our firmware unchanged: RV32IM and `rdcycle`. The smaller ones (quark, RV32I) would need a software multiply.

<div align="center">
  <img alt="Bonus: one game, two CPUs. eduBOS5 has a fetch port to IMEM port A and a data port to IMEM port B, DMEM port A and the fabric. FemtoRV has one port; the wrapper routes it by address to IMEM port A, DMEM port A or the fabric, holding the one-clock strobe as vld until rdy. Clocks an instruction, eduBOS5 then FemtoRV: add 3 and 3, jump 4 and 3, lw from DMEM 6 and 4, sw to DMEM 3 and 4, mul 6 and 3, div 37 and 36. FemtoRV takes fewer clocks: a sound sample 304.6 clocks, eduBOS5 352.9. eduBOS5 takes a faster clock: 109.7 MHz, FemtoRV 72.5 MHz. A sample at each one's Fmax: eduBOS5 3.2 us, FemtoRV 4.2 us" width="100%" src="0.doc/lab8-femtorv.png">
</div>

```sh
CPU=femtorv bash 2.sim/run-sim.sh                 # the bench above, on Verilator: 2.sim/output.femtorv
cd ../../6.build && make hw_all CPU=femtorv       # Gowin EDA, for the comparison below; not for the board
```

[`soc_cpu.FEMTORV.sv`](../../2.rtl/3.eduSOC/soc_cpu.FEMTORV.sv) is `soc_cpu` with FemtoRV inside: the same ports, so `eduSOC` is untouched. FemtoRV has one memory port and a one-clock strobe per access; the wrapper routes it by address and holds it as `vld` until `rdy`, the handshake of IMEM, DMEM and the fabric. It has no interrupts or traps, so lab 9 (FreeRTOS) stays on eduBOS5. The core file is upstream's, unchanged ([`2.rtl/1.lib/femtorv`](../../2.rtl/1.lib/femtorv/README.md)).

The whole SoC with each core, HDMI build, Gowin EDA 1.9.12.04 (`make hw_all`), and the bench:

| | eduBOS5 | FemtoRV |
|---|---|---|
| LUT, ALU | 8835, 1445 | 8277, 1254 |
| LUT RAM (SSRAM) | 134 | 102 |
| FF | 5947 | 5272 |
| BSRAM, DSP | 31, 6 | 33, 6 |
| Fmax of `clk` (108 MHz needed) | 109.7 MHz | 72.5 MHz |
| Board | ✅ 108 MHz | ❌ simulation only: misses 108 MHz |
| Apicula (nextpnr), seed 1 | ❌ 67.6 MHz: nextpnr has no multicycle paths, so it times the two-clock paths in one ([nextpnr#1910](https://github.com/YosysHQ/nextpnr/issues/1910), [top_build.Apicula](../../6.build/top_build.Apicula/README.md#edusoc)) | ❌ 72.1 MHz |
| `tetris.bin` | 10252 bytes | the same |
| clocks a sound sample (`synth_clocks`) | 352.9 | 304.6 |
| a sample at its Fmax | 3.2 µs | 4.2 µs |

**Why.** FemtoRV is a state machine: fetch, wait, execute, and a wait for a load or store. It reads the register file, multiplies in one 33x33 DSP and writes back, all in one clock: few clocks, but a long path, 13.8 ns (RF, DSP, write-back mux, RF). eduBOS5 is built for the clock: a multicycle core, 3 states an instruction, whose fetch and register file get two clocks, a multiply over 3 clocks, a refetch after a jump. It spends more clocks for a faster clock. FemtoRV is smaller by about 550 LUT and 700 FF; its register file sits in 2 BSRAM instead of LUT RAM. The board build of FemtoRV misses timing (the SoC's clock is 108 MHz, for the video and the UART), so it is for the simulator and the comparison only. Our ideas upstream, an Fmax option and FreeRTOS support: [learn-fpga#186](https://github.com/BrunoLevy/learn-fpga/issues/186) (tracker [#59](https://github.com/chili-chips/eduBOS5/issues/59)).

FemtoRV uses some signals before it declares them, which the SystemVerilog standard forbids (IEEE 1800-2023 6.5). Verilator, slang, Yosys and Gowin EDA take it with an option or as is; JanusHDL refuses it, so the FemtoRV bench runs on Verilator only.

Thanks to Bruno Levy for FemtoRV and its tutorial [learn-fpga](https://github.com/BrunoLevy/learn-fpga), "From Blinker to RISC-V".

## Try it yourself

1. Change the colours in `block_fill` and `block_edge`, or the edge glyphs: a bevel, a frame, a pattern.
2. Make the pieces fall faster, or give more points for a column at a higher level.
3. Add a hold piece: a key that swaps the piece with one kept aside.
4. Two players: one steers the pieces from the left, the other those from the right.
5. Add a song: a `.mid` file (from the [song library](../22.soundmind/0.data/sevdah-melodies), or written in a notation program such as MuseScore) in `4.sw/music`, `make -C 6.build music`, and a line in `songs[]`.
6. Give the music a saw wave (`wave_saw()`: the phase itself) or a slower decay, and measure it with `synth_clocks`.
7. **Bold:** a column clear that falls like a real Tetris row: animate the blocks moving one column per frame, still drawing only in the blanking.

## Go further

- [Tetris](https://en.wikipedia.org/wiki/Tetris): its history; the first one, on an Elektronika 60, drew its pieces with text characters.
- [Text mode](https://en.wikipedia.org/wiki/Text_mode): screens of character cells, and programs that redefine the glyphs to draw pictures, as this lab does.
- [Vertical blanking interval](https://en.wikipedia.org/wiki/Vertical_blanking_interval): the pause between two frames, the time to change what is shown without tearing.
- [TetriSaraj on more boards](https://github.com/chili-chips/openXC7-TetriSaraj/tree/main/99.more-boards): the original, on PicoRV32, ported to the Tang Nano 9K with Gowin EDA; the full game in 9.5 KB, on 2 buttons or the console.

[Next: 9. TetriSaraj on an RTOS (WIP) >](../09.TetriSaraj-RTOS/README.md): the same game on FreeRTOS.<!-- nav -->

-----------
#### End-of-Document
