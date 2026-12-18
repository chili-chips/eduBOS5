[< Prev: Soundblaster lab 6: the operator, FM, feedback, 4-op, rhythm](../19.soundblaster/LAB_6---Operator/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: 21. TetriSaraj, the full game >](../21.TetriSaraj-Full/README.md)<!-- nav -->

# Videosprites (planned)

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
<tr><td><sub>how many</sub></td><td><sub>8</sub></td><td><sub>32 or more: a parameter</sub></td></tr>
<tr><td><sub>size</sub></td><td><sub>24x21 pixels</sub></td><td><sub>up to 64x64, at 1280x720</sub></td></tr>
<tr><td><sub>colours</sub></td><td><sub>1, or 3 in multicolour mode (pixels twice as wide)</sub></td><td><sub>15 per sprite from an RGB444 palette, plus transparent</sub></td></tr>
<tr><td><sub>stretch</sub></td><td><sub>x2 wide, x2 tall</sub></td><td><sub>x1, x2, x4, each way</sub></td></tr>
<tr><td><sub>mirror</sub></td><td><sub>no</sub></td><td><sub>horizontal and vertical</sub></td></tr>
<tr><td><sub>priority</sub></td><td><sub>over or under the background, per sprite</sub></td><td><sub>the same, and between sprites by their number</sub></td></tr>
<tr><td><sub>collisions</sub></td><td><sub>sprite-sprite and sprite-background registers</sub></td><td><sub>the same, plus which pair hit</sub></td></tr>
<tr><td><sub>images</sub></td><td><sub>in the 64 KB the CPU shares</sub></td><td><sub>in block RAM, more in the <a href="../12.SDRAM">SDRAM</a></sub></td></tr>
<tr><td><sub>more than the chip has</sub></td><td><sub>reuse sprites lower on the screen, from a raster interrupt (multiplexing)</sub></td><td><sub>the same trick works, as an exercise</sub></td></tr>
</table>

**Hardware:** a sprite engine beside the frame buffer, on the same pixel clock and the same writer port.
- per sprite: position, image, colours, stretch, mirror, priority, on/off;
- per line, in the blanking before it: find the sprites that cross the next line and draw them into a line buffer; a line buffer, not a check per pixel, is what lets many sprites fit; how many per line is the limit, and the reason old consoles flickered;
- per pixel: the line buffer's pixel over the tile, unless it is transparent or the tile has priority;
- collision flags the CPU can read, and a raster interrupt at a chosen line.

**Software:** smooth motion: move a sprite one pixel per frame, in the blanking; animation by switching its image; then more sprites than the hardware has, by multiplexing, as C64 games did.

## Try it yourself

1. A sprite that bounces off the screen edges, one pixel per frame.
2. Two sprites that flash when they collide, from the collision flags.
3. More sprites on a line than the hardware allows: the extras vanish. Show them in turns, frame by frame, as old consoles did, and they flicker instead.
4. Bold, the Amiga way: a small Copper (a list of register writes, each run when the beam reaches its line) that reuses the sprites down the screen without the CPU; and a blitter "bob" (a sprite copied into the frame buffer) next to a hardware sprite: what each costs.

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

[Next: 21. TetriSaraj, the full game >](../21.TetriSaraj-Full/README.md)<!-- nav -->

-----------
#### End-of-Document
