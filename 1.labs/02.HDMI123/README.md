[< Prev: 1. Poor student's RTC](../01.poor-student-RTC/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# HDMI123: video labs

No graphics card, no CPU, no picture in memory, and still a game on your monitor. 60 times a second, your logic decides every pixel as the screen asks for it.

**What you'll build:** eight short labs on the Tang Nano 20K's HDMI port: a test pattern, then video modes, then a Flappy Bird-style game built step by step, with the board's LEDs beating the bird's wings. Plain SystemVerilog, one HDMI core for all of them, Gowin EDA for the bitstream, JanusHDL for the bench (Verilator for the lint and the backup).

**Where it lives:** the Atari 2600 (1977) had no frame buffer either: its programmers drew each line just in time, *racing the beam*. Here it's called *chasing the ray*. And the TMDS encoding you meet in lab 1 is what every HDMI and DVI cable carries today. The next lab, [03.fake-frame-buffer](../03.fake-frame-buffer/README.md), takes the picture from memory instead.

| Lab | Topic | What you learn |
|---|---|---|
| [0](LAB_0---TestPattern/README.md) | test pattern | the scan: `x`, `y` in, a colour out; bars, ramps, a moving square |
| [1](LAB_1---VideoModes/README.md) | video modes | porches, syncs, pixel clocks; CEA vs CVT reduced blanking; the PLL; TMDS |
| [2](LAB_2---Animation/README.md) | game 1: animation | a circle from `dx*dx + dy*dy`; state that moves once per frame |
| [3](LAB_3---Jumping/README.md) | game 2: jumping | a button drives the game |
| [4](LAB_4---Obstacles/README.md) | game 3: obstacles | signed positions, painting in layers |
| [5](LAB_5---Hitbox/README.md) | game 4: hitbox | collision with a box; game over |
| [6](LAB_6---ConstantFlight/README.md) | game 5: constant flight | the LEDs beat the bird's wings: a table and a frame counter |
| [7](LAB_7---FlightOnClick/README.md) | game 6: flight on click | an edge detector: one wing beat per press |

Each lab: `README.md` (the lesson), `1.gowin` (the Gowin project and `src/top.sv`), `2.sim` (`run-sim.sh`: Verilator lint, then the bench in JanusHDL; `SIMS=verilator`: in Verilator). Game labs 2 to 7 each add a few lines to the one before.

## The HDMI core

[`0.hdmi-core`](0.hdmi-core), shared by every lab:

| File | What |
|---|---|
| `hdmi_pkg.sv` | the five video modes and their timing, the pixel and TMDS types |
| `hdmi_backend.sv` | clocks, `x`/`y` counters, syncs, blanking, `frame_done`; TMDS encoders, serializers, LVDS outputs |
| `hdmi_tmds_enc.sv` | the TMDS encoder (DVI 1.0) |
| `hdmi_test_pattern.sv` | the test pattern of labs 0 and 1 |
| `GOWIN/` | the GW2AR-18 parts: rPLL and CLKDIV (`fpga_hdmi_pll.sv`, the PLL settings of each mode), OSER10, ELVDS_OBUF |
| `constraints/` | the Tang Nano 20K pins (`hdmi_tang_nano_20k.cst`) and the 27 MHz clock (`hdmi.sdc`) |
| `sim/` | the bench `tb_hdmi.sv`, models of the Gowin parts, `run-hdmi-sim.sh` |

The top's `MODE` parameter picks the video mode: 1280x720 CEA-861 (TVs) or, in CVT reduced blanking v2 (PC monitors), 1280x720, 1024x768, 800x600 or 1280x960, all 60 Hz. The default is 1280x720 RB2; [lab 1](LAB_1---VideoModes/README.md) has the table.

Pins: HDMI on 33 to 40 (TMDS clock 33/34, data 0..2 on 35/36, 37/38, 39/40), 27 MHz on 4, S1 on 88, S2 on 87 (high while pressed), LED0..LED5 on 15 to 20 (low lights).

## Build and load

Gowin EDA 1.9.12 or newer (the Education edition is enough). In the IDE: open `LAB_<n>---*/1.gowin/lab_<n>.gprj`, Run All. In batch:

```sh
cd LAB_0---TestPattern/1.gowin
gw_sh ../../run-gowin.tcl          # -> impl/pnr/lab_0.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_0.fs   # or the Gowin Programmer
```

Gowin needs the project on a Windows path (not a WSL `~` path).

## Simulate

```sh
bash LAB_0---TestPattern/2.sim/run-sim.sh   # one lab: lint, then the bench
WAVES=1 bash LAB_0---TestPattern/2.sim/run-sim.sh   # also an FST (about 110 MB) and its WaveCrux session
bash run-all.sh                             # every lab, side by side (JOBS); JanusHDL: about 20 min a mode
SIMS=verilator bash run-all.sh              # the backup, Verilator: about a minute a lab
```

[JanusHDL](https://que.no/janushdl/) (`--strict --xprop merge`), or [Verilator](https://verilator.org) 5 with `--timing`. The bench reads the HDMI pins as a monitor would: it recovers the bits, decodes the TMDS symbols and checks the line and frame timing of the mode, the sync widths and polarities, the pixel clock and the frame rate; in labs 0 and 1 also the test pattern's white frame, which catches a pixel shifted by one. Waves: with `WAVES=1`, open `2.sim/tb_hdmi.wavecrux` in [WaveCrux](https://wavecrux.app) (File > Open). Labs 0 and 1 open on the end of a line, labs 2 to 7 on the end of a frame, where the game takes its step.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, Gowin EDA 1.9.12.04, 2026-12-05:

| Check | Result |
|---|---|
| `run-all.sh`: lint and bench of every lab; lab 1 in all five modes | PASS |
| eduBOS5 `run-lint.sh`, all phases, on each lab's top; `run-format.sh --check`; LintCrux | 0 findings; clean; clean |
| Gowin, lab 0, 1280x720 RB2 | timing met: pixel clock 60.48 MHz, Fmax 91.2 MHz; 503 LUT+ALU, 141 FF, 4 OSER10, 1 MULT18X18 |
| Gowin, lab 1, 1280x720 CEA | timing met: 74.25 MHz, Fmax 91.7 MHz |
| Gowin, lab 1 set to 1280x960 RB2 | timing met: 81.0 MHz, Fmax 98.5 MHz |
| Gowin, lab 7, 1280x720 RB2 | timing met: 60.48 MHz, Fmax 82.8 MHz; 440 LUT+ALU, 128 FF, 1 DSP |

Not yet seen on a monitor from the Tang Nano 20K: the modes are checked in simulation and by Gowin's timing analysis.

## Where it comes from

The HDMI core is Chili.CHIPS IP from 2022, first written for the Tang Nano 9K and the Digilent Cmod A7; the game and the LED swallow are a student project of the same year, on the Tang Nano 9K. Here they are one core instead of five copies, with the mode a parameter, ported to the Tang Nano 20K, with a fix for the pixels running one clock ahead of the syncs and blanking (each line showed x = 1 first, and the off-screen pixel x = 1280 last), the game moved into the pixel clock domain (it ran on the 27 MHz clock and its async button resets), and the LED swallow joined to the game.

## Try it yourself

Each lab has its own small challenge. When you've done them:

1. Give the bird a score: count the pipes passed, show it on the LEDs.
2. Two pipes on screen at once, with gaps at random heights (an LFSR makes "random" in a few flops).
3. Bold: draw the score as digits on the screen, from a tiny font table in logic.

## Go further

- [Racing the Beam](https://en.wikipedia.org/wiki/Racing_the_Beam) (Montfort and Bogost, MIT Press, 2009): how Atari 2600 games were drawn without a frame buffer.
- [Project F: Beginning FPGA Graphics](https://projectf.io/posts/fpga-graphics/): the same ideas, step by step, on other boards.
- [TMDS](https://en.wikipedia.org/wiki/Transition-minimized_differential_signaling): the encoding inside DVI and HDMI.

[Next: HDMI lab 0: test pattern >](LAB_0---TestPattern/README.md)<!-- nav -->

-----------
#### End-of-Document
