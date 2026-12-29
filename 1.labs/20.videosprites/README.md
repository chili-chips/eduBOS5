[< Prev: Soundblaster lab 12: the smallest OPL3](../19.soundblaster/LAB_12---SmallestChip/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: Videosprites lab 1: one sprite >](LAB_1---OneSprite/README.md)<!-- nav -->

# Videosprites

Mario, Pac-Man's ghosts, the fighter in Galaga: none of them were drawn by the CPU. A piece of video hardware pasted them over the background, 60 times a second. Build that hardware.

**What you'll build:** the picture twin of [18.soundsprites](../18.soundsprites): mega-characters on steroids. A tile of [03.fake-frame-buffer](../03.fake-frame-buffer) sits on the 40x30 grid of 32x24-pixel tiles; a sprite goes anywhere, to the pixel, and floats over the tiles.

<table>
<tr><th><sub></sub></th><th><sub>Mega-character (lab 3)</sub></th><th><sub>Sprite (this lab)</sub></th></tr>
<tr><td><sub>position</sub></td><td><sub>a grid cell: <code>row</code>, <code>col</code></sub></td><td><sub>any pixel: <code>x</code>, <code>y</code>, moved by two register writes</sub></td></tr>
<tr><td><sub>how many</sub></td><td><sub>one per cell, the whole screen</sub></td><td><sub>a few, each with its own registers</sub></td></tr>
<tr><td><sub>background</sub></td><td><sub>it <i>is</i> the background</sub></td><td><sub>drawn over it: a transparent colour lets the tiles show through</sub></td></tr>
<tr><td><sub>order</sub></td><td><sub>none</sub></td><td><sub>a priority: which sprite is in front</sub></td></tr>
<tr><td><sub>extras</sub></td><td><sub></sub></td><td><sub>mirror, hit detection: two sprites' solid pixels on the same spot</sub></td></tr>
</table>

## Like the Commodore 64's VIC-II, only bigger

The C64's video chip, the **VIC-II** (MOS 6567/6569, 1982), made sprites famous at home. Ours follows its register model, with an FPGA's room:

<table>
<tr><th><sub></sub></th><th><sub>VIC-II</sub></th><th><sub>This lab</sub></th></tr>
<tr><td><sub>how many</sub></td><td><sub>8</sub></td><td><sub>32 (the register map has room for 32)</sub></td></tr>
<tr><td><sub>size</sub></td><td><sub>24x21 pixels</sub></td><td><sub>64x64, stretched up to 256x256, at 1280x720</sub></td></tr>
<tr><td><sub>colours</sub></td><td><sub>1, or 3 in multicolour mode (pixels twice as wide)</sub></td><td><sub>15 per sprite from an RGB444 palette, plus transparent</sub></td></tr>
<tr><td><sub>stretch</sub></td><td><sub>x2 wide, x2 tall</sub></td><td><sub>x1, x2, x4, each way</sub></td></tr>
<tr><td><sub>mirror</sub></td><td><sub>no</sub></td><td><sub>horizontal and vertical</sub></td></tr>
<tr><td><sub>priority</sub></td><td><sub>over or under the background, per sprite</sub></td><td><sub>the same, and between sprites by their number</sub></td></tr>
<tr><td><sub>collisions</sub></td><td><sub>sprite-sprite and sprite-background registers</sub></td><td><sub>the same, plus which pair hit</sub></td></tr>
<tr><td><sub>images</sub></td><td><sub>in the 64 KB the CPU shares</sub></td><td><sub>in block RAM: 8 of 64x64, shared by the sprites</sub></td></tr>
<tr><td><sub>more than the chip has</sub></td><td><sub>reuse sprites lower on the screen, from a raster interrupt (multiplexing)</sub></td><td><sub>the same trick, in <a href="LAB_5---Multiplex/README.md">part 5</a></sub></td></tr>
</table>

**Hardware:** a sprite engine beside the frame buffer, on the same pixel clock and the same writer port.
- per sprite: position, image, colours, stretch, mirror, priority, on/off;
- per line, in the blanking before it: find the sprites that cross the next line and draw them into a line buffer; a line buffer, not a check per pixel, is what lets many sprites fit; how many per line is the limit, and the reason old consoles flickered;
- per pixel: the line buffer's pixel over the tile, unless it is transparent or the tile has priority;
- collision flags the CPU can read, and a raster interrupt at a chosen line.

<div align="center">
  <img alt="Three line buffers, one shown, one drawn, one cleared: each line they move on a job. One line of part 2, 1360 clocks to scale: 1280 visible pixels and the blank; the scan takes 32 clocks, then up to 16 sprites are drawn, 65 clocks each, the last slot first, and 286 clocks are spare" width="100%" src="0.doc/lab20-2-linebuf.png">
</div>

**Software:** smooth motion: move a sprite one pixel per frame, in the blanking; animation by switching its image; then more sprites than the hardware has, by multiplexing, as C64 games did.

## The steps

Six steps, each a page, each one build you can run on the board and in simulation. Steps 1 to 3 grow the engine with no CPU: a small state machine writes its registers, as a program will. Step 4 puts it on eduSOC, and from there the CPU drives.

**One rule for the memories:** up to 64 words deep, LUT RAM; deeper, block RAM; the same in Gowin and in Yosys.

<table>
<tr><th><sub>Lab</sub></th><th><sub>Topic</sub></th><th><sub>What you learn</sub></th></tr>
<tr><td><sub><a href="LAB_1---OneSprite/README.md">1</a></sub></td><td><sub>one sprite</sub></td><td><sub>position registers, a colour index and its palette, a transparent colour; three clocks a pixel, two ahead; move it in the blanking. A hardware writer bounces a ball</sub></td></tr>
<tr><td><sub><a href="LAB_2---LineBuffer/README.md">2</a></sub></td><td><sub>a line buffer, 32 sprites</sub></td><td><sub>while one line shows, find the sprites on the next and draw them into a line buffer: three buffers, shown, drawn, cleared; 1360 clocks a line as the budget; priority by number, the painter's way; the per-line limit and its sticky overflow flag. A hardware writer lines up 32 sprites and scatters them</sub></td></tr>
<tr><td><sub><a href="LAB_3---StretchMirror/README.md">3</a></sub></td><td><sub>stretch, mirror, animation</sub></td><td><sub>x1, x2, x4 each way and both mirrors, all in the address; an image number per sprite: animation is one register write; a sprite over or under the tiles, and the VIC-II's quirk; a clock budget a line and its time-over flag. A hardware writer shows Pac-Man chomping</sub></td></tr>
<tr><td><sub><a href="LAB_4---eduSOC/README.md">4</a></sub></td><td><sub>eduSOC: collisions, the raster interrupt</sub></td><td><sub>the engine beside eduSOC's video on its own bus page, two clocks bridged; its control registers from SystemRDL; collision flags, sprite-sprite with the first pair, sprite-tile, a frame at a time; an interrupt at a chosen line and a raster split. The bounce in C: balls that flash when they touch</sub></td></tr>
<tr><td><sub><a href="LAB_5---Multiplex/README.md">5</a></sub></td><td><sub>multiplexing, flicker</sub></td><td><sub>more sprites than the hardware, in C on part 4's chip: 64 balls from 32 sprites, sorted by y and moved down by the raster interrupt, as C64 games did; a full line shown in turns: flicker, as on the NES</sub></td></tr>
<tr><td><sub><a href="LAB_6---CopperBlitter/README.md">6</a></sub></td><td><sub>bold: a Copper and a blitter</sub></td><td><sub>the Amiga way, inside part 4's sprite block: a Copper list of register writes, each at its line, shows 32 balls in 4 colours from 8 sprites with the CPU idle; a blitter "bob" drawn into the text screen's glyphs, on the glyph RAM's free port, next to the same bob in C and a hardware sprite: what each costs</sub></td></tr>
</table>

## Try it yourself

1. A sprite that bounces off the screen edges, one pixel per frame: in hardware in [part 1](LAB_1---OneSprite/README.md), 32 of them in [part 2](LAB_2---LineBuffer/README.md), in C in [part 4](LAB_4---eduSOC/README.md).
2. Two sprites that flash when they collide, from the collision flags ([part 4](LAB_4---eduSOC/README.md)).
3. More sprites on a line than the hardware allows: the extras vanish ([part 2](LAB_2---LineBuffer/README.md)). Show them in turns, frame by frame, as old consoles did, and they flicker instead ([part 5](LAB_5---Multiplex/README.md)).
4. Bold, the Amiga way: a small Copper (a list of register writes, each run when the beam reaches its line) that reuses the sprites down the screen without the CPU; and a blitter "bob" (a shape drawn into the screen) next to a hardware sprite: what each costs ([part 6](LAB_6---CopperBlitter/README.md)).

## Who did it before

<table>
<tr><th><sub>Machine, chip</sub></th><th><sub>Sprites</sub></th><th><sub>What it teaches</sub></th></tr>
<tr><td><sub>Atari 2600, TIA (1977)</sub></td><td><sub>2 "players", 2 "missiles", a ball; no frame buffer at all</sub></td><td><sub>racing the beam: the CPU rewrites the registers on every line</sub></td></tr>
<tr><td><sub>TI-99/4A, TMS9918 (1979)</sub></td><td><sub>32 sprites, 4 per line</sub></td><td><sub>the name: its designers at TI called them sprites; the per-line limit and its flicker. Also in MSX and ColecoVision</sub></td></tr>
<tr><td><sub>Atari 400/800, ANTIC + GTIA (1979)</sub></td><td><sub>4 players and 4 missiles, the screen's full height</sub></td><td><sub>a video coprocessor (ANTIC) running a display list; its designer, Jay Miner, later led the Amiga's chips</sub></td></tr>
<tr><td><sub>Commodore 64, VIC-II (1982)</sub></td><td><sub>8 sprites, 24x21</sub></td><td><sub>this lab's model (above)</sub></td></tr>
<tr><td><sub>NES, PPU (1983)</sub></td><td><sub>64 sprites, 8 per line</sub></td><td><sub>the sprite table (OAM), loaded by DMA every frame; sprites chosen per line, as our line buffer does</sub></td></tr>
<tr><td><sub>Amiga, Denise + Copper + Blitter (1985)</sub></td><td><sub>8 sprites, 16 pixels wide, any height</sub></td><td><sub>the Copper reuses sprites down the screen in hardware; the Blitter draws "bobs" into the frame buffer</sub></td></tr>
<tr><td><sub>Apple II (1977)</sub></td><td><sub>none</sub></td><td><sub>the counter-example: the CPU draws every shape into the frame buffer, and XORs it away to move it; what sprite hardware saves</sub></td></tr>
</table>

### How the Apple II did without them

The Apple II had a 1 MHz 6502, a high-resolution screen of 280x192 pixels in 8 KB of ordinary memory, and no help from the video hardware: every moving thing was drawn by the CPU, byte by byte. Its games still ran smoothly, with tricks that are still in use:

- **XOR drawing:** draw a shape with XOR; draw it again with XOR at the same place and the background is back, without saving it. Moving = XOR at the old place, XOR at the new one.
- **Pre-shifted shapes:** each byte held 7 pixels (the eighth bit picked the colours), so moving a shape one pixel sideways means shifting every byte of it. Too slow at 1 MHz, so games stored 7 copies of each shape, one per shift: memory spent to save time.
- **Lookup tables:** the screen's rows are not in order in memory (row 1 is not right after row 0), so a table of 192 row addresses replaced the multiply.
- **Page flipping:** two screens in memory; the CPU draws on the hidden one, then one access to a switch shows it. No half-drawn shape is ever seen: double buffering.
- **Only what changed:** erase and redraw the moving shapes, never the whole screen.
- **Collisions by hand:** the CPU compares the shapes' boxes, or checks the bytes it is about to overwrite.

Each trick costs CPU time or memory that a sprite engine gives for free, and so only a few shapes could move at once. Double buffering, look-up tables and redrawing only what changed are still how software draws today.

## The same machines, in FPGAs

Open-source re-implementations, good reading next to this lab: each re-creates its machine's video chip in HDL, sprites included.

<table>
<tr><th><sub>Machine</sub></th><th><sub>Project</sub></th></tr>
<tr><td><sub>Atari 2600</sub></td><td><sub><a href="https://github.com/MiSTer-devel/Atari2600_MiSTer">Atari2600_MiSTer</a></sub></td></tr>
<tr><td><sub>ColecoVision (TMS9918)</sub></td><td><sub><a href="https://github.com/MiSTer-devel/ColecoVision_MiSTer">ColecoVision_MiSTer</a></sub></td></tr>
<tr><td><sub>Atari 800XL</sub></td><td><sub><a href="https://github.com/MiSTer-devel/Atari800_MiSTer">Atari800_MiSTer</a></sub></td></tr>
<tr><td><sub>Commodore 64</sub></td><td><sub><a href="https://github.com/MiSTer-devel/C64_MiSTer">C64_MiSTer</a></sub></td></tr>
<tr><td><sub>NES</sub></td><td><sub><a href="https://github.com/MiSTer-devel/NES_MiSTer">NES_MiSTer</a></sub></td></tr>
<tr><td><sub>Amiga</sub></td><td><sub><a href="https://github.com/MiSTer-devel/Minimig-AGA_MiSTer">Minimig-AGA_MiSTer</a></sub></td></tr>
<tr><td><sub>Apple II</sub></td><td><sub><a href="https://github.com/MiSTer-devel/Apple-II_MiSTer">Apple-II_MiSTer</a></sub></td></tr>
</table>

**The real-life concept:** compositing layers in hardware, as the arcade machines and home consoles of the '80s did: what the hardware does per pixel, so the CPU only does a few writes per frame.

## Go further

- [Project F, Hardware Sprites](https://projectf.io/posts/hardware-sprites/) (SystemVerilog, MIT): small sprites on an FPGA's video output, from scratch, step by step.
- [Sprite (computer graphics)](https://en.wikipedia.org/wiki/Sprite_(computer_graphics)): the history, machine by machine.
- [Racing the Beam](https://en.wikipedia.org/wiki/Racing_the_Beam): how the Atari 2600 did it with almost no hardware.

[Next: Videosprites lab 1: one sprite >](LAB_1---OneSprite/README.md)<!-- nav -->

-----------
#### End-of-Document
