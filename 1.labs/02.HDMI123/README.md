[< Prev: 1. Poor student's RTC](../01.poor-student-RTC/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: HDMI lab 0: test pattern >](LAB_0---TestPattern/README.md)<!-- nav -->

# HDMI123: video labs

No graphics card, no CPU, no picture in memory, and still a game on your monitor. 60 times a second, your logic decides every pixel as the screen asks for it.

**What you'll build:** eight short labs on the Tang Nano 20K's HDMI port: a test pattern, then video modes, then a Flappy Bird-style game built step by step, with the board's LEDs beating the bird's wings. Plain SystemVerilog, one HDMI core for all of them, Gowin EDA for the bitstream, JanusHDL for the bench (Verilator for the lint and the backup).

<div align="center">
  <img alt="One frame of each lab, from the simulation, in two rows of four. Lab 0: the test pattern, colour bars, a grey ramp, a tartan, the square near the top left. Lab 1: the same pattern in 800x600. Lab 2: the yellow ball in mid-air on the dark grey sky. Lab 3: the ball higher up, after a jump. Lab 4: the ball in the gap of the green pipe. Lab 5: the whole screen red: game over. Lab 6: the ball in the gap, and under it the board's six LEDs, LED0 and LED5 lit. Lab 7: the ball rising, the pipe at the right, and the LEDs mid-beat" width="100%" src="0.doc/hdmi-labs-frames.png">
</div>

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

Each lab: `README.md` (the lesson), `0.doc` (its pictures), `1.gowin` (the Gowin project and `src/top.sv`), `2.sim` (`run-sim.sh`: Verilator lint, then the bench in JanusHDL; `SIMS=verilator`: in Verilator). Game labs 2 to 7 each add a few lines to the one before:

<div align="center">
  <img alt="Eight labs, one shared HDMI core, 2.rtl/1.lib/video/hdmi: hdmi_backend.sv (PLL, x/y counters, syncs, frame_done, TMDS, serializers), hdmi_tmds_enc.sv, hdmi_pkg.sv with the 5 video modes. Lab 0, test pattern: colour bars, a grey ramp, a tartan, a white frame and a 64x64 square that bounces 2 px a frame. Lab 1, video modes: the same pattern in another mode, picked by the MODE parameter, 1 of 5. The game, in six steps. Lab 2, animation: ball_y and falling, the ball flies up to TOP and down to GROUND, 3 px a frame on frame_done; a circle from dx squared + dy squared at most R squared, R = 50. Lab 3, jumping: ball_top, S2 sets it 100 px above the ball. Lab 4, obstacles: pipe_x, signed, a 40 px pipe moving 6 px a frame with a gap; pipe painted over ball over sky. Lab 5, hitbox: hit, the ball's box overlaps the pipe, four compares; game_over turns the screen red until S1. Lab 6, constant flight: a table of 8 wing phases, 16 frames each, beats the six LEDs. Lab 7, flight on click: an edge detector, s2_q, and beating: one wing beat per press, 4 frames a phase" width="100%" src="0.doc/hdmi-labs-map.png">
</div>

## The HDMI core

[`2.rtl/1.lib/video/hdmi`](../../2.rtl/1.lib/video/hdmi), shared by every lab and by eduSOC's video:

| File | What |
|---|---|
| `hdmi_pkg.sv` | the five video modes and their timing, the pixel and TMDS types |
| `hdmi_backend.sv` | clocks, `x`/`y` counters, syncs, blanking, `frame_done`; TMDS encoders, serializers, LVDS outputs |
| `hdmi_tmds_enc.sv` | the TMDS encoder (DVI 1.0) |
| `hdmi_test_pattern.sv` | the test pattern of labs 0 and 1 |
| `GOWIN/` | the GW2AR-18 parts: rPLL and CLKDIV (`fpga_hdmi_pll.sv`, the PLL settings of each mode), OSER10, TLVDS_OBUF |
| `constraints/` | the Tang Nano 20K pins (`hdmi_tang_nano_20k.cst`) and the 27 MHz clock (`hdmi.sdc`) |
| `sim/` | the bench `tb_hdmi.sv`, models of the Gowin parts, `run-hdmi-sim.sh`; the frame bench `tb_frames.sv` and the picture scripts |

Your logic only paints: for each `x`, `y` it returns a colour. The back end does the rest, from the board's 27 MHz to the connector:

<div align="center">
  <img alt="The HDMI chain in 1280x720 RB2. Clocks on top: the board's 27 MHz oscillator on pin 4 feeds the rPLL, 27 x (55 + 1) / (4 + 1), which makes clk_ser at 302.4 MHz, 5x the pixel clock; CLKDIV divides it by 5 into clk_pix, 60.48 MHz, one pixel per clock. Clock 0: the x, y counters (x 0..1359, y 0..740) feed your logic, the lab's top, which returns pix = f(x, y) in the same clock. Clock 1: registers hold pix_q, hsync, vsync, blank and frame_done, all for the same x, y; frame_done goes back to your logic: the visible part is done, move things now. Clock 2: three TMDS encoders turn 8 bits into 10: channel 0 blue (in the blanking: vsync, hsync), channel 1 green, channel 2 red. Then three OSER10 serializers (10:1, bit 0 first) and TLVDS outputs drive the HDMI connector: data 0 on pins 35/36, data 1 on 37/38, data 2 on 39/40. A fourth OSER10 sends 00000_11111, the TMDS clock on pins 33/34: one period per pixel. Each data pair carries 10 bits a pixel x 60.48 MHz = 604.8 Mbit/s; three pairs: 1814.4 Mbit/s, for 24 bits of colour a pixel" width="100%" src="0.doc/hdmi-pipeline.png">
</div>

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
bash run-all.sh                             # every lab, side by side (JOBS); JanusHDL: lab 0 alone about 1.5 min
SIMS=verilator bash run-all.sh              # the backup, Verilator: about a minute a lab
PICS=1 SIMS=verilator bash run-all.sh       # also every lab's pictures (0.doc), from the frame bench
```

[JanusHDL](https://que.no/janushdl/) (`--strict --xprop merge`), or [Verilator](https://verilator.org) 5 with `--timing`. The bench reads the HDMI pins as a monitor would: it recovers the bits, decodes the TMDS symbols and checks the line and frame timing of the mode, the sync widths and polarities, the pixel clock and the frame rate; in labs 0 and 1 also the test pattern's white frame, which catches a pixel shifted by one. Waves: with `WAVES=1`, open `2.sim/tb_hdmi.wavecrux` in [WaveCrux](https://wavecrux.app) (File > Open). Labs 0 and 1 open on the end of a line, labs 2 to 7 on the end of a frame, where the game takes its step.

The pictures of the screen in these READMEs come from the simulation too. With `PICS=1`, `run-sim.sh` also runs the frame bench ([`tb_frames.sv`](../../2.rtl/1.lib/video/hdmi/sim/tb_frames.sv), in Verilator: a few minutes a lab). It plays the buttons, decodes the TMDS symbols of every pixel and checks each one against what the top painted, then [`draw-frames.py`](../../2.rtl/1.lib/video/hdmi/sim/draw-frames.py) draws the frames, a GIF of the game and its trace, frame by frame. With `WAVES=1 PICS=1`, labs 0 to 2 also redraw their wave pictures from the FST ([`draw-waves.py`](../../2.rtl/1.lib/video/hdmi/sim/draw-waves.py)).

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, Gowin EDA 1.9.12.04:

| Check | Result |
|---|---|
| `run-all.sh`: lint and bench of every lab; lab 1 in all five modes | ✅ |
| eduBOS5 `run-lint.sh`, all phases, on each lab's top; `run-format.sh --check`; LintCrux | 0 findings; clean; clean |
| Gowin, lab 0, 1280x720 RB2 | timing met: pixel clock 60.48 MHz, Fmax 91.2 MHz; 503 LUT+ALU, 141 FF, 4 OSER10, 1 MULT18X18 (half a DSP macro unit) |
| Gowin, lab 1, 1280x720 CEA | timing met: 74.25 MHz, Fmax 91.7 MHz |
| Gowin, lab 1 set to 1280x960 RB2 | timing met: 81.0 MHz, Fmax 98.5 MHz |
| Gowin, lab 7, 1280x720 RB2 | timing met: 60.48 MHz, Fmax 82.8 MHz; 440 LUT+ALU, 128 FF, 1 DSP |

Not yet seen on a monitor from the Tang Nano 20K: the modes are checked in simulation and by Gowin's timing analysis.

## Where it comes from

The HDMI core is Chili.CHIPS IP from 2022, first written for the TangNano9K and the Digilent Basys. The game and the LED swallow are student projects of the same year, hereby ported to the TangNano20K.

<div align="center">
  <a href="https://github.com/user-attachments/assets/c8092e20-7229-4c54-b219-0ddff0bdf0af"><img width="55%" alt="Play the video: the 2022 ray-chasing game on an HDMI monitor, yellow rings and two cyan bars, driven by a Tang Nano board" src="../../0.doc/images/HDMI-teaser.play.jpg"></a>
  <img width="40%" alt="An earlier test pattern of the HDMI core on a curved monitor: blue, green and red bars, a column of grey steps, a field of coloured stripes, and five colour gradients along the bottom" src="LAB_0---TestPattern/HDMI-test-image.png">
  <br><sub>Left: the 2022 game on a monitor, click to play. Right: an earlier test pattern of the core on a monitor; lab 0's pattern is a new one.</sub>
</div>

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
