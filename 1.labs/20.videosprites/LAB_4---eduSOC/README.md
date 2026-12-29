[< Prev: Videosprites lab 3: stretch, mirror, animation](../LAB_3---StretchMirror/README.md) · [Back to **Videosprites**](../README.md) · [Next: Videosprites lab 5: multiplexing and flicker >](../LAB_5---Multiplex/README.md)<!-- nav -->

# Videosprites lab 4: sprites on eduSOC

Eight balls bounce around eduSOC's text screen. When two touch, both flash white; when one hits a wall of tiles, it turns back. The program never compares two positions: the sprite engine sees every touch while it draws, and tells the CPU once a frame, in the blanking, with an interrupt.

**What you'll build:** part 3's engine beside eduSOC's video, on its own bus page, `0x6000_0000`. Its control registers come from a SystemRDL file, as eduSOC's own. Two new things in hardware: **collision flags**, sprite on sprite (with the first pair) and sprite on a tile, and a **raster interrupt** at a line the CPU picks. The bounce is now a C program, [`sprites_bounce.c`](../../../4.sw/examples/sprites_bounce.c).

<div align="center">
  <img alt="The blocks of lab_20_4. The eduBOS5 CPU at 108 MHz reaches io_split; page 6, 0x6000_0000, goes through spr_bridge (108 MHz to the pixel clock, req and ack) into spr_soc, at the pixel clock. Inside: sprite_engine, part 3's with collisions (sprite on sprite: both bits and the first pair; sprite on a tile: its bit); raster (x = 0 and y = RASTER); spr_csr, from spr.rdl by PeakRDL: STATUS (overflow, time over, raster; write 1 to clear), IRQ_EN, RASTER, BGKEY, COLL_SS, COLL_ST, COLL_PAIR, BEAM. Words 0x80 to 0x87 are spr_csr, the rest X, Y, CTRL, ATTR, palettes, images. irq = STATUS.raster and IRQ_EN.raster goes back to the CPU's irq_ext through 2 flops. eduSOC's video gives x, y and the tile pixel; the sprites' pixel goes to HDMI, 1280 x 720 at 60 Hz" width="100%" src="../0.doc/lab20-4-blocks.png">
</div>

## Two clocks, one page

The CPU runs at 108 MHz; the engine at the pixel clock, 74.25 MHz. [`spr_bridge.sv`](1.gowin/src/spr_bridge.sv) crosses between them: the CPU's access waits for the engine's ack, a few clocks. [`spr_soc.sv`](1.gowin/src/spr_soc.sv) splits the page: 8 words go to the control registers, the rest to the engine as in part 3. In C, a word `w` is at `0x6000_0000 + 4w` ([`sprites_soc.h`](../../../4.sw/drivers/sprites_soc.h)):

<table>
<tr><th><sub>Word</sub></th><th><sub>Name</sub></th><th><sub>What</sub></th></tr>
<tr><td><sub><code>0x0000</code>..<code>0x007F</code></sub></td><td><sub>sprite <i>n</i>: X, Y, CTRL, ATTR</sub></td><td><sub>as in <a href="../LAB_3---StretchMirror/README.md">part 3</a></sub></td></tr>
<tr><td><sub><code>0x0080</code></sub></td><td><sub>STATUS</sub></td><td><sub>bit 0 overflow, 1 time over, 2 raster; sticky, write 1 to clear</sub></td></tr>
<tr><td><sub><code>0x0081</code>, <code>0x0082</code></sub></td><td><sub>IRQ_EN, RASTER</sub></td><td><sub>bit 2: the raster interrupt on; the line it comes at (0..749)</sub></td></tr>
<tr><td><sub><code>0x0083</code></sub></td><td><sub>BGKEY</sub></td><td><sub>RGB444: the tile colour a sprite behind shows over</sub></td></tr>
<tr><td><sub><code>0x0084</code>..<code>0x0086</code></sub></td><td><sub>COLL_SS, COLL_ST, COLL_PAIR</sub></td><td><sub>the last frame's: a bit a sprite that touched another; that touched a tile; the first pair, <code>{valid, b, a}</code>, <code>a</code> in front</sub></td></tr>
<tr><td><sub><code>0x0087</code></sub></td><td><sub>BEAM</sub></td><td><sub>the line being shown now</sub></td></tr>
<tr><td><sub><code>0x0100</code>..</sub></td><td><sub>palettes, images</sub></td><td><sub>as in part 3</sub></td></tr>
</table>

The registers are written once, in [`spr.rdl`](1.gowin/src/spr.rdl). [`make-csr.sh`](1.gowin/make-csr.sh) makes the RTL with PeakRDL and the C header from it, so the hardware and the program cannot disagree on a bit.

## Collisions for free

<div align="center">
  <img alt="Collisions for free. Ball 1 drawn first, ball 0 over it: where 0 lands on a pixel 1 left, COLL_SS gets bits 0 and 1 and COLL_PAIR = {valid, b = 1, a = 0}; ball 2 over a red tile that is not BGKEY: COLL_ST bit 2. The draw, one clock a pixel: read the drawn buffer at x (the same port as the clear); the next clock write the sprite's pixel, and if a pixel of sprite k was there, a touch: bits n and k, the first pair a frame kept. At the screen, the shown sprite over a tile not BGKEY sets its bit. At the frame's end the bits go to the registers and clear. Below, a frame of 750 lines: picture 0 to 719, blanking 720 to 749; at line 360 the balls' body colours go darker and RASTER = 720; at line 720 the program reads the collisions, flashes, moves, bounces, sets the colours back and RASTER = 360" width="100%" src="../0.doc/lab20-4-coll.png">
</div>

- **A touch is a pixel already there.** The draw writes one pixel a clock into the drawn line buffer. It now reads that pixel first, on the buffer's free port, and an entry carries its sprite's number. Not transparent there? Two sprites touch. A line buffer entry grows from 7 bits to 12; no other memory.
- **Sprite on a tile** is checked at the screen: the front sprite's pixel over a tile other than BGKEY. A ball touching a text line counts; a ball on the black background does not.
- **A frame's worth.** The bits gather while the frame is drawn, and at its last line they move to COLL_SS, COLL_ST and COLL_PAIR. The CPU reads a whole frame in the blanking, and nothing changes under it. The VIC-II cleared its flags on a read instead, so a game had to read them at the right time.

## The raster interrupt

STATUS.raster sets at pixel 0 of the line in RASTER. With IRQ_EN on, it is eduSOC's external interrupt, until the handler writes 1 to clear it. One line is 22.2 µs: 2400 CPU clocks, plenty for a short handler.

[`sprites_bounce.c`](../../../4.sw/examples/sprites_bounce.c) uses two a frame:
- **line 720**, the picture is out: read the collisions; give the touching balls the flash palette; move every ball, turning it back at a wall it touched; set RASTER to 360.
- **line 360**, half way down: darker body colours for the lower half, the same balls; set RASTER back to 720. A **raster split**: one palette shows as two. C64 games split the screen like this for a score line or a second sky.

`main` sets up and waits; all the motion is in the interrupt. Its first frames are also a test: balls 0 and 1 start on each other, ball 2 on a wall, and the UART says `pass` when frame 2's flags show both.

## The simulation

Two benches ([`run-sim.sh`](2.sim/run-sim.sh)):
- [`tb_spr_soc.sv`](2.sim/tb_spr_soc.sv): the sprites' side from the CPU's bus, through the bridge, to the pixel. Its model checks every pixel of 5 frames and each frame's COLL_SS, COLL_ST and COLL_PAIR. Scenes: **touch** (pairs, a ball in a ring's hole: no touch, one on the tiles, one behind), **stretch**, **budget** (the 7th x4 sprite not drawn: no touch from it), **limit** (17 on a line), **apart**. Then the raster interrupt at lines 0, 1, 360, 719, 720 and 749, and every register, palette and image read back.
- [`tb_lab_20_4.sv`](2.sim/tb_lab_20_4.sv): the whole chip running `sprites_bounce`. It checks the program's `pass`, every raster interrupt at its line and cleared within it, the colour writes at their lines, and the flash. Frame 3 as a PNG:

<div align="center">
  <img alt="The chip bench's frame: eduSOC's text line 'lab 20, part 4: sprites on eduSOC' at the top left; balls 0 and 1 overlap, both white: flashing; ball 2, blue, on a red block of tiles; a big red ball x2 touching a cyan wall on the right; red, blue and green balls in the lower half, darker: the raster split at line 360; a brown wall of tiles" width="100%" src="../0.doc/lab20-4-sim-frame.png">
</div>

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, Gowin EDA 1.9.12.04, xPack RISC-V GCC 15.2:

<table>
<tr><th><sub>Check</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub><code>tb_spr_soc</code>, Verilator (26 s)</sub></td><td><sub>✅ 5 frames, 4 608 000 pixels: 261 182 of the sprites, 2064 hidden by the tiles; 5 collision scenes; 6 raster interrupts; 33 511 bus writes, 11 147 reads</sub></td></tr>
<tr><td><sub><code>tb_spr_soc</code>, JanusHDL <code>--strict --xprop merge</code> (43 s)</sub></td><td><sub>✅ the same as Verilator</sub></td></tr>
<tr><td><sub><code>tb_lab_20_4</code>, Verilator (15 s, 75 ms simulated)</sub></td><td><sub>✅ <code>sprites_bounce: pass</code> (frame 2: COLL_SS <code>0x3</code>, COLL_ST <code>0x44</code>, pair 0 over 1); 7 raster interrupts, each at its line and cleared within 87 pixel clocks; 21 colour writes at their line; balls 0 and 1 flash</sub></td></tr>
<tr><td><sub>eduBOS5 <code>run-lint.sh</code>; <code>run-format.sh --check</code></sub></td><td><sub>✅ 0 findings of this part in every phase (the waived ones with their reason); linted alone, soc_pkg shows 2 unused parameters that eduSOC's other tops use; ✅ formatted</sub></td></tr>
<tr><td><sub>Gowin (placer 3: <a href="1.gowin/run-gowin.tcl">why</a>)</sub></td><td><sub>✅ timing met: CPU 108 MHz (Fmax 112.2), pixel clock 74.25 MHz (Fmax 82.6); 12 491 logic of 20 736 (9735 LUT, 1556 ALU, 200 RAM16), 6533 FF, 45 of 46 BSRAM, 6 DSP; eduSOC + 1407 logic, 586 FF, 14 BSRAM; memories mapped as by Yosys (<code>check-gowin-ram.py</code>)</sub></td></tr>
<tr><td><sub>Apicula (Yosys, nextpnr-himbaechel), seed 1</sub></td><td><sub>places and routes; ❌ CPU 56.1 MHz (108 needed), ❌ pixel clock 55.4 MHz (74.25 needed): the worst path of each is the reset as data (<a href="../../../6.build/top_build.Apicula/README.md#the-labs">top_build.Apicula</a>), and nextpnr has no multicycle paths for the CPU (<a href="https://github.com/YosysHQ/nextpnr/issues/1910">nextpnr#1910</a>); 13 719 LUT4, 3056 ALU, 8028 DFF, 200 RAM16SDP4, 45 BSRAM, 1 MULT36X36, 7 MULT18X18, 2 MULT9X9</sub></td></tr>
<tr><td><sub>Firmware</sub></td><td><sub>2360 of 32 768 bytes of IMEM</sub></td></tr>
</table>

**Status:** simulated and built; board test pending.

## Try it yourself

1. Move the split from line 360 to the line of the text at the top: the title in one colour, the balls in another.
2. Count the touches a second and print them on the UART. Why must the count come from the interrupt, not `main`?
3. Make the balls bounce off each other, not only flash: COLL_PAIR names two. What about a third ball in the same touch?
4. Put ball 7 behind the tiles (ATTR bit 6). Does it still set its COLL_ST bit over a wall?
5. Bold: a second pair register, for the last touch of a frame as well as the first. What does it cost?

## Build and run

Simulation (WSL or Linux; [Verilator](https://verilator.org) 5, [JanusHDL](https://que.no/janushdl) 0.42; the RISC-V GCC builds the program):

```sh
bash 2.sim/run-sim.sh                          # both benches; JanusHDL runs tb_spr_soc only
SIMS=verilator bash 2.sim/run-sim.sh           # Verilator only, under a minute
WAVES=1 SIMS=verilator bash 2.sim/run-sim.sh   # also the .fst files for WaveCrux
```

`2.sim/output/lab20-4_0001.png` is the chip bench's frame; `frame.ppm` the unit bench's first.

Board (Gowin EDA 1.9.12):

```sh
bash 1.gowin/run-gowin.sh prep                 # WSL: the program, the constraints
cd 1.gowin && gw_sh run-gowin.tcl              # Windows: -> build/lab_20_4/impl/pnr/lab_20_4.fs
openFPGALoader -b tangnano20k build/lab_20_4/impl/pnr/lab_20_4.fs

bash 3.apicula/run-apicula.sh                 # open tools only: misses timing (Results)
```

After a change to `spr.rdl`: `bash 1.gowin/make-csr.sh`.

On the board: an HDMI monitor at 1280 x 720, 60 Hz. The balls bounce; two that meet flash white; the lower half of the screen shows them darker. The UART (115 200 baud) prints `pass` at start.

## Go further

- [VIC-II collisions](https://www.c64-wiki.com/wiki/Sprite#Collision_detection) (C64-Wiki): the two registers this part copies, and their clear-on-read.
- [Raster interrupt](https://www.c64-wiki.com/wiki/Raster_interrupt) (C64-Wiki): split screens and more colours than a palette holds.
- [SystemRDL and PeakRDL](https://peakrdl-regblock.readthedocs.io/) (PeakRDL docs): registers written once, RTL and C made from them.

[Next: Videosprites lab 5: multiplexing and flicker >](../LAB_5---Multiplex/README.md)<!-- nav -->

-----------
#### End-of-Document
