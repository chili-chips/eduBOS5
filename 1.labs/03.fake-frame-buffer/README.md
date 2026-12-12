[< Prev: HDMI lab 7: flight on click (game step 6)](../02.HDMI123/LAB_7---FlightOnClick/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# Fake frame buffer

A 1280 x 720 picture needs 10.5 Mbit. Your FPGA has 0.8 Mbit of block RAM. Time to cheat, the way game consoles always have.

**What you'll build:** a screen of 40 x 30 tiles in 16 colourful "mega-characters", and a hardware FSM that paints them and moves a line of blocks down the screen. Still no CPU.

**Where it lives:** the NES drew its backgrounds this way: a 1 KB table of which 8 x 8 tile goes where, 32 across and 30 down. The text mode of early PCs did the same with letters, and [08.TetriSaraj-Bare](../08.TetriSaraj-Bare/README.md) still does.

The [HDMI labs](../02.HDMI123/README.md) compute each pixel on the fly, as the screen asks for it: in slang, *chasing the ray* (from "racing the beam" on CRT-era machines). The picture is a formula of `x` and `y`. That is cheap, but every new picture needs new logic.

A **frame buffer** turns this around: the picture sits in memory, and the screen just reads it. Anyone can draw: a state machine now, a CPU later. This lab builds a *light* one, a tile (character) frame buffer, and a small hardware FSM that draws with it. Still no CPU.

<div align="center">
  <img alt="Fake frame buffer: the screen, its tiles, the map and character set RAMs" width="100%" src="0.doc/ffb-screen.png">
</div>

## Why "fake"

A real frame buffer keeps every pixel. On the Tang Nano 20K that does not fit:

| | Bits |
|---|---|
| full bitmap, 1280 x 720 x RGB444 | 11 059 200 (10.5 Mbit) |
| all block RAM of the GW2AR-18 (46 x 18 Kbit) | 847 872 (828 Kbit) |
| **this lab**: map + character set | 155 648 (152 Kbit) |

So we cheat. The screen is 40 x 30 **tiles**. Each tile shows one of 16 **characters** ("mega-characters": 32 x 24 pixels each, every pixel its own RGB444 colour). Memory holds only which character sits in each tile, and the 16 pictures. Games like Tetris need nothing more.

## Screen organization

The same idea as [TetriSaraj](https://github.com/chili-chips/openXC7-TetriSaraj#screen-organization) (640 x 480, 16 x 16 characters), stretched to the large screen:

| | 640 x 480 (TetriSaraj) | 1280 x 720 (here) |
|---|---|---|
| tiles | 40 x 30 | 40 x 30 |
| character | 16 x 16 pixels | 32 x 24 pixels |
| characters | 16 | 16 |
| map | 1200 x 4 bit | 1200 x 4 bit (2048 entries, see below) |
| character set | 16 x 256 x 12 bit | 16 x 768 x 12 bit = 12288 words |

The [9K variant of TetriSaraj](https://github.com/chili-chips/openXC7-TetriSaraj/tree/main/99.more-boards/0.tang-nano-9k) first did 1280 x 720 this way.

## The IP

[`0.ffb-core`](0.ffb-core): `fake_frame_buffer.sv` and its package `ffb_pkg.sv`. One clock, the pixel clock. Two sides:

| Port | Dir | What |
|---|---|---|
| `x`, `y` | in | the screen position, from `hdmi_backend` |
| `pix` | out | its colour, in the same clock |
| `vblank` | out | 1: no RAM read now. **Update in the blanking**: a write while `vblank` is 1 shows whole in the next frame; any other write can tear |
| `req`, `we` | in | one access per clock; `we` 1 writes, 0 reads. Every `req` is taken: no wait states |
| `addr` | in | word address, 15 bits (the memory map below) |
| `wdata`, `rdata` | in, out | 12 bits; `rdata` comes one clock after the read, and stays |

Parameters: `MODE` (the backend's), `COLS`, `ROWS`, `TILE_W`, `TILE_H`, `N_CHARS`, `COLOR_W`; the defaults are the 1280 x 720 numbers above. `TILE_W` and `N_CHARS` must be powers of 2, the tiles must fit the screen: the IP checks it.

### Memory map: the HW/SW contract

One flat map for every writer. Word addresses; a CPU's byte address is 4 x that.

| Region | Word address | Word | Byte address |
|---|---|---|---|
| map | `0x0000 + {row, col}` | character ID in bits 3:0 | `0x0_0000..0x0_1FFC` |
| character set | `0x4000 + {id, py, px}` | RGB444 in bits 11:0 (R 11:8, G 7:4, B 3:0) | `0x1_0000..0x1_FFFC` |

The map decodes only the low 11 bits: word addresses `0x0800` to `0x3FFF` alias it. `{row, col}` means the fields side by side: `col` takes 6 bits (0..39), `row` 5 bits above it. So tile (col 5, row 2) is `2*64 + 5 = 0x085`. A row is 64 words, 40 of them on the screen. In a character, `px` takes 5 bits, `py` 5 bits (0..23; lines 24..31 are not stored: a write there does nothing, a read gives 0), `id` 4 bits. Character 3, pixel (px 4, py 1): `0x4000 + 3*1024 + 1*32 + 4 = 0x4C24`.

Why fields and not `row*40 + col`? A multiply by a power of 2 is free: wires. No one, the hardware or a CPU, has to multiply.

Today the FSM below drives this port. A CPU could, through a small bus adapter: byte address to word address, an acknowledge the next clock, and a clock crossing, since eduSOC's bus does not run on the pixel clock. ([08.TetriSaraj-Bare](../08.TetriSaraj-Bare/README.md) uses eduSOC's text screen instead: it needs no extra block RAM.)

## Address arithmetic with counters

The obvious way to find a pixel's tile: `col = x / 32`, `row = y / 24`, `px = x % 32`, `py = y % 24`. Across, 32 is a power of 2: `col` and `px` are just bits of `x`. Down, 24 is not: `y / 24` and `y % 24` need a divider on the pixel path.

Counters do it instead, like the minutes and hours of [the RTC](../01.poor-student-RTC/README.md):

| Counter | Counts | When it wraps |
|---|---|---|
| `px` | every pixel | at 31: `col + 1` |
| `py` | every line | at 23: `row + 1` |
| `col`, `row` | tiles | they stop after the last one: off the tiles, black |

A `+1` and a compare per counter. Then the two RAM addresses are the counters side by side:

| RAM | Size | Address |
|---|---|---|
| map | 2048 x 4 bit (1 block RAM) | `{row, col}` |
| character set | 12288 x 12 bit | `{py, id, px}`: `py` on top, so no hole, 12288 words exactly |

`id` is the map's answer. The bus side sees the character set as `{id, py, px}`; the IP just reorders the wires.

## RAM latency, and how to hide it

A block RAM answers one clock after its address. A pixel needs two reads, one after the other: the map gives the ID, the ID picks the character set address. So the pixel comes **2 clocks** late.

`hdmi_backend` wants the pixel for `x`, `y` in the same clock: it registers it together with the syncs. Two clocks late would shift the picture 2 pixels right, and the left 2 pixels of each tile would show the tile before.

The fix: read ahead. The tile counters run 2 pixels ahead of `x`:

| Clock | Video side |
|---|---|
| 0 | counters at `x + 2`: map address `{row, col}` |
| 1 | map gives `id`; `px`, `py` delayed one clock, to stay with it |
| 2 | character set gives the pixel: `pix`, for `x` |

Each line, when `x` is `total - 3` (1357 at 1280 x 720 RB2), the counters start the next line: one clock later they point at its pixel 0. The bench checks every pixel, so a shift by one fails at once (`LAT` 1 or 3: try it).

## The FSM that draws

[`1.gowin/src/line_fsm.sv`](1.gowin/src/line_fsm.sv), outside the IP, writes through the bus only while `vblank` is 1:

| State | Does |
|---|---|
| `S_PAINT` | every pixel of every character, from `id`, `py`, `px`: 0 is the background (with a faint grid line), 1..15 a coloured block with a darker border and a white shine |
| `S_CLEAR` | every map entry to 0. Block RAM has no reset: clear it yourself |
| `S_DRAW` | one row of tiles: characters 1, 2, 3, ... |
| `S_WAIT` | `STEP_FRAMES` frames (6: 10 rows a second) |
| `S_ERASE` | that row back to 0; one row down; `S_DRAW` |

Its counters walk the same order as the address, so the address is again just counters side by side. The whole character set (12288 writes) fits in one blanking (21 lines x 1360 = 28560 clocks).

| Button, LED | |
|---|---|
| S1 | start again: clear the screen, the line back to the top |
| S2 held | pause |
| LED0..LED4 | the line's row, in binary |
| LED5 | on while paused |

The bench's picture of frame 2:

<div align="center">
  <img alt="A simulated frame: the tile grid and a line of coloured characters" width="80%" src="0.doc/sim-frame.png">
</div>

## What we do differently, and why

The 9K variant of TetriSaraj showed the idea works on the large screen. Building it as a reusable IP, we changed a few things:

| There | Here | Why |
|---|---|---|
| `map_rdata*768 + (y%24)*32 + x[4:0]`, `(y/24)*40 + (x>>5)` | tile counters, power-of-2 fields | a divider and multipliers on the pixel path cost logic and timing |
| the two RAM reads add 2 clocks; the second read takes `x`, `y` of a later pixel | counters 2 pixels ahead; `px`, `py` delayed with the reads | otherwise the picture shifts by a couple of pixels, and tile edges mix |
| RAM reads on the CPU's clock, counters on the pixel clock | one clock, the pixel clock | one clock domain, no crossing on the video path; a bus adapter would cross once |
| Verilog 2001, `ram_style` attributes | SystemVerilog, plain RAM code | any tool infers block RAM from it |
| RGB444 to 888 with zeros (`F` to `F0`) | bits repeated (`F` to `FF`) | white is full white |

## Run it

Simulation (WSL or Linux; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup):

```sh
bash 2.sim/run-sim.sh            # lint, HDMI pin bench, frame buffer bench; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh # the backup: the same in Verilator
WAVES=1 bash 2.sim/run-sim.sh    # also tb_ffb.fst and 2.sim/tb_ffb.wavecrux, for WaveCrux
```

The frame buffer bench (`tb_ffb.sv`) keeps its own copy of both RAMs from the bus writes and checks every pixel of 34 frames against it, the slow way (`x / 32`, `y % 24`). It also checks black off the tiles, that the FSM writes only in the blanking, that the line moves one row per step and comes back to the top, and the bus read-back. It writes `2.sim/output/frame.ppm`: open it with any image viewer, or `convert frame.ppm frame.png`.

**Waves.** `2.sim/tb_ffb.wavecrux` opens in [WaveCrux](https://wavecrux.app) (File > Open) on the first pixels of a checked frame. Follow one pixel down the rows: `x` and `y`, its tile column `col` and the pixel in the tile `px`; the map read (`map_a_addr`, `map_a_rdata`: which character); the character set read (`cs_a_addr`, `cs_a_rdata`: its colour); then `pix`, two clocks after its `x`. At x = 32 the next tile starts.

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd 1.gowin
gw_sh ../../02.HDMI123/run-gowin.tcl                 # -> impl/pnr/lab_3.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_3.fs     # or the Gowin Programmer
```

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.29.0, Gowin EDA 1.9.12.04, 2026-12-05:

| Check | Result |
|---|---|
| Verilator lint; HDMI pin bench (timing at the pins) | PASS |
| `tb_ffb`, Verilator: 34 frames, 31 334 400 pixels, 33 line steps, 18 435 bus reads | PASS |
| `tb_ffb`, JanusHDL `--xprop merge`: 2 frames | PASS |
| eduBOS5 `run-lint.sh`, all phases; `run-format.sh --check`; LintCrux | 0 findings; clean; clean |
| Gowin, 1280 x 720 RB2 | timing met: pixel clock 60.48 MHz, Fmax 93.6 MHz; 506 LUT+ALU, 179 FF, 13 BSRAM (1 map, 12 character set) |

Gowin builds the 12288-word character set from 12 block RAMs of 16K x 1 (the depth is not a power of 2). Not yet seen on a monitor.

## Try it yourself

1. Change `char_pixel` in `line_fsm.sv`: a smiley, a checkerboard, a digit. Run the bench and open `frame.ppm`.
2. Make the line a column that moves right, or let it bounce at the bottom.
3. Set `LAT` in `fake_frame_buffer.sv` to 1 or 3 and run the bench: which pixels fail, and why those?
4. Tiles of 16 x 12 (80 x 60 tiles): which parameters change, how many block RAMs now?
5. Bold: scroll. Add an offset to `col` in the map address and the screen moves a tile at a time. Then make it smooth, a pixel at a time.

## Go further

- [Tile-based video game](https://en.wikipedia.org/wiki/Tile-based_video_game): the idea, from arcade machines to today.
- [NES nametables](https://www.nesdev.org/wiki/PPU_nametables) (NESdev wiki): a real tile map, byte by byte.
- [Framebuffer](https://en.wikipedia.org/wiki/Framebuffer): the real thing, and its history.

[Next: 4. Wall clock >](../04.wall-clock/README.md): a big clock on the screen, in mega-characters, with the time from the RTC.<!-- nav -->

-----------
#### End-of-Document
