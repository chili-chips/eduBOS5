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

A button acts when it is released, so two buttons give three actions. A held D-pad direction repeats after 200 ms. On the console, `0` makes the next game use the fixed seed: the same pieces every time, good for comparing scores (and for the bench).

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
- **Sound without waiting.** `audio_put()` would wait for room in the FIFO; `sound_feed()` puts samples only while there is room and goes on. A click when a piece lands, a rising arpeggio for a column, a falling one for a lost life ([The sound](#the-sound)).
- **The console** prints each piece (`piece 3: S L y18`: its shape, its side, its row) and each clear (`lines 1: score 55`).

Sizes: 8.1 KB of the 16 KB IMEM (8324 bytes); 2.1 KB of the 4 KB DMEM (the field and what is shown: 1920 bytes), and 1 KB of stack.

## The sound

Four effects, each a short list of notes (`{hz, ms}`, `hz` 0 = a rest):

| When | Notes (Hz / ms) | Heard as |
|---|---|---|
| start | 660/70, 880/90 | two rising beeps |
| a piece lands | 196/25 | a low click |
| a column clears | 880/60, 1175/60, 1760/120 | a rising arpeggio: A5, D6, A6 |
| a life is lost | 440/150, 330/150, 220/300 | a falling one: A4, E4, A3 |

The algorithms, all in `sound_feed()`:

- **Phase accumulator** (direct digital synthesis, DDS). A 32-bit `phase` grows by `step` every sample; `step = (hz << 16) / rate`, so the phase passes 65536 `hz` times a second. Any frequency, from one adder: no timer per note, no division per sample.
- **Square wave.** Bit 15 of the phase is the wave: 0 gives `+VOLUME`, 1 gives `-VOLUME`. A square has odd harmonics, so it sounds bright and "8-bit", like the chiptune of early consoles.
- **Duration by counting samples.** A note lasts `rate * ms / 1000` samples, then the next note starts with the phase at 0. No timer: the I2S sample rate is the clock.
- **One voice, mono.** The same sample goes to the left and the right channel (`data = s << 16 | s`). No envelope: a note starts and stops at full volume, which is why the end of a note can click.
- **Non-blocking.** Samples go into the I2S FIFO only while it has room (`status.FULL`), so the game never waits for the sound.

The sound labs take it further, in hardware: [15.soundbeeps](../15.soundbeeps) (oscillators: the accumulator, CORDIC for a sine), [16.soundmath-minus](../16.soundmath-minus) (subtractive: envelopes, a mixer, a filter), [17.soundmath-plus](../17.soundmath-plus) (additive: sums of sines), [19.soundblaster](../19.soundblaster) (FM, as in the OPL3).

## What changed from TetriSaraj

| There | Here | Why |
|---|---|---|
| a piece partly off the field fits | off the field does not fit | it wrote outside `field[]` when it landed |
| a clear moves the columns, column 0 stays | the outer column becomes empty | a full outer column was copied, not cleared |
| the pieces in a fixed order, `count % 7` | xorshift for the piece, as for the side and the row | less predictable; the next piece is shown |
| faster every 50 steps of the fall | faster every 50 pieces | a steadier climb |
| one move per tick | moves at once; a drop; repeat after a delay | quicker to play |
| the Basys3's 5 buttons | the gamepad, the console, S1 and S2 | eduSOC's inputs |
| no sound | I2S beeps | eduSOC has a speaker |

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
- the sound of the clear at the amplifier.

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

WSL2 Ubuntu 26.04, Verilator 5.055, Gowin EDA 1.9.12.04, 2026-12-07:

| Check | Result |
|---|---|
| `make soc-tetris`, LCD: the whole game above, 0.49 s of the board's time | PASS |
| `make soc-tetris`, HDMI: the title, piece 1 and its fall | PASS |
| the same with `CPU=native` (VProc), LCD and HDMI | PASS |
| Gowin, HDMI and LCD, with `tetris` as IMEM's image | timing met; LUT, FF, BSRAM and Fmax the same as with `main.c` ([`5.build`](../../5.build/README.md#bitstream)): the firmware changes only IMEM's contents |
| `run-lint.sh`, `run-format.sh --check`, `reuse lint` | clean |

Not yet played on the board.

## Try it yourself

1. Change the colours in `block_fill` and `block_edge`, or the edge glyphs: a bevel, a frame, a pattern.
2. Make the pieces fall faster, or give more points for a column at a higher level.
3. Add a hold piece: a key that swaps the piece with one kept aside.
4. Two players: one steers the pieces from the left, the other those from the right.

## Next

[09.TetriSaraj-RTOS](../09.TetriSaraj-RTOS): the same game on FreeRTOS.

-----------
#### End-of-Document
