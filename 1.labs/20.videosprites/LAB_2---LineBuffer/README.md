[< Prev: Videosprites lab 1: one sprite](../LAB_1---OneSprite/README.md) · [Back to **Videosprites**](../README.md) · [Next: Videosprites lab 3: stretch, mirror, animation >](../LAB_3---StretchMirror/README.md)<!-- nav -->

# Videosprites lab 2: a line buffer, 32 sprites

Thirty-two balls, rings, diamonds and boxes start side by side on one row, and half of them are missing. Then they fly apart, and the missing ones pop back in. That is the sprite limit per line, the reason NES games flickered, and you build it here.

**What you'll build:** part 1's engine, grown to 32 sprites. A sprite no longer reads its image while the beam passes: during each line, the engine draws the next line's sprites into a line buffer. Up to 16 fit on a line; the 17th sets a sticky overflow flag, on LED0. The lower sprite number is in front. Still no CPU: a hardware writer lines the sprites up and bounces each at its own speed.

<div align="center">
  <img alt="The blocks of lab_20_2. hdmi_backend gives x, y to the frame buffer and to sprite_engine. Inside sprite_engine: registers x 32 (X, Y, CTRL, LUT RAM) and images (4 x 64 x 64 x 4 bit, block RAM) feed the fetch, which during each line scans the 32 sprites, puts the first 16 into a slot list and draws the slots last to first into the line buffers: A shown, B the next line drawn, C cleared. The shown buffer's index goes through the palettes (4 x 16 RGB444, LUT RAM) to 'sprite or tile?', with the tile pixel from the frame buffer, out as pix to hdmi_backend. The fetch also sets STATUS.overflow. Below: line_fsm writes the tiles; swarm_fsm paints 4 images and 4 palettes, lines up the 32 and each frame writes X, Y, CTRL x 32, while vblank is 1. S1 held lines them up again and clears the flag, S2 held pauses. LED0 overflow, LED4 S1, LED5 S2" width="100%" src="../0.doc/lab20-2-blocks.png">
</div>

## The line buffer

Part 1 looked up its sprite for every pixel, in time with the beam. For 32 sprites, that is 32 lookups a pixel. A line buffer turns it around: a pixel row in block RAM, filled while the line before it is on the screen, then read out one entry a clock ([`sprite_engine.sv`](1.gowin/src/sprite_engine.sv)):

<div align="center">
  <img alt="Three line buffers: one shown, one drawn, one cleared. A table: buffer A is shown in line L, cleared in L + 1, drawn in L + 2; B drawn, shown, cleared; C cleared, drawn, shown. At the end of a line drawn becomes shown, cleared becomes drawn, shown becomes cleared; a buffer is read or written in a line, never both, so each is a simple block RAM. Below, one line of 1360 clocks to scale: 1280 visible pixels and 80 of blanking; under it the fetch: 32 clocks of scan, 16 slots of 65 clocks drawn from 15 down to 0, 286 spare. 16 sprites x 65 = 1040 clocks, 286 to spare: 20 would fit, 21 not" width="100%" src="../0.doc/lab20-2-linebuf.png">
</div>

Three ideas to take away:
- **Three buffers, three jobs.** One is shown, one is drawn, one is cleared. A buffer is never read and written in the same line, so each is a plain block RAM with one write port and one read port.
- **A budget in clocks.** A line lasts 1360 clocks. The scan takes 32, each sprite 65 (one to load, 64 pixels). 16 sprites take 1074 in all; 20 would still fit (1334), 21 would not (1399). The clock sets the ceiling; 16 leaves room to spare.
- **A transparent pixel is not written.** The buffer keeps what is under it: another sprite, or 0, and then the tile shows.

## Who is in front

<div align="center">
  <img alt="Who is in front, and how many fit on a line. Left, the painter's way: three panels, sprite 2 drawn first, sprite 1 over it, sprite 0 last on top. A transparent pixel is not written: sprite 0's ring has a hole and sprite 1 shows through it. The slots are drawn 15 to 0. Right, the per-line limit: 20 sprites cross a line; the scan takes them by number, 0 to 15 get the 16 slots, 16 to 19 are greyed out. overflow = 1 and it stays 1 until written 1. On the board: the 32 start on one row, only 0 to 15 show, LED0 lights; they fly apart and the missing ones come back. The NES had 8 a line" width="100%" src="../0.doc/lab20-2-priority.png">
</div>

- **The painter's way.** The scan fills the slot list by sprite number, then the draw runs it backwards. Sprite 0 is drawn last, so it lands on top. No compare between sprites at all.
- **The limit.** The scan keeps the first 16 by number; one more sets `overflow`. It is sticky: software reads it later and still sees that a line was too full. Write 1 to clear it.

## Registers and memory

The bus of part 1, wider: 32 sprites, 4 shared images, 4 shared palettes ([`spr_pkg.sv`](1.gowin/src/spr_pkg.sv)). 12-bit words, a word per access, read data the next clock:

<table>
<tr><th><sub>Address</sub></th><th><sub>Name</sub></th><th><sub>What</sub></th></tr>
<tr><td><sub><code>0x0000</code>..<code>0x007F</code></sub></td><td><sub>sprite <i>n</i>: X, Y, CTRL</sub></td><td><sub><code>{n, r}</code>, r = 0 X, 1 Y, 2 CTRL. X, Y two's complement. CTRL: bit 0 on, bits 2:1 image, bits 4:3 palette; off after reset</sub></td></tr>
<tr><td><sub><code>0x0080</code></sub></td><td><sub>STATUS</sub></td><td><sub>bit 0: overflow, sticky; write 1 to clear</sub></td></tr>
<tr><td><sub><code>0x0100</code>..<code>0x013F</code></sub></td><td><sub>palettes</sub></td><td><sub><code>{p, i}</code>: RGB444; entry 0 is never shown</sub></td></tr>
<tr><td><sub><code>0x4000</code>..<code>0x7FFF</code></sub></td><td><sub>images</sub></td><td><sub><code>{m, py, px}</code>: the colour index, low 4 bits</sub></td></tr>
</table>

**Memories,** by the lab's rule (up to 64 words: LUT RAM; deeper: block RAM):

<table>
<tr><th><sub>Memory</sub></th><th><sub>Size</sub></th><th><sub>Goes to</sub></th></tr>
<tr><td><sub>X, Y, CTRL</sub></td><td><sub>32 deep each</sub></td><td><sub>LUT RAM; the 32 on bits in flops, so a reset turns every sprite off</sub></td></tr>
<tr><td><sub>palettes; slot list</sub></td><td><sub>64 x 12; 16 x 5</sub></td><td><sub>LUT RAM</sub></td></tr>
<tr><td><sub>images</sub></td><td><sub>4 x 4096 x 4 bit</sub></td><td><sub>block RAM, true dual-port: the bus, the fetch</sub></td></tr>
<tr><td><sub>line buffers (<a href="1.gowin/src/line_buffer.sv"><code>line_buffer.sv</code></a>)</sub></td><td><sub>3 x 2048 x 6 bit</sub></td><td><sub>block RAM: a palette and an index per pixel</sub></td></tr>
</table>

Part 1's 64 x 64 image took one block RAM. Thirty-two own images would take 32 of the chip's 46. Shared images cost 4, and a palette per sprite turns one ball into four.

**When to write:** the engine's own `vblank`, from the last shown pixel to the fetch of line 0. Registers, images and palettes written then show whole in the next frame.

## The swarm

[`swarm_fsm.sv`](1.gowin/src/swarm_fsm.sv) stands in for the program of part 4. At power-up it paints 4 images (a ball, a ring, a diamond, a box) and 4 palettes, in the first blanking. Then it lines the 32 up on row 328, 38 pixels apart. Each frame it moves every sprite 1 to 4 pixels each way, its speed taken from bits of its number, and stops it at an edge to turn: 96 bus writes a frame.

Lined up, all 32 cross the same 64 lines. Sprites 0 to 15 show, 16 to 31 do not, and LED0 lights. S1 held lines them up again and clears the flag. S2 held pauses.

## The simulation

[`tb_lab_20_2.sv`](2.sim/tb_lab_20_2.sv) watches both buses and keeps its own model of the tiles, the sprites and the overflow flag. It checks every pixel of every checked frame against that model, found its own way: front to back, the first solid pixel of the first 16 sprites on the line. The engine works back to front, so a mix-up shows. It also checks:
- the swarm: each sprite moves its own speed or stops at an edge, inside the screen; pause; restart;
- the overflow flag against the model's at each frame's end;
- writes only while `vblank` is 1;
- the bus: all 96 registers, STATUS, 64 palette entries and 16384 image pixels read back;
- four scenes, a frame each: **limit 16** (16 boxes on a row: no overflow), **limit 17** (one more, 32 lines too full: overflow; STATUS reads 1, write 1 clears it), **priority** (a ring over a box, sprites stacked: 6338 pixels decided by number, 3220 seen through a hole), **clipping** (boxes half off, all but one pixel off and just off each edge and corner, one at X = 2000).

Two runs: 16 a line, then 8 (`LINE_MAX`, a parameter). The line-up from the simulation: the right half of the row is missing. Then the priority scene, twice larger: the ring's hole shows the box behind it, and the tiles show through both. Last, the swarm 45 frames on, spread out.

<div align="center">
  <img alt="The first checked frame: lab 3's tiles, a row of 16 sprites on the left half, balls, rings, diamonds and boxes in red, blue, green and purple; the right half of the row is empty" width="100%" src="../0.doc/lab20-2-sim-lineup.png">
  <img alt="The priority scene, twice larger: a red ring over a blue and yellow box, the box seen through the ring's hole; a green ball and an orange diamond behind them; on the right an orange ring over a red box, and a blue ball beside them" width="49%" src="../0.doc/lab20-2-sim-priority.png">
  <img alt="The swarm 45 frames on: the 32 sprites spread over the screen at their own speeds" width="49%" src="../0.doc/lab20-2-sim-swarm.png">
</div>

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.41.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-17:

<table>
<tr><th><sub>Check</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub>Verilator lint (<code>-Wall</code>); HDMI pin bench (timing at the pins)</sub></td><td><sub>✅ 0 findings; ✅ 2 frames</sub></td></tr>
<tr><td><sub><code>tb_lab_20_2</code>, Verilator, both runs: 4 min with the lint and the pin bench (the runs: 10 s each)</sub></td><td><sub>✅ 15 frames, 13 824 000 pixels: 463 938 of the sprites; 9 frames with overflow; 33 096 bus reads; 0 writes outside <code>vblank</code></sub></td></tr>
<tr><td><sub><code>tb_lab_20_2</code>, JanusHDL <code>--strict --xprop merge</code>, both runs</sub></td><td><sub>✅ the same counts as Verilator, both runs; 10 min with the lint and the pin bench</sub></td></tr>
<tr><td><sub>Planted bugs: the scan from sprite 31 down; transparent pixels written; 17 kept a line; no clearing</sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> all four fail the bench, at the first frame</sub></td></tr>
<tr><td><sub>eduBOS5 <code>run-lint.sh</code>, all phases; <code>run-format.sh --check</code>; LintCrux</sub></td><td><sub>✅ 0 findings (1 waived: the image RAM's read register needs no reset); ✅; ✅ 0 findings</sub></td></tr>
<tr><td><sub>Gowin, 1280 x 720 RB2</sub></td><td><sub>timing met: pixel clock 60.48 MHz, Fmax 64.5 MHz; 1301 LUT+ALU, 42 RAM16, 357 FF, 17 BSRAM (lab 3's 10, 4 images, 3 line buffers), 2 DSP</sub></td></tr>
<tr><td><sub>Apicula (Yosys, nextpnr-himbaechel)</sub></td><td><sub>timing met: Fmax 66.6 MHz; 2179 LUT4, 798 ALU, 625 DFF, 44 RAM16SDP4, 17 BSRAM, 4 MULT9X9</sub></td></tr>
</table>

The slowest path in Gowin is still the image painter's squares, used only at power-up, as in part 1.

**Status:** simulated and built; board test pending.

## Try it yourself

1. Set `LINE_MAX` to 8, the NES's number, and run the bench. Where do the sprites vanish now?
2. Draw the slots first to last instead. Which sprite is in front now, and which bench check fails?
3. Flicker, the NES way: in odd frames, give the sprites the numbers in reverse. Each one is drawn at least every other frame.
4. A 21st slot does not fit in 1360 clocks. Draw 2 pixels a clock (two image reads a clock, a line buffer 2 pixels wide): how many sprites a line then?
5. Bold: two line buffers instead of three, cleared right behind the video's read. What does a synthesis tool then need to add, and why?

## Build and run

Simulation (WSL or Linux; [JanusHDL](https://que.no/janushdl) 0.41, [Verilator](https://verilator.org) 5):

```sh
bash 2.sim/run-sim.sh                    # JanusHDL: lint, pin bench, both runs
SIMS=verilator bash 2.sim/run-sim.sh     # Verilator: the same, in 4 min
WAVES=1 SIMS=verilator bash 2.sim/run-sim.sh   # also tb_lab_20_2.fst for WaveCrux
```

`2.sim/output/frame.ppm` is the line-up frame: open it with an image viewer, or `convert frame.ppm frame.png`.

Board (Gowin EDA 1.9.12, on a Windows path), or open tools only (Apicula):

```sh
cd 1.gowin
gw_sh ../../../02.HDMI123/run-gowin.tcl          # -> impl/pnr/lab_20_2.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_20_2.fs

cd ..
bash 3.apicula/run-apicula.sh                    # -> 3.apicula/build/top.fs
```

On the board: an HDMI monitor that takes 1280 x 720 RB2. The 32 sprites start on one row, the right half missing, LED0 on. They spread out and the missing ones come back; LED0 stays on. Hold S1: they line up again, the flag clears and sets at once. Hold S2: everything stops.

## Go further

- [NES PPU sprite evaluation](https://www.nesdev.org/wiki/PPU_sprite_evaluation) (NESdev wiki): the same scan, 8 a line, and its famous overflow bug.
- [Project F, Hardware Sprites](https://projectf.io/posts/hardware-sprites/): sprites on an FPGA from scratch, step by step, in SystemVerilog.
- [Painter's algorithm](https://en.wikipedia.org/wiki/Painter%27s_algorithm): draw the back first, the idea behind our priority.

[Next: Videosprites lab 3: stretch, mirror, animation >](../LAB_3---StretchMirror/README.md)<!-- nav -->

-----------
#### End-of-Document
