[< Prev: HDMI lab 7: flight on click (game step 6)](../02.HDMI123/LAB_7---FlightOnClick/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: 4. Wall clock >](../04.wall-clock/README.md)<!-- nav -->

# Fake frame buffer

A 1280 x 720 picture needs 10.5 Mbit. Your FPGA has 0.8 Mbit of block RAM. Time to cheat, the way game consoles always have.

**What you'll build:** a screen of 40 x 30 tiles in 16 colourful "mega-characters", and a hardware FSM that paints them and moves a line of blocks down the screen. Still no CPU.

**Where it lives:** the NES drew its backgrounds this way: a 1 KB table of which 8 x 8 tile goes where, 32 across and 30 down. The text mode of early PCs did the same with letters, and [08.TetriSaraj-Bare](../08.TetriSaraj-Bare/README.md) still does.

The [HDMI labs](../02.HDMI123/README.md) compute each pixel on the fly, as the screen asks for it: in slang, *chasing the ray* (from "racing the beam" on CRT-era machines). The picture is a formula of `x` and `y`. That is cheap, but every new picture needs new logic.

A **frame buffer** turns this around: the picture sits in memory, and the screen just reads it. Anyone can draw: a state machine now, a CPU later. This lab builds a *light* one, a tile (character) frame buffer, and a small hardware FSM that draws with it.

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

Follow one pixel, x 170, y 50, on the 24" HDMI monitor. Across, 32 is a power of 2: `col` and `px` are just bits of `x`. Down, 24 is not: `row` and `py` come from counters (below). The tile's map entry is `{row, col}`: 0x085.

<div align="center">
  <img alt="The 1280 x 720 screen as 40 x 30 tiles, with the blanking right and below it: 21 lines of V blanking, where vblank is 1 and the FSM writes. Tile col 5, row 2 up close: 32 x 24 pixels, the pixel x 170, y 50 at px 10, py 2. x = 170 in 11 bits: col = x[10:5] = 5, px = x[4:0] = 10. y = 50: row = 50 / 24 = 2, py = 50 % 24 = 2, from counters. The map address {row, col} = 2 x 64 + 5 = 0x085; then the charset word {id, py, px}" width="100%" src="0.doc/ffb-screen-map.png">
</div>

## The IP

[`0.ffb-core`](0.ffb-core): `fake_frame_buffer.sv` and its package `ffb_pkg.sv`. One clock, the pixel clock. Two sides: the video side reads, the bus side writes.

<div align="center">
  <img alt="Block diagram. hdmi_backend gives x, y to the tile counters, 2 pixels ahead. The counters address the map RAM (2048 x 4 bit) with {row, col}; its answer, id, addresses the charset RAM (12288 x 12 bit); its rgb goes through RGB444 to 888 as pix, back to hdmi_backend, then HDMI to the monitor. That is port B. Port A, the bus side: line_fsm sends req, we, addr, wdata; addr[14] picks the RAM; rdata comes back the next clock. The counters also give vblank to line_fsm: write then" width="100%" src="0.doc/ffb-ip.png">
</div>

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

Counters do it instead: wheels that carry into the next one, like [the RTC](../01.poor-student-RTC/README.md#1-counters-and-carry)'s odometer:

| Counter | Counts | When it wraps |
|---|---|---|
| `px` | every pixel | at 31: `col + 1` |
| `py` | every line | at 23: `row + 1` |
| `col`, `row` | tiles | they stop after the last one: off the tiles, black |

A `+1` and a compare per counter. Then the two RAM addresses are the counters side by side:

| RAM | Size | Address |
|---|---|---|
| map | 2048 x 4 bit (1 block RAM) | `{row, col}` |
| character set | 12288 x 12 bit (9 block RAMs) | `{py, id, px}`: `py` on top, so no hole, 12288 words exactly |

`id` is the map's answer. The bus side sees the character set as `{id, py, px}`; the IP just reorders the wires.

<div align="center">
  <img alt="The counters: px 0 to 31 every pixel, at 31 back to 0 and col + 1; col 0 to 39, then in_x = 0 and they hold. py 0 to 23 every line, at 23 back to 0 and row + 1; row 0 to 29, then in_y = 0: vblank. At x = 1357 the counters start the next line, 2 pixels ahead. The map RAM address is {row, col}, 11 bits; the charset RAM address {py, id, px}, 14 bits, py on top so 12288 words exactly; the bus sees {1, id, py, px}: the same wires in another order" width="100%" src="0.doc/ffb-counters.png">
</div>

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

The bench's own waves, a clock a column. Follow pixel 32 down the red boxes:

<div align="center">
  <img alt="Waves from the bench, the end of line 1 and the start of line 2, x 1352 to 41. At x 1358 the counters start the new line: col 39 to 0, py 1 to 2. When x is 30 the counters already point at x 32: px 0, col 1. One clock later id, the map's answer, turns from 1 to 2. One clock after that, at x 32, rgb, the character set's answer, is 740, the dark border of the orange character, and pix is 774400 in the same clock. pix is black (000) in the blanking, 770000 and FF0000 for the red character 1" width="100%" src="0.doc/ffb-latency.png">
</div>

## The FSM that draws

[`1.gowin/src/line_fsm.sv`](1.gowin/src/line_fsm.sv), outside the IP, writes through the bus only while `vblank` is 1:

<div align="center">
  <img alt="line_fsm's states. After reset S_PAINT writes every pixel of the 16 characters, 12288 writes; when id 15 is done, S_CLEAR writes every map entry to 0, 2048 writes; then S_DRAW writes the line, one row of characters 1, 2, 3 and so on, 40 writes; at col 39 S_WAIT waits STEP_FRAMES frames, counting vblank rises, not while S2 is held; then S_ERASE writes the line's row back to 0, 40 writes; at col 39 one row down, back to S_DRAW. S1 restarts from S_CLEAR in any state but S_PAINT. All writes only while vblank is 1" width="100%" src="0.doc/ffb-fsm.png">
</div>

| State | Does |
|---|---|
| `S_PAINT` | every pixel of every character, from `id`, `py`, `px`: 0 is the background (with a faint grid line), 1..15 a coloured block with a darker border and a white shine |
| `S_CLEAR` | every map entry to 0. Block RAM has no reset: clear it yourself |
| `S_DRAW` | one row of tiles: characters 1, 2, 3, ... |
| `S_WAIT` | `STEP_FRAMES` frames (6: 10 rows a second) |
| `S_ERASE` | that row back to 0; one row down; `S_DRAW` |

Its counters walk the same order as the address, so the address is again just counters side by side. The whole character set (12288 writes) fits in one blanking (21 lines x 1360 = 28560 clocks), and the map and the line too: the bench's waves show it.

<div align="center">
  <img alt="Waves from the bench. 1: the first blanking, 28560 clocks: S_PAINT from clock 0, S_CLEAR from 12288, S_DRAW from 14336, S_WAIT from 14376; req is 1 until then. 2: the next blanking: vblank rises at clock 0, S_ERASE writes 0 to map addresses 0x00 to 0x27, row 0, clocks 1 to 40; then line_row is 1 and S_DRAW writes 0x40 to 0x67, characters 2, 3, ... F, 1, 2 ... B, clocks 41 to 80; then S_WAIT. 3: up close, the last erase writes, 0x24 to 0x27 with data 0, then the first draw writes, 0x40 with character 2, 0x41 with 3" width="100%" src="0.doc/ffb-fsm-waves.png">
</div>

| Button, LED | |
|---|---|
| S1 | start again: clear the screen, the line back to the top |
| S2 held | pause |
| LED0..LED4 | the line's row, in binary |
| LED5 | on while paused |

What the HDMI monitor shows, from the bench (`frame.ppm`, frame 2 at one step a frame: the line on row 2):

<div align="center">
  <img alt="A simulated 1280 x 720 frame: the dark blue tile grid and, on tile row 2, a line of coloured blocks starting with yellow, character 3" width="80%" src="0.doc/sim-frame.png">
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
WAVES=1 bash 2.sim/run-sim.sh    # also tb_ffb.fst and two WaveCrux sessions in 2.sim
WAVES=1 PICS=1 FFB_FRAMES=2 bash 2.sim/run-sim.sh  # also draw the wave pictures of 0.doc (matplotlib)
```

The frame buffer bench (`tb_ffb.sv`) keeps its own copy of both RAMs from the bus writes and checks every pixel of 34 frames against it, the slow way (`x / 32`, `y % 24`). It also checks black off the tiles, that the FSM writes only in the blanking, that the line moves one row per step and comes back to the top, and the bus read-back. It writes `2.sim/output/frame.ppm`: open it with any image viewer, or `convert frame.ppm frame.png`.

**Waves.** `tb_ffb.fst` holds three windows: the first blanking (the FSM paints, clears, draws), the first lines of the first checked frame, and the blanking after it (a step of the line). Open a session in [WaveCrux](https://wavecrux.app) (File > Open):

- `2.sim/tb_ffb.wavecrux`, the pixel pipeline, the end of line 1: `x`, `y`; the counters `px`, `col`, `py`, `row`, 2 pixels ahead; the map's answer `id` (with `px_q`, `py_q`); the character set's answer `rgb`; then `pix`, two clocks after its counters. The picture under [RAM latency](#ram-latency-and-how-to-hide-it).
- `2.sim/tb_ffb-fsm.wavecrux`, `line_fsm`: `vblank`, `state`, `c_col`, `line_row`, and its bus writes `fsm_req`, `fsm_addr`, `fsm_wdata`. The picture under [The FSM that draws](#the-fsm-that-draws).

(`map_a_*` and `cs_a_*` are the bus port, port A: they show the FSM's writes, not the screen's reads.)

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd 1.gowin
gw_sh ../../02.HDMI123/run-gowin.tcl                 # -> impl/pnr/lab_3.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_3.fs     # or the Gowin Programmer
```

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.41.0, Gowin EDA 1.9.12.04:

| Check | Result |
|---|---|
| Verilator lint; HDMI pin bench (timing at the pins) | ✅ |
| `tb_ffb`, Verilator: 34 frames, 31 334 400 pixels, 33 line steps, 18 435 bus reads | ✅ |
| `tb_ffb`, JanusHDL `--xprop merge`: the same 34 frames | ✅ |
| eduBOS5 `run-lint.sh`, all phases; `run-format.sh --check`; LintCrux | 0 findings; clean; clean |
| Gowin, 1280 x 720 RB2 | timing met: pixel clock 60.48 MHz, Fmax 98.6 MHz; 538 LUT+ALU, 181 FF, 10 BSRAM (1 map, 9 character set); memories mapped as by Yosys (`check-gowin-ram.py`) |
| Apicula (Yosys, nextpnr-himbaechel) | timing met: Fmax 97.3 MHz; 720 LUT4, 316 ALU, 173 DFF, 10 BSRAM |

12288 words is no power of 2. In one piece, Gowin built it from twelve 16K x 1 slices. So the IP splits it into 3 banks of 4096 words, picked by the top two address bits: 3 block RAMs of 4K x 4 each, and a 3-way mux after the read registers. Not yet seen on a monitor.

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
