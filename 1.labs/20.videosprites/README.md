[< Prev: 19. Soundblaster](../19.soundblaster/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# Videosprites (planned)

Mario, Pac-Man's ghosts, the fighter in Galaga: none of them were drawn by the CPU. A piece of video hardware pasted them over the background, 60 times a second. Build that hardware.

**What you'll build:** the picture twin of [18.soundsprites](../18.soundsprites): mega-characters on steroids. A tile of [03.fake-frame-buffer](../03.fake-frame-buffer) sits on the 40x30 grid of 32x24-pixel tiles; a sprite goes anywhere, to the pixel, and floats over the tiles.

| | Mega-character (lab 3) | Sprite (this lab) |
|---|---|---|
| position | a grid cell: `row`, `col` | any pixel: `x`, `y`, moved by two register writes |
| how many | one per cell, the whole screen | a few, each with its own registers |
| background | it *is* the background | drawn over it: a transparent colour lets the tiles show through |
| order | none | a priority: which sprite is in front |
| extras | | mirror, hit detection: two sprites' solid pixels on the same spot |

## Like the Commodore 64's VIC-II, only bigger

The C64's video chip, the **VIC-II** (MOS 6567/6569, 1982), made sprites famous at home. Ours follows its register model, with an FPGA's room:

| | VIC-II | This lab |
|---|---|---|
| how many | 8 | 32 or more: a parameter |
| size | 24x21 pixels | up to 64x64, at 1280x720 |
| colours | 1, or 3 in multicolour mode (pixels twice as wide) | 15 per sprite from an RGB444 palette, plus transparent |
| stretch | x2 wide, x2 tall | x1, x2, x4, each way |
| mirror | no | horizontal and vertical |
| priority | over or under the background, per sprite | the same, and between sprites by their number |
| collisions | sprite-sprite and sprite-background registers | the same, plus which pair hit |
| images | in the 64 KB the CPU shares | in block RAM, more in the [SDRAM](../12.SDRAM) |
| more than the chip has | reuse sprites lower on the screen, from a raster interrupt (multiplexing) | the same trick works, as an exercise |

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

| Machine, chip | Sprites | What it teaches |
|---|---|---|
| Atari 2600, TIA (1977) | 2 "players", 2 "missiles", a ball; no frame buffer at all | racing the beam: the CPU rewrites the registers on every line |
| TI-99/4A, TMS9918 (1979) | 32 sprites, 4 per line | the name: its designers at TI called them sprites; the per-line limit and its flicker. Also in MSX and ColecoVision |
| Atari 400/800, ANTIC + GTIA (1979) | 4 players and 4 missiles, the screen's full height | a video coprocessor (ANTIC) running a display list; its designer, Jay Miner, later led the Amiga's chips |
| Commodore 64, VIC-II (1982) | 8 sprites, 24x21 | this lab's model (above) |
| NES, PPU (1983) | 64 sprites, 8 per line | the sprite table (OAM), loaded by DMA every frame; sprites chosen per line, as our line buffer does |
| Amiga, Denise + Copper + Blitter (1985) | 8 sprites, 16 pixels wide, any height | the Copper reuses sprites down the screen in hardware; the Blitter draws "bobs" into the frame buffer |
| Apple II (1977) | none | the counter-example: the CPU draws every shape into the frame buffer, and XORs it away to move it; what sprite hardware saves |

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

| Machine | Project |
|---|---|
| Atari 2600 | [Atari2600_MiSTer](https://github.com/MiSTer-devel/Atari2600_MiSTer) |
| ColecoVision (TMS9918) | [ColecoVision_MiSTer](https://github.com/MiSTer-devel/ColecoVision_MiSTer) |
| Atari 800XL | [Atari800_MiSTer](https://github.com/MiSTer-devel/Atari800_MiSTer) |
| Commodore 64 | [C64_MiSTer](https://github.com/MiSTer-devel/C64_MiSTer) |
| NES | [NES_MiSTer](https://github.com/MiSTer-devel/NES_MiSTer) |
| Amiga | [Minimig-AGA_MiSTer](https://github.com/MiSTer-devel/Minimig-AGA_MiSTer) |
| Apple II | [Apple-II_MiSTer](https://github.com/MiSTer-devel/Apple-II_MiSTer) |

**The real-life concept:** compositing layers in hardware, as the arcade machines and home consoles of the '80s did: what the hardware does per pixel, so the CPU only does a few writes per frame.

## Go further

- [Project F, Hardware Sprites](https://projectf.io/posts/hardware-sprites/) (SystemVerilog, MIT): small sprites on an FPGA's video output, from scratch, step by step.
- [Sprite (computer graphics)](https://en.wikipedia.org/wiki/Sprite_(computer_graphics)): the history, machine by machine.
- [Racing the Beam](https://en.wikipedia.org/wiki/Racing_the_Beam): how the Atari 2600 did it with almost no hardware.

[Next: 21. TetriSaraj, the full game >](../21.TetriSaraj-Full/README.md)<!-- nav -->

-----------
#### End-of-Document
