[< Prev: Videosprites lab 5: multiplexing and flicker](../LAB_5---Multiplex/README.md) · [Back to **Videosprites**](../README.md) · [Next: 21. TetriSaraj, the full game >](../../21.TetriSaraj-Full/README.md)<!-- nav -->

# Videosprites lab 6: a Copper and a blitter

Part 5 moved sprites down the screen from an interrupt: the CPU had to be there at the right line. The Amiga gave that job to the **Copper**, a tiny co-processor that runs a list of register writes, each when the beam reaches its line. The CPU writes the list once and goes to sleep. The Amiga's other helper, the **blitter**, draws shapes into memory: a "bob" (blitter object) is a picture drawn into the screen, not laid over it as a sprite is.

**What you'll build:** both, inside part 4's sprite block (`spr_soc`), with no change to eduSOC's bus. Then a C program, [`sprites_copper.c`](../../../4.sw/examples/sprites_copper.c), that shows 32 balls in 4 colours from 8 sprites with the CPU idle, and moves the same smiley three ways: as a bob in C, as a bob by the blitter, and as a hardware sprite. It measures what each costs.

<div align="center">
  <img alt="Block diagram of lab_20_6. The CPU at 108 MHz, io_split on page 6, spr_bridge to the pixel clock, into spr_soc at 74.25 MHz. Inside spr_soc: part 4's sprite_engine with 32 sprites, palettes and collisions; new, the copper: a list of 256 writes {line, word, value} in a block RAM, run from entry 0 each frame by the beam; its writes go to the engine when the CPU's leave a clock free. The registers, spr6_csr from spr6.rdl: part 4's eight, COP_CTRL, COP_STAT, BLT_GLYPHS (A, A', B, D), BLT_CTRL (shift, rows, minterm, start), BLT_STAT (busy). New, the blitter: one glyph, 16 rows, D = minterm(({A', A} >> shift), B). It reaches video_blit, eduSOC's video with one change: the glyph RAM's port A is the CPU's, port B is the screen's in the picture and the blitter's in the blanking. HDMI 1280 x 720 at 60 Hz" width="100%" src="../0.doc/lab20-6-blocks.png">
</div>

## The Copper

A list of 256 entries in a block RAM. Each entry is one 32-bit word: a **line** (10 bits), a **word** of the sprite block (9 bits: a sprite's X, Y, CTRL, ATTR or a palette entry) and a **value** (12 bits). The CPU writes the list at `0x6000_1000` and sets COP_CTRL.on.

- **Each frame** the Copper starts at entry 0. It reads an entry and waits until the beam reaches its line, then writes the value, reads the next, and so on. Line 1023 ends the list.
- **When:** the entries for line L run in the blanking before L, two pixel clocks each. A palette entry shows from line L, since the screen reads the palette at every pixel. A sprite's X or Y shows from line L + 1, since the engine draws a line one line ahead.
- **Who goes first:** the CPU. The Copper writes in the clocks the bus bridge leaves free; it never takes a CPU access away.
- **COP_STAT.pc** says which entry runs now: a program can see how far down the list the frame is.

The demo: 8 sprites, 4 bands of 180 lines, 17 entries a band (X and Y of 8 sprites, and the band's colour). 68 entries, written once in 2593 CPU clocks; after that, **0 CPU clocks a frame** for 32 balls in 4 colours.

<div align="center">
  <img alt="The Copper: writes that wait for the beam. Left, the list: line, word, value; line 0: X of sprite 0 is 40, Y of 0 is 20, and so on, palette 0 entry 2 is red; line 180: X of 0 is 70, Y of 0 is 212, palette 0 entry 2 is green; line 1023: the end. Right, the screen in 4 bands, red, green, blue and yellow balls numbered 0 to 3: the same sprites in every band. Bottom: one line of 1650 pixel clocks, 1280 of picture and 370 of blanking, where the Copper runs. A palette entry shows from line L on; a sprite's X and Y from line L + 1, as the engine draws one line ahead" width="100%" src="../0.doc/lab20-6-copper.png">
</div>

## The bob: a shape drawn into the text screen

eduSOC's screen is text: 160 x 45 cells, each a glyph (8 x 16 pixels, from a RAM of 256 glyphs) in 2 colours. There is no frame buffer of pixels. A bob here is new glyphs: a 16 x 16 smiley at any pixel covers 3 x 2 cells, so the program makes 6 glyphs each frame and points the 6 cells at them.

Each glyph takes two **blits**, 16 rows each:

1. **cut**: the cell's old glyph (B) with the smiley's disc (A) cut out: `D = B and not A`.
2. **draw**: the smiley's lines (A) on top: `D = D or A`.

A row of the smiley spans two glyph columns, so a blit reads two source glyphs (A and A'), shifts the pair by 0 to 7 pixels and keeps 8 bits: `({A', A} >> shift)`. A vertical offset (vofs) says which smiley row lands on each glyph row. A 4-bit truth table, the **minterm**, combines the shape bit with the B bit: 0xE for OR, 0x2 for cut. The Amiga's blitter has 3 sources and an 8-bit table; 2 sources do it here.

<div align="center">
  <img alt="A bob: a shape drawn into the text screen. A 16 x 16 smiley at shift 5 and 6 rows down covers 3 x 2 blue cells. Each of the 6 glyphs takes two blits: cut, D = B and not mask (minterm 0x2), and draw, D = D or shape (minterm 0xE). {A', A} >> shift gives each cell's 8 pixels; vofs says which shape row lands on each glyph row. Then 6 cells point at the 6 new glyphs, after last frame's 6 go back. The minterm truth table: for A, B = 00, 01, 10, 11, OR 0xE gives 0, 1, 1, 1 and CUT 0x2 gives 0, 1, 0, 0. The colour clash: a cell has 2 colours, so the letters under the bob turn yellow too, as on the ZX Spectrum; a hardware sprite has 15 colours of its own" width="100%" src="../0.doc/lab20-6-bob.png">
</div>

**The colour clash.** A cell has 2 colours, so the letters next to the smiley in its 6 cells turn yellow too: the ZX Spectrum's attribute clash. A hardware sprite has its own 15 colours and sits over the tiles: nothing under it changes.

## Where the blitter gets the glyph RAM

The CPU writes glyphs through eduSOC's bus, one byte an access. A blitter on that bus would be a second bus master: a change to eduSOC's fabric, its arbiter, every lab on it. This one needs none.

The glyph RAM is a dual-port block RAM. Port A is the CPU's. Port B is the screen's, and the screen reads it only while it draws the picture. In the blanking (the right edge of every line, 370 of 1650 clocks, and 30 whole lines at the bottom) port B is idle. The blitter uses it then. That takes a copy of eduSOC's `video.sv`, [`video_blit.sv`](1.gowin/src/video_blit.sv), with one mux on port B's address and a write enable; eduSOC's own file is unchanged.

A blit reads A, A' and B and writes D: 4 port clocks a row, 16 rows, and it pauses whenever the picture needs the port. The CPU sees about 290 pixel clocks a blit.

## What each costs

CPU clocks a frame to move one smiley (108 MHz: 1.8 million clocks a frame), measured by the program on the chip bench:

<div align="center">
  <img alt="What each costs, in CPU clocks a frame: soft bob, 12 blits in C: 25 820; blitter bob, 12 blits in hardware: 4748; hardware sprite, X and Y: 41; the Copper's 32 balls in 4 colours: 0. The CPU: the soft bob reads and writes every glyph row through the fabric, 768 accesses; the blitter bob writes 12 x 2 registers and waits, and writes the cells; the sprite is 2 writes; the Copper, the list once, then nothing. What it can do: bob, as many as the CPU has time for, 2 colours a cell, only in the grid of glyphs; sprite, 15 colours, any pixel, over or under, 32, 16 a line; Copper, any sprite or palette word at any line, 256 entries" width="100%" src="../0.doc/lab20-6-cost.png">
</div>

<table>
<tr><th><sub>Moves one 16 x 16 smiley</sub></th><th><sub>CPU clocks a frame</sub></th><th><sub>Hardware</sub></th></tr>
<tr><td><sub>bob in C, <code>blit_soft</code></sub></td><td><sub>25 820</sub></td><td><sub>none</sub></td></tr>
<tr><td><sub>bob by the blitter</sub></td><td><sub>4748</sub></td><td><sub>blitter + Copper: 592 logic, 198 FF, 1 BSRAM (the Copper's list)</sub></td></tr>
<tr><td><sub>hardware sprite</sub></td><td><sub>41</sub></td><td><sub>part 4's engine</sub></td></tr>
<tr><td><sub>32 balls by the Copper</sub></td><td><sub>0 (2593 once, for the list)</sub></td><td><sub>(above)</sub></td></tr>
</table>

The blitter bob is 5.4 times cheaper than the C one; the sprite is over 100 times cheaper again. A bob's strength is elsewhere: there is no limit of 32, and it changes the screen itself. `blit_soft` in C does what the blitter does, row for row: the same jobs give the same glyphs, and the program checks that they do.

## The simulation

Two benches, both self-checking.

- [`tb_copper_blit.sv`](2.sim/tb_copper_blit.sv): `spr_soc` alone, with a model of the glyph RAM. The Copper: 211 entries on 8 lines, for 9 frames. Each write must come at its line, in order, never early, and the first of a line within 6 clocks of the blanking; then a frame of CPU accesses next to it, and the Copper off. A palette split on the screen, checked at the pixel. The blitter: 200 random jobs, port B free in the blanking or at random, a start while busy; the whole glyph RAM against a model after each.
- [`tb_lab_20_6.sv`](2.sim/tb_lab_20_6.sv): the whole chip with the program. Copper frames: 32 balls of 64 lines from 8 sprites, each band's colour, no CPU access to the sprites. Bob frames: every tile pixel (5.5 million) as the cell and glyph RAMs say, and no CPU write to the screen while the picture is drawn. In one of them the program starts the blits at line 200, so each must wait for a line's blanking. The last text column is a solid glyph: a blitter that took port B a clock early would change its last pixel. The program's own test, `pass` on the UART.

<table><tr>
<td width="50%"><img alt="The Copper frame from the simulation: 32 balls, red, green, blue and yellow, 8 a band, from 8 sprites" width="100%" src="../0.doc/lab20-6-sim-copper.png"></td>
<td width="50%"><img alt="The bob frame from the simulation: blue text rows of 'eduBOS5'; a yellow smiley drawn into the text under 'soft bob' and under 'blitter bob', the letters next to it yellow too: the colour clash; under 'sprite' the same smiley as a hardware sprite, the letters around it unchanged" width="100%" src="../0.doc/lab20-6-sim-bobs.png"></td>
</tr></table>

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, Gowin EDA 1.9.12.04, xPack RISC-V GCC 15.2:

<table>
<tr><th><sub>Check</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub><code>tb_copper_blit</code>, Verilator (22 s)</sub></td><td><sub>✅ 9 frames, every Copper write at its line, in order; 200 blits, 3200 rows, the glyph RAM as the model; 85 980 bus writes, 92 214 reads</sub></td></tr>
<tr><td><sub><code>tb_copper_blit</code>, JanusHDL <code>--strict --xprop merge</code> (56 s)</sub></td><td><sub>✅ the same as Verilator</sub></td></tr>
<tr><td><sub><code>tb_lab_20_6</code>, Verilator (77 s, 361 ms simulated)</sub></td><td><sub>✅ <code>sprites_copper: pass</code>; 4 Copper frames of 32 whole balls in 4 colours, no CPU access; 6 bob frames, every tile pixel right, one of them with 12 blits in the picture; no CPU screen write in the picture</sub></td></tr>
<tr><td><sub>Planted bugs</sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> each fails a bench: a Copper write one line late (<code>&lt;=</code> as <code>&lt;</code>); a blitter row without its hold clock; port B the blitter's whenever it asks (17 pixels wrong); port B one clock early (3070 pixels wrong: the last pixel of each text line, a solid glyph)</sub></td></tr>
<tr><td><sub>eduBOS5 <code>run-lint.sh</code>; <code>run-format.sh --check</code></sub></td><td><sub>✅ 0 findings of this part in every phase, <code>strobe</code> included (the waived ones with their reason); linted alone, soc_pkg shows 2 unused parameters that eduSOC's other tops use; ✅ formatted</sub></td></tr>
<tr><td><sub>Gowin (placer 3, as part 4)</sub></td><td><sub>✅ timing met: CPU 108 MHz (Fmax 109.9), pixel clock 74.25 MHz (Fmax 85.1); 13 083 logic of 20 736 (10 310 LUT, 1573 ALU, 200 RAM16), 6731 FF, 46 of 46 BSRAM, 6 DSP; part 4 + 592 logic, 198 FF, 1 BSRAM (the Copper's list); memories mapped as by Yosys (<code>check-gowin-ram.py</code>)</sub></td></tr>
<tr><td><sub>Apicula (Yosys, nextpnr-himbaechel), seed 1</sub></td><td><sub>places and routes; ❌ CPU 59.6 MHz (108 needed), ❌ pixel clock 58.1 MHz (74.25 needed): the worst path of each is the reset as data (<a href="../../../6.build/top_build.Apicula/README.md#the-labs">top_build.Apicula</a>), and nextpnr has no multicycle paths for the CPU (<a href="https://github.com/YosysHQ/nextpnr/issues/1910">nextpnr#1910</a>); 14 035 LUT4, 3098 ALU, 8226 DFF, 200 RAM16SDP4, 46 BSRAM, 1 MULT36X36, 7 MULT18X18, 2 MULT9X9</sub></td></tr>
<tr><td><sub>Firmware</sub></td><td><sub>4268 of 32 768 bytes of IMEM</sub></td></tr>
</table>

**Status:** simulated and built; board test pending.

## Try it yourself

1. Add Copper entries that turn sprite 0 off (its CTRL word) at line 360 and on again at line 540. Which ball is gone, and why only one?
2. Read COP_STAT.pc from `main` in a loop and print where the beam is. How many entries a line can the blanking hold?
3. Draw 10 bobs. How many fit in a frame in C, and how many with the blitter?
4. Give each bob cell the colour of the letters under it, not yellow. What does the smiley look like now?
5. Bold: a third source, C, and an 8-bit minterm, as on the Amiga. Which bob needs it?

## Build and run

Simulation (WSL or Linux; [Verilator](https://verilator.org) 5, [JanusHDL](https://que.no/janushdl) 0.42; the RISC-V GCC builds the program):

```sh
bash 2.sim/run-sim.sh                          # both benches; JanusHDL runs tb_copper_blit only
TESTS=lab_20_6 bash 2.sim/run-sim.sh           # the chip: 2.sim/output/lab20-6-copper_0001.png, lab20-6-bobs_0001.png
WAVES=1 bash 2.sim/run-sim.sh                  # also the .fst files for WaveCrux
```

Board (Gowin EDA 1.9.12):

```sh
bash 1.gowin/run-gowin.sh prep                 # WSL: the program, the constraints
cd 1.gowin && gw_sh run-gowin.tcl              # Windows: -> build/lab_20_6/impl/pnr/lab_20_6.fs
openFPGALoader -b tangnano20k build/lab_20_6/impl/pnr/lab_20_6.fs

bash 3.apicula/run-apicula.sh                 # open tools only: misses timing (Results)
```

On the board: 32 balls in four colours for a few seconds, then the text screen with the smiley three times: the soft bob, the blitter bob and the sprite, bouncing. The UART (115 200 baud) prints the clocks a frame and `pass`.

## Go further

- [Copper](https://en.wikipedia.org/wiki/Original_Chip_Set#Copper) and [Blitter](https://en.wikipedia.org/wiki/Original_Chip_Set#Blitter) (Wikipedia, the Amiga's Original Chip Set).
- [Attribute clash](https://en.wikipedia.org/wiki/Attribute_clash) (Wikipedia): why ZX Spectrum games looked the way they did.

[Next: 21. TetriSaraj, the full game >](../../21.TetriSaraj-Full/README.md)<!-- nav -->

-----------
#### End-of-Document
