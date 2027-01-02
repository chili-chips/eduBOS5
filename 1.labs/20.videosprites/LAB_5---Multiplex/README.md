[< Prev: Videosprites lab 4: sprites on eduSOC](../LAB_4---eduSOC/README.md) · [Back to **Videosprites**](../README.md) · [Next: Videosprites lab 6: a Copper and a blitter >](../LAB_6---CopperBlitter/README.md)<!-- nav -->

# Videosprites lab 5: multiplexing and flicker

64 balls bounce on the screen, but the engine has 32 sprites. Then 24 balls line up on one line, where only 16 fit, and none of them is lost: they flicker. Both are tricks of the 1980s, done in software, on the same hardware as [part 4](../LAB_4---eduSOC/README.md).

**What you'll build:** a C program, [`sprites_multiplex.c`](../../../4.sw/examples/sprites_multiplex.c), on part 4's bitstream. The raster interrupt moves sprites down the screen while it is drawn, as C64 games did. Then it turns the sprite numbers each frame, as NES games did. No new RTL: the hardware of part 4 already has all it needs.

<div align="center">
  <img alt="More sprites than the hardware has. Left, the screen in 4 bands of 180 lines, 16 balls each: the numbers on the balls are the sprites they use, 0 to 15 and 16 to 31 in bands 0 and 1, and the same numbers again in bands 2 and 3. Sprite 0 is free when ball 0 has gone by; the raster interrupt moves it down to ball 32. Each frame, in C: in the blanking, move the balls and sort them by y; balls 0 to 31 on sprites 0 to 31; ball i + 32 goes on sprite i % 32 at the line after ball i's last; RASTER is the first such line; each interrupt does every move due and sets RASTER to the next. A move must land between ball i's last line and ball i + 32's first. Right, flicker: 24 balls on one line, 16 fit; frame 0 shows balls 0 to 15, frame 1 balls 0 to 7 and 16 to 23, frame 2 balls 8 to 23: ball v on sprite (v + 8 t) % 24, the engine keeps the 16 lowest numbers, each ball shows 2 frames of 3" width="100%" src="../0.doc/lab20-5-mux.png">
</div>

## Multiplexing, the C64 way

The engine reads a sprite's Y at each line's scan. Once a ball's last line is drawn, its sprite is free: write a new X and Y, and the same sprite shows again lower down. The C64 had 8 sprites; games showed 24 or more this way.

- **Sort by y.** In the blanking, the program moves the 64 balls and sorts them top to bottom (insertion sort: from one frame to the next they are nearly sorted). Ball `i` gets sprite `i % 32`.
- **Move at the right line.** Ball `i + 32` takes the sprite of ball `i` at the line after ball `i`'s last. The program sets RASTER to the first such line; each interrupt does every move that is due and sets RASTER to the next.
- **Not too late.** The engine fetches a line one line ahead. A move must land before the line above the new ball's first, or the top of the ball is lost. The handler reads BEAM after each move and counts the late ones: 0.

## Flicker, the NES way

24 balls on one line; the engine draws 16 (part 2's limit) and keeps the lowest numbers. The same 8 would never show. The NES had 8 sprites a line and games turned their order each frame: here, ball `v` goes on sprite `(v + 8 t) % 24` in frame `t`. A different 8 vanish each frame, and every ball shows 2 frames in 3. It flickers, but no ball is gone. STATUS.overflow is set in each of those frames.

## The simulation

[`tb_lab_20_5.sv`](2.sim/tb_lab_20_5.sv) runs the whole chip with the program. It watches the engine's fetch and, for each frame, counts every sprite appearance: its number, X, Y, and the lines drawn from it.
- **Multiplexing:** 64 balls a frame, each whole (64 lines). A late move cuts a ball short: planted 330 lines late, 32 balls a frame are cut and the bench fails.
- **Flicker:** 16 balls a frame; 3 frames with the numbers as they are (balls 0 to 15), then 6 turned frames, each with the balls of its turn.
- The program's own test, `pass` on the UART.

<div align="center">
  <img alt="A multiplexing frame from the simulation: 64 balls in four bands, red, green, blue and yellow, 16 a band, from 32 sprites" width="100%" src="../0.doc/lab20-5-sim-frame.png">
</div>

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, Gowin EDA 1.9.12.04, xPack RISC-V GCC 15.2:

<table>
<tr><th><sub>Check</sub></th><th><sub>Result</sub></th></tr>
<tr><td><sub><code>tb_lab_20_5</code>, Verilator (60 s, 306 ms simulated)</sub></td><td><sub>✅ <code>sprites_multiplex: pass</code>; 8 frames of 64 whole balls from 32 sprites, 0 late moves; 9 flicker frames of 16 of 24 balls, the right 16 each, overflow in each</sub></td></tr>
<tr><td><sub>Planted bug: moves 330 lines late</sub></td><td><sub><img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> the bench fails: 32 balls cut short a frame</sub></td></tr>
<tr><td><sub>Hardware: part 4's, JanusHDL included</sub></td><td><sub>see <a href="../LAB_4---eduSOC/README.md#results">part 4</a></sub></td></tr>
<tr><td><sub>Gowin</sub></td><td><sub>✅ timing met: 112.2 and 82.6 MHz; part 4's RTL, the same size, this program in IMEM</sub></td></tr>
<tr><td><sub>Apicula, seed 1</sub></td><td><sub>❌ 56.1 and 55.4 MHz, as <a href="../LAB_4---eduSOC/README.md#results">part 4</a>: the same RTL and size</sub></td></tr>
<tr><td><sub>Firmware</sub></td><td><sub>2548 of 32 768 bytes of IMEM</sub></td></tr>
</table>

**Status:** simulated and built; board test pending.

## Try it yourself

1. Let the balls of one band move into the next. When does a move come too late, and what does the screen show then?
2. Time the handler: read BEAM at its start and at its end. How many moves fit in one line?
3. Turn the flicker by 1 a frame, not 8. Which balls flicker now, and how often?
4. Mix both: 96 balls, with some lines of more than 16. Sort, multiplex, and turn the order on the full lines only.
5. Bold: a "sprite manager" in C, an API of virtual sprites (`vspr_move(n, x, y)`), that multiplexes and flickers behind it.

## Build and run

Simulation (WSL or Linux; [Verilator](https://verilator.org) 5; the RISC-V GCC builds the program):

```sh
bash 2.sim/run-sim.sh            # about a minute; 2.sim/output/lab20-5_0001.png
WAVES=1 bash 2.sim/run-sim.sh    # also tb_lab_20_5.fst for WaveCrux
```

Board (Gowin EDA 1.9.12): part 4's hardware with this program in IMEM.

```sh
bash 1.gowin/run-gowin.sh prep                 # WSL: the program, the constraints
(cd 1.gowin && gw_sh run-gowin.tcl)  # Windows: -> 1.gowin/build/lab_20_4/impl/pnr/lab_20_4.fs
openFPGALoader -b tangnano20k 1.gowin/build/lab_20_4/impl/pnr/lab_20_4.fs

bash 3.apicula/run-apicula.sh                 # open tools only: misses timing (Results)
```

On the board: 64 balls in four colours bounce in their bands for a moment, then 24 line up and flicker. The UART (115 200 baud) prints `pass`.

## Go further

- [Sprite multiplexing](https://en.wikipedia.org/wiki/Sprite_multiplexing) (Wikipedia): how C64 games got more than 8 sprites.
- [Sprite overflow and flicker](https://www.nesdev.org/wiki/PPU_sprite_evaluation) (NESdev wiki): the NES's 8 a line, and its overflow flag.

[Next: Videosprites lab 6: a Copper and a blitter >](../LAB_6---CopperBlitter/README.md)<!-- nav -->

-----------
#### End-of-Document
