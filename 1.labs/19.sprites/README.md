[Back to **eduBOS5**](../../README.md)

# Sprites (planned)

Mega-characters on steroids. A tile of [3.fake-frame-buffer](../3.fake-frame-buffer) sits on the 32x24 grid; a sprite goes anywhere, to the pixel, and floats over the tiles.

| | Mega-character (lab 3) | Sprite (this lab) |
|---|---|---|
| position | a grid cell: `row`, `col` | any pixel: `x`, `y`, moved by two register writes |
| how many | one per cell, the whole screen | a few, each with its own registers |
| background | it *is* the background | drawn over it: a transparent colour lets the tiles show through |
| order | none | a priority: which sprite is in front |
| extras | | mirror, hit detection: two sprites' solid pixels on the same spot |

**Hardware:** a sprite engine beside the frame buffer, on the same pixel clock and the same writer port.
- per sprite: position, image, priority, on/off, mirror;
- per pixel: is `x`, `y` inside the sprite? then read its image; transparent? then the next sprite or the tile;
- per line: which sprites cross this line (the limit per line, the reason old consoles flickered);
- collision flags the CPU can read.

**Software:** smooth motion: move a sprite one pixel per frame, in the blanking; animation by switching its image.

**The real-life concept:** compositing layers in hardware, as the arcade machines and home consoles of the '80s did: what the hardware does per pixel, so the CPU only does a few writes per frame.

**Next:** [20.TetriSaraj-Full](../20.TetriSaraj-Full).

-----------
#### End-of-Document
