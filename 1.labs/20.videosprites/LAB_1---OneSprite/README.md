[< Prev: 20. Videosprites](../README.md) · [Back to **Videosprites**](../README.md) · [Next: Videosprites lab 2: a line buffer, 32 sprites >](../LAB_2---LineBuffer/README.md)<!-- nav -->

# Videosprites lab 1: one sprite

A red and white ball bounces around the screen, over lab 3's tiles, and the tiles show through its corners. No CPU moves it: a small state machine writes two registers a frame. That is all a sprite asks for, and why the machines of the '80s could animate so much with so little.

**What you'll build:** a sprite engine with one 64 x 64 sprite, 15 colours plus transparent, between the [fake frame buffer](../../03.fake-frame-buffer) and the HDMI back end. Registers in the VIC-II style: X, Y and an on/off. A hardware writer paints the ball once, then moves it a pixel a frame and bounces it off the edges.

<div align="center">
  <img alt="The blocks of lab_20_1. hdmi_backend (lab 2) gives x, y to fake_frame_buffer (lab 3) and to the new sprite_engine; the frame buffer's tile pixel goes into the sprite engine, its pix to hdmi_backend, then HDMI to the monitor. Below, the writers: line_fsm (lab 3) on the frame buffer's bus, bounce_fsm on the sprite engine's bus: it paints the ball once, then each frame writes X, Y and CTRL. vblank from the frame buffer tells both when to write. S1 held turns the ball off, S2 held pauses" width="100%" src="../0.doc/lab20-1-blocks.png">
</div>

## The sprite engine

The tile pixel comes in, the sprite's pixel goes out over it. One pixel per clock, three clocks deep, two pixels ahead, the same trick as lab 3's [RAM latency](../../03.fake-frame-buffer/README.md#ram-latency-and-how-to-hide-it):

<div align="center">
  <img alt="One pixel, three clocks. Clock 0, where: the position 2 pixels ahead, xa = x + 2; on the sprite if dx = xa - X and dy = ya - Y are both below 64, CTRL.on is 1 and the pixel is on the screen. Example: X = 150, Y = 40, pixel 170, 50 gives dx = 20, dy = 10: on; pixel 140 gives dx = -10 = 4086 in 12 bits: off, so one compare does both sides. Clock 1: the image RAM, 64 x 64 x 4 bit, a block RAM, at address {dy, dx}, gives the colour index. Clock 2: the palette, 16 x RGB444 in LUT RAM, gives the colour; on the sprite and index not 0: the palette's colour, else the tile's pixel; out as pix to hdmi_backend. Below, the ball's palette: 0 transparent, 1 outline, 2 red, 3 white, 4 red rim, 5 white rim, 6 shine" width="100%" src="../0.doc/lab20-1-pixel.png">
</div>

Three ideas to take away:
- **One subtract per axis.** `dx = x - X`, unsigned, 12 bits. Left of the sprite, `dx` wraps to a big number, so `dx < 64` is the whole test. The same wrap lets X go negative: the sprite slides off the left edge and only its right part shows.
- **An index, not a colour.** A pixel is 4 bits that pick one of 16 palette entries. The image takes 16 Kbit, not 48. Change one palette entry and every pixel of that colour changes at once: the old trick for flashing and fading.
- **Index 0 is a hole.** It shows the tile under the sprite. That is how a round ball sits on square tiles.

## Registers and memory

The VIC-II had a row of registers per sprite. Ours, on one bus port, 12-bit words, a word per access, read data the next clock ([`spr_pkg.sv`](1.gowin/src/spr_pkg.sv)):

<table>
<tr><th><sub>Address</sub></th><th><sub>Name</sub></th><th><sub>What</sub></th></tr>
<tr><td><sub><code>0x0000</code></sub></td><td><sub>X</sub></td><td><sub>left edge, two's complement: <code>0xFF6</code> is −10</sub></td></tr>
<tr><td><sub><code>0x0001</code></sub></td><td><sub>Y</sub></td><td><sub>top edge, the same</sub></td></tr>
<tr><td><sub><code>0x0002</code></sub></td><td><sub>CTRL</sub></td><td><sub>bit 0: on. 0 after reset</sub></td></tr>
<tr><td><sub><code>0x0010</code>..<code>0x001F</code></sub></td><td><sub>palette</sub></td><td><sub>RGB444; entry 0 is never shown</sub></td></tr>
<tr><td><sub><code>0x1000</code>..<code>0x1FFF</code></sub></td><td><sub>image</sub></td><td><sub><code>{py, px}</code>, 6 bits each: the colour index, low 4 bits</sub></td></tr>
</table>

**Memories:** the image, 4096 x 4 bit, goes to a block RAM, true dual-port: the bus on port A, the video on port B. The palette, 16 deep, goes to LUT RAM: a memory of 64 words or fewer does, in Gowin and in Yosys alike.

## Move it in the blanking

<div align="center">
  <img alt="Draw in the picture, move in the blanking. The screen at half size: 1280 x 720 visible, where the video reads and nobody writes; the 80-pixel H blank on its right; the 21-line V blank below it, drawn 4 times taller, where vblank is 1 and bounce_fsm writes X, Y and CTRL: 3 clocks of 28 560. A ball's path goes down and right, turns at X = 1216, and goes down and left. The rules: moving right and X = 1216 (1280 - 64): turn, X - 1; moving left and X = 0: turn, X + 1; else X plus or minus 1; Y the same, 0 to 656. Why in the blanking: a write while the picture is drawn shows at once, the ball's top half moved and its bottom not yet: a tear. 1 pixel a frame at 60 frames a second: across the screen in 20 s" width="100%" src="../0.doc/lab20-1-frame.png">
</div>

[`bounce_fsm.sv`](1.gowin/src/bounce_fsm.sv) works like the program it stands in for. At power-up it paints the image (4096 writes) and the palette (16), in the first blanking. Then, at the start of each blanking, it takes a step and writes X, Y and CTRL: three bus writes a frame. It keeps the position itself, as a program keeps it in a variable. S1 held writes CTRL.on = 0; S2 held skips the step.

The ball is drawn by a function, `ball_pixel`: a circle from `u² + v² < r²`, a checkerboard of 8 x 8 squares from `px[3] ^ py[3]`, a darker rim and a shine. A nod to the Amiga's [Boing Ball](https://en.wikipedia.org/wiki/Amiga_Boing_Ball) of 1984.

## The simulation

[`tb_lab_20_1.sv`](2.sim/tb_lab_20_1.sv) watches both buses and keeps its own copy of the tiles and the sprite. Then it checks every pixel of every frame against that model, the slow way: the sprite covers `X <= x < X + 64`, signed, and its pixel shows unless its index is 0. It also checks:
- the bounce: one pixel a frame each way, never off the screen, a turn only at an edge, a turn on both axes;
- S1 and S2: a frame with no ball, a frame with no step;
- writes only while `vblank` is 1;
- the bus: X, Y, CTRL, the palette and all 4096 image pixels read back;
- clipping: the ball half off the top left corner (X = −10, Y = −7), then half off the bottom right.

Two runs: the ball starts near the bottom left corner, then near the top right, so it meets all four edges within 4 frames. The second checked frame, from the simulation (`2.sim/output/frame.ppm`), and the ball 8 times larger: the grid of the tiles shows through its corners.

<div align="center">
  <img alt="A simulated frame: lab 3's dark tiles with their grid, a line of coloured blocks at the top, and the red and white ball in the bottom left corner" width="62%" src="../0.doc/lab20-1-sim-frame.png">
  <img alt="The ball 8 times larger: a checkerboard of red and white squares in a dark outline, darker at the rim, a pale shine top left; in its four corners the tile grid shows through the transparent pixels" width="36%" src="../0.doc/lab20-1-sim-zoom.png">
</div>

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.41.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-17:

<table>
<tr><th><sub>Check</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>Verilator lint (<code>-Wall</code>); HDMI pin bench (timing at the pins)</sub></td><td><sub>✅ 0 findings; ✅ 2 frames</sub></td></tr>
<tr><td><sub><code>tb_lab_20_1</code>, Verilator, both runs: 49 s with the lint and the pin bench</sub></td><td><sub>✅ 10 frames, 9 216 000 pixels: 21 587 of the ball, 6 667 seen through it; 2 turns a run; 4116 bus reads; 0 writes outside <code>vblank</code></sub></td></tr>
<tr><td><sub><code>tb_lab_20_1</code>, JanusHDL <code>--strict --xprop merge</code>, both runs</sub></td><td><sub>✅ the same 10 frames, pixels and checks; 6 min with the lint and the pin bench (the runs: 69 s and 46 s)</sub></td></tr>
<tr><td><sub>Planted bugs: <code>LAT</code> = 1; index 0 not transparent</sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> both fail the bench at the first sprite pixel</sub></td></tr>
<tr><td><sub>eduBOS5 <code>run-lint.sh</code>, all phases; <code>run-format.sh --check</code>; LintCrux</sub></td><td><sub>0 findings; clean; clean</sub></td></tr>
<tr><td><sub>Gowin, 1280 x 720 RB2</sub></td><td><sub>timing met: pixel clock 60.48 MHz, Fmax 72.7 MHz; 754 LUT+ALU, 3 RAM16, 263 FF, 11 BSRAM (lab 3's 10 and the image), 2 DSP</sub></td></tr>
<tr><td><sub>Apicula (Yosys, nextpnr-himbaechel)</sub></td><td><sub>timing met: Fmax 94.1 MHz; 1167 LUT4, 602 ALU, 280 DFF, 3 RAM16SDP4, 11 BSRAM, 4 MULT9X9</sub></td></tr>
</table>

The slowest path in Gowin is not the sprite: it is the ball painter's squares (`u * u + v * v`, in the 2 DSP blocks), used only at power-up. A 64 x 64 ROM would take a block RAM instead.

**Status:** simulated and built; board test pending.

## Try it yourself

1. Change `palette` in `bounce_fsm.sv`: a blue and yellow ball. Only 16 writes change.
2. Make the ball faster: 2 pixels a frame across, 1 down. What must change at the edges?
3. Write X = 1270 and watch the ball leave on the right. Why does it not come back on the left? Then try X = −70.
4. Set `LAT` in `sprite_engine.sv` to 1 and run the bench. Which pixels fail, and why those?
5. Bold: a second sprite. Copy the registers and the RAMs, and give sprite 0 priority. How many block RAMs for 32 sprites? Part 2 does better.

## Build and run

Simulation (WSL or Linux; [JanusHDL](https://que.no/janushdl) 0.41, [Verilator](https://verilator.org) 5):

```sh
bash 2.sim/run-sim.sh                    # JanusHDL: lint, pin bench, both runs (6 min)
SIMS=verilator bash 2.sim/run-sim.sh     # Verilator: the same, under a minute
WAVES=1 SIMS=verilator bash 2.sim/run-sim.sh   # also tb_lab_20_1.fst for WaveCrux
```

`2.sim/output/frame.ppm` is the picture: open it with an image viewer, or `convert frame.ppm frame.png`.

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh ../../../02.HDMI123/run-gowin.tcl          # -> impl/pnr/lab_20_1.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_20_1.fs

cd ..
bash 3.apicula/run-apicula.sh                    # -> 3.apicula/build/top.fs
```

On the board: an HDMI monitor that takes 1280 x 720 RB2 (PC monitors do; many TVs don't). The ball bounces over the tiles; lab 3's line of blocks steps down behind it. Hold S1: the ball goes; hold S2: everything stops. LED0 lights while the ball moves left, LED1 while it moves up.

## Go further

- [Project F, Hardware Sprites](https://projectf.io/posts/hardware-sprites/): the same idea, step by step, in SystemVerilog.
- [VIC-II sprites](https://www.c64-wiki.com/wiki/Sprite) (C64-Wiki): the registers our X, Y and CTRL copy.
- [Indexed color](https://en.wikipedia.org/wiki/Indexed_color): why a palette, and the tricks it allows.

[Next: Videosprites lab 2: a line buffer, 32 sprites >](../LAB_2---LineBuffer/README.md)<!-- nav -->

-----------
#### End-of-Document
