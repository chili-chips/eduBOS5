[< Prev: Videosprites lab 2: a line buffer, 32 sprites](../LAB_2---LineBuffer/README.md) · [Back to **Videosprites**](../README.md) · [Next: Videosprites lab 4: sprites on eduSOC >](../LAB_4---eduSOC/README.md)<!-- nav -->

# Videosprites lab 3: stretch, mirror, animation

Pac-Man chomps across the screen, turns at the edge and chomps back, facing the other way. He has 4 images, not 8: the way back is a mirror. A ring blown up 4 times takes no more memory than a small one. And one ball rolls *behind* the tiles. All of it is a few bits in the image address.

**What you'll build:** part 2's engine with a fourth register per sprite, ATTR: mirror left-right and up-down, stretch x1, x2 or x4 each way, and in front of or behind the tiles. CTRL picks one of 8 images now, so animation is one register write. A stretched sprite costs more clocks to draw, so the line has a second limit: a clock budget, with its own sticky flag. Still no CPU: a hardware writer sets up the show and moves it.

<div align="center">
  <img alt="The blocks of lab_20_3. Inside sprite_engine: registers x 32 (X, Y; CTRL: on, image, palette; ATTR: mirror, stretch, behind) and 8 images of 64 x 64 x 4 bit in block RAM feed the fetch, which keeps a sprite while 16 sprites and 1320 clocks last, then draws 64, 128 or 256 clocks a sprite, the image pixel dx divided by the stretch, mirrored. The line buffers (A shown, B drawn with a behind bit, C cleared), the palettes, then 'sprite or tile?': behind, only where the tile is BGKEY. STATUS holds overflow and time over; BGKEY the tiles' background. Below: line_fsm, and show_fsm, which paints 8 images and 4 palettes and each frame writes X, Y, CTRL, ATTR x 32: 128 writes. S1 held: every sprite behind the tiles; S2 held: pause. LED0 overflow, LED1 time over" width="100%" src="../0.doc/lab20-3-blocks.png">
</div>

## Stretch and mirror, in the address

The fetch draws a sprite one screen pixel a clock, as in part 2. The only question is which image pixel goes there ([`sprite_engine.sv`](1.gowin/src/sprite_engine.sv)):

<div align="center">
  <img alt="Stretch and mirror: all in the image address. Mirror: count the image backwards, 63 - px = ~px: an F-shaped glyph shown as is, with hflip, vflip and both. Stretch: px = dx divided by s, a shift: the glyph at x1, x2 across, x2 down, x2 both. Image address = {image, py, px}; px = dx >> xs, then ~px if hflip; py = dy >> ys, then ~py if vflip. Example, x2 across, hflip: dx = 9, 9 >> 1 = 4, ~4 = 59. Below, what a stretch costs, to scale: after the 32-clock scan, five x4 sprites of 257 clocks fit in the 1320-clock budget; a sixth would end past it: not drawn, time over sets. The SNES had both limits: 32 sprites and 34 slivers a line" width="100%" src="../0.doc/lab20-3-address.png">
</div>

Three ideas to take away:
- **A stretch is a shift.** Screen pixel `dx` of a sprite x4 across is image pixel `dx >> 2`. No multiplier, no bigger image: x4 makes a 64 x 64 image cover 256 x 256.
- **A mirror is an invert.** Image pixel `px` mirrored is `63 - px`, and for 6 bits that is `~px`: six inverters. Pac-Man going left is Pac-Man going right, mirrored.
- **Wider costs clocks.** The draw writes one screen pixel a clock, so a sprite x4 across takes 257 clocks, four slots' worth. Part 2's count of 16 is no longer enough: the scan also adds up the clocks, and keeps a sprite only while they fit in 1320. One that does not fit sets `time over`.

## Over or under the tiles

<div align="center">
  <img alt="Over or under the tiles, and a new image each step. Three small screens: in front (behind = 0), a red ball over an orange block tile; behind = 1, the block and the grid lines cut the ball, which shows only on the dark blue background; the VIC-II's quirk, sprite 0 behind the tiles over sprite 1 in front: where the block hides 0, 1 is gone too, a hole in 1. A line buffer entry holds one sprite's pixel, the front one's, with its behind bit. Below: Pac-Man's 4 images, mouth shut, a little open, open, wide, and the sequence 4, 5, 6, 7, 6, 5: every 4 frames one CTRL write picks the next. Going left: the same images with hflip; one bus write a step, 15 a second" width="100%" src="../0.doc/lab20-3-behind.png">
</div>

- **Behind means "only on the background".** The tiles have no transparent colour, so the engine asks: is the tile's pixel the background colour, `BGKEY`? Then the sprite shows; else the tile does. The grid lines and the blocks cut through a sprite behind them.
- **The front sprite decides alone.** A line buffer entry holds one sprite's pixel, with its `behind` bit. If sprite 0 is behind the tiles and over sprite 1, then where a tile covers sprite 0, sprite 1 is gone too. The C64's VIC-II does exactly this, and demos used it on purpose.
- **Animation is a number.** The image is 3 bits of CTRL. The CPU never copies pixels: it writes a new number, and the next line is fetched from the other image. The VIC-II had sprite pointers for the same job.

## Registers and memory

Part 2's map, with ATTR in the free fourth slot, a flag more in STATUS, BGKEY, 8 images ([`spr_pkg.sv`](1.gowin/src/spr_pkg.sv)). 12-bit words, a word per access, read data the next clock:

<table>
<tr><th><sub>Address</sub></th><th><sub>Name</sub></th><th><sub>What</sub></th></tr>
<tr><td><sub><code>0x0000</code>..<code>0x007F</code></sub></td><td><sub>sprite <i>n</i>: X, Y, CTRL, ATTR</sub></td><td><sub><code>{n, r}</code>. CTRL: bit 0 on, bits 3:1 image, bits 5:4 palette. ATTR: bit 0 mirror left-right, bit 1 up-down, bits 3:2 stretch across, 5:4 down (0 x1, 1 x2, 2 and 3 x4), bit 6 behind the tiles</sub></td></tr>
<tr><td><sub><code>0x0080</code></sub></td><td><sub>STATUS</sub></td><td><sub>bit 0 overflow, bit 1 time over; sticky, write 1 to clear</sub></td></tr>
<tr><td><sub><code>0x0081</code></sub></td><td><sub>BGKEY</sub></td><td><sub>RGB444: the tile colour a sprite behind shows over</sub></td></tr>
<tr><td><sub><code>0x0100</code>..<code>0x013F</code></sub></td><td><sub>palettes</sub></td><td><sub><code>{p, i}</code>: RGB444</sub></td></tr>
<tr><td><sub><code>0x8000</code>..<code>0xFFFF</code></sub></td><td><sub>images</sub></td><td><sub><code>{m, py, px}</code>, 8 images: the colour index</sub></td></tr>
</table>

**Memories,** by the lab's rule (up to 64 words: LUT RAM; deeper: block RAM): X, Y, CTRL and ATTR, 32 deep, and the palettes go to LUT RAM; the 8 images (8 x 4096 x 4 bit, true dual-port) and the 3 line buffers (2048 x 7 bit: `behind`, a palette, an index; [part 2's `line_buffer.sv`](../LAB_2---LineBuffer/1.gowin/src/line_buffer.sv)) to block RAM. Twice the images cost 4 block RAMs more than part 2.

## The show

[`show_fsm.sv`](1.gowin/src/show_fsm.sv) paints 8 images at power-up: part 2's ball, ring, diamond and box, and Pac-Man with his mouth shut, a little open, open and wide (a wedge where `4|v| < k u`). Then each frame it writes X, Y, CTRL and ATTR of all 32 sprites, 128 writes:

<table>
<tr><th><sub>Sprites</sub></th><th><sub>What they show</sub></th></tr>
<tr><td><sub>0..3</sub></td><td><sub>a box with a marker in its corner, mirrored four ways: the marker moves corner to corner</sub></td></tr>
<tr><td><sub>4..8</sub></td><td><sub>a ball x1, x2 across, x2 down, x2 both; a ring x4, 256 x 256</sub></td></tr>
<tr><td><sub>9</sub></td><td><sub>Pac-Man, x2: 4 pixels a frame, a new image every 4 frames (4, 5, 6, 7, 6, 5), mirrored on the way back</sub></td></tr>
<tr><td><sub>10, 11</sub></td><td><sub>two balls x2: 10 in front of the tiles, 11 behind; lab 3's line of blocks passes over 11</sub></td></tr>
</table>

The painter's squares are slow (they set part 2's Fmax), so here they are computed a clock ahead of their write, into a register.

## The simulation

[`tb_lab_20_3.sv`](2.sim/tb_lab_20_3.sv) keeps its own model of the tiles and the sprites from both buses, and checks every pixel of every checked frame against it. The model goes front to back, with a divide and `63 - px` where the engine shifts and inverts. It also checks:
- the show: the fixed sprites as set; Pac-Man 4 pixels a frame or at an edge, mirrored going left, his image one step at a time; the balls; pause; S1 (all behind);
- both flags against the model's at each frame's end; writes only while `vblank` is 1;
- the bus: all 128 registers, STATUS, BGKEY, 64 palette entries and 32 768 image pixels read back;
- six scenes, a frame each: **mirror** (boxes and Pac-Man four ways, also x2), **stretch** (every pair of x1, x2, x4, and code 3), **time over** (6 sprites x4 across: 64 lines too long, STATUS reads 2; then 17 sprites x1: overflow), **behind** (a column behind the tiles; the quirk: 1188 pixels of a front sprite hidden under one behind), **animation** (one CTRL write, the next image), **clipping** (x4 sprites over each edge and corner, and just off).

Two runs: 16 sprites a line with the scenes, then 4 a line (`LINE_MAX`), the show only. The show from the simulation; the mirror scene; the behind scene, twice larger: lab 3's blocks cut through the ring, and through the box under it.

<div align="center">
  <img alt="The first checked frame of the show: a line of lab 3's blocks at the top; four boxes mirrored four ways, their light marker in a different corner each; a ball x1, a ball stretched across, one stretched down, one x2 both; a red and white ring x4; Pac-Man on the left; a red ball in front, a blue one behind the tiles with the grid lines over it" width="100%" src="../0.doc/lab20-3-sim-show.png">
  <img alt="The mirror scene: four boxes with the marker in each corner, four Pac-Men facing right, left, right upside down and left upside down, and four boxes x2 mirrored; lab 3's line of blocks runs behind" width="100%" src="../0.doc/lab20-3-sim-mirror.png">
  <img alt="The behind scene, twice larger: a red ring behind the tiles over a blue and yellow box in front: where lab 3's blocks lie under the ring, both the ring and the box are cut; on the right an orange and purple ball in front of the blocks" width="100%" src="../0.doc/lab20-3-sim-behind.png">
</div>

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.41.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-17:

<table>
<tr><th><sub>Check</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>Verilator lint (<code>-Wall</code>); HDMI pin bench (timing at the pins)</sub></td><td><sub>✅ 0 findings; ✅ 2 frames</sub></td></tr>
<tr><td><sub><code>tb_lab_20_3</code>, Verilator, both runs (20 s and 3 s)</sub></td><td><sub>✅ 17 frames, 15 667 200 pixels: 1 732 145 of the sprites, 42 867 hidden by the tiles; 32 967 bus reads; 0 writes outside <code>vblank</code></sub></td></tr>
<tr><td><sub><code>tb_lab_20_3</code>, JanusHDL <code>--strict --xprop merge</code>, both runs</sub></td><td><sub>✅ the same, 5 min and 71 s; HDMI pin bench 4.4 min</sub></td></tr>
<tr><td><sub>Planted bugs: no mirror; the stretch left out of the hit test; behind ignored; no clock budget</sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> all four fail the bench: the first three at the first frame, the last at the time over scene</sub></td></tr>
<tr><td><sub>eduBOS5 <code>run-lint.sh</code>, all phases; <code>run-format.sh --check</code>; LintCrux</sub></td><td><sub>✅ 0 findings in every phase (3 waived, with their reason); ✅ formatted; ✅ LintCrux clean</sub></td></tr>
<tr><td><sub>Gowin, 1280 x 720 RB2</sub></td><td><sub>✅ timing met: pixel clock 60.48 MHz, Fmax 70.4 MHz; 1536 LUT+ALU, 34 RAM16, 453 FF, 21 BSRAM (10 lab 3, 8 images, 3 line buffers), 3 DSP; memories mapped as by Yosys (<code>check-gowin-ram.py</code>)</sub></td></tr>
<tr><td><sub>Apicula (Yosys, nextpnr-himbaechel)</sub></td><td><sub>✅ timing met, Fmax 65.8 MHz; 2464 LUT4, 1006 ALU, 670 DFF, 34 RAM16SDP4, 21 BSRAM, 4 MULT9X9</sub></td></tr>
</table>

**Status:** simulated and built; board test pending.

## Try it yourself

1. Give Pac-Man x4 and watch the line budget: how many other sprites still fit on his lines?
2. Make the box behind the tiles and set BGKEY to the grid's colour, `0x334`. What shows now?
3. Swap sprites 10 and 11's numbers. Where the two balls cross, who wins, and is the quirk there?
4. Rotation by 90° is not a mirror: what would the address need? (Hint: swap `px` and `py`.) Why did the NES and the C64 not have it?
5. Bold: draw 2 pixels a clock for x2 and x4 sprites (the same image pixel twice). How many x4 sprites fit on a line then?

## Build and run

Simulation (WSL or Linux; [JanusHDL](https://que.no/janushdl) 0.41, [Verilator](https://verilator.org) 5):

```sh
bash 2.sim/run-sim.sh                    # JanusHDL: lint, pin bench, both runs
SIMS=verilator bash 2.sim/run-sim.sh     # Verilator: the same, in a minute
WAVES=1 SIMS=verilator bash 2.sim/run-sim.sh   # also tb_lab_20_3.fst for WaveCrux
```

`2.sim/output/frame.ppm` is the show's first frame: open it with an image viewer, or `convert frame.ppm frame.png`.

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh ../../../02.HDMI123/run-gowin.tcl          # -> impl/pnr/lab_20_3.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_20_3.fs

cd ..
bash 3.apicula/run-apicula.sh                    # -> 3.apicula/build/top.fs
```

On the board: an HDMI monitor that takes 1280 x 720 RB2. Pac-Man chomps across the middle and turns at the edges; two balls bounce, the blue one behind the tiles. Hold S1: every sprite goes behind the tiles. Hold S2: everything stops. LED0 and LED1 stay off: no line is too full.

## Go further

- [VIC-II sprites](https://www.c64-wiki.com/wiki/Sprite) (C64-Wiki): x2 stretch, the priority bit and the sprite pointers this part copies.
- [SNES sprites](https://snes.nesdev.org/wiki/Sprites) (SNESdev wiki): the 32-sprite and 34-sliver limits a line, and their two flags.
- [Pac-Man's ghosts](https://gameinternals.com/understanding-pac-man-ghost-behavior) (Game Internals): what made four sprites feel alive.

[Next: Videosprites lab 4: sprites on eduSOC >](../LAB_4---eduSOC/README.md)<!-- nav -->

-----------
#### End-of-Document
