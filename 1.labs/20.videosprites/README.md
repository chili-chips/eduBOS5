[Back to **eduBOS5**](../../README.md)

# Videosprites (planned)

The picture twin of [18.soundsprites](../18.soundsprites): mega-characters on steroids. A tile of [3.fake-frame-buffer](../3.fake-frame-buffer) sits on the 32x24 grid; a sprite goes anywhere, to the pixel, and floats over the tiles.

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

**The real-life concept:** compositing layers in hardware, as the arcade machines and home consoles of the '80s did: what the hardware does per pixel, so the CPU only does a few writes per frame.

**Next:** [21.TetriSaraj-Full](../21.TetriSaraj-Full).

-----------
#### End-of-Document
