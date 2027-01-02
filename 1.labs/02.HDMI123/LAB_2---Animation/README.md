[< Prev: HDMI lab 1: video modes](../LAB_1---VideoModes/README.md) · [Back to **HDMI123**](../README.md) · [Next: HDMI lab 3: jumping (game step 2) >](../LAB_3---Jumping/README.md)<!-- nav -->

# HDMI lab 2: animation (game step 1)

Every game starts with something that moves.

**What you'll build:** the first step of a small game, built in six labs: a bird (a yellow ball) flies through pipes. Each lab's `1.gowin/src/top.sv` is the previous one plus a few lines: compare them side by side. Here the ball flies up to the top of the screen and falls back to the ground, again and again. From the simulation, in real time:

<div align="center">
  <img alt="Animated, from the frame bench, in real time: the yellow ball on the dark grey screen rises from the ground, y = 660, to the top, y = 60, in 200 frames and falls back in 200 more, a round trip of 402 frames, 6.7 s; one GIF frame every 6 frames. Under the screen: the frame number, S1 and S2 (never pressed) and the six LEDs, LED0 lit while the ball rises" width="60%" src="0.doc/bounce.gif">
</div>

**Where it lives:** Flappy Bird (2013) is this game on a phone: one button, a bird, pipes with gaps. On an FPGA there is no CPU and no frame buffer: the picture comes from a few comparators and a handful of registers.

## How it works

**Drawing a circle.** A pixel is in the ball when `dx*dx + dy*dy <= R*R`, with `dx`, `dy` its distance from the centre. Only inside the ball's square are the squares worked out: small numbers, small multipliers. `dx` can be negative: `spos_t` is a signed type, one bit wider than the screen position.

<div align="center">
  <img alt="Is this pixel in the ball? Left, with R = 5 so it fits: a 15 by 15 pixel grid of dark sky. An orange dashed square marks abs(dx), abs(dy) at most R, and 81 of its 121 pixels are yellow, where dx times dx plus dy times dy is at most R times R. A dot marks the centre, (640, ball_y), with dx = x minus 640 and dy = y minus ball_y. With R = 50 the square is 101 by 101 = 10 201 pixels, and the ball is 7 845 of them. Right, three tests. 1, the square: four compares on the 13-bit signed dx and dy (spos_t), minus 50 to 50 each, no multiplier; only 10 201 of the 921 600 pixels pass. 2, small numbers: dxs = dx[6:0] and dx2 = dxs times dxs. Inside the square, minus 50 to 50 fits in 7 signed bits (minus 64 to 63), and dx2 is at most 2 500, 14 bits, so a 7 by 7 multiplier does instead of 13 by 13. Outside the square the 7 bits wrap: dx = 100 gives dxs = minus 28, so test 1 must hold too. 3, the circle: dx2 plus dy2 at most 2 500, which is 50 times 50. in_ball is test 1 AND test 3, worked out at once for every pixel, in the clock that x, y are in: combinational logic, no loop" width="100%" src="0.doc/ball-circle.png">
</div>

**State, once per frame.** `ball_y` and `falling` change on `frame_done`, in the blanking. 3 pixels per frame at 60 Hz is 180 pixels per second.

<div align="center">
  <img alt="Lab 2's two states, one step per frame. Rising: falling = 0, LED0 on, ball_y minus 3 each frame. Falling: falling = 1, LED0 off, ball_y plus 3 each frame. At the top, when ball_y is at most 60 (TOP), falling becomes 1. On the ground, when ball_y is at least 660 (GROUND), falling becomes 0. A turn takes a frame of its own, and the ball stands still for it. Reset or S1 puts the ball at 660, rising. One round trip: 200 frames up, a turn, 200 frames down, a turn: 402 frames, 6.7 s at 60 Hz. 3 pixels a frame is 180 pixels a second. S2 held pauses, and S1 wins over everything. Every pixel clock (60.48 MHz): x and y count, the paint logic works out pix, and S1 and S2 go through two flops; that is 1 007 760 clocks a frame. Once per frame (60 Hz): frame_done is one clock, at x = 0, y = 720, below the last visible line. ball_y and falling change only then, in the blanking, so every frame shows the ball whole" width="100%" src="0.doc/ball-states.png">
</div>

Frame by frame, measured on the screen the simulation sends:

<div align="center">
  <img alt="The frame bench's run of lab 2, frame by frame, measured on the screen it sends. Top, the ball's centre, sampled every 6 frames: a triangle from 660 (GROUND) up to 66 at frame 198 (the top, 60, comes at frame 200), 3 pixels a frame, then back down, 645 at frame 396, the last sample. Bottom, LED0: lit for frames 0 to 200, while the ball rises, dark while it falls" width="100%" src="0.doc/trace.png">
</div>

**Buttons.** S1 and S2 are synchronized to the pixel clock (two flops) before the game reads them.

| Button, LED | |
|---|---|
| S1 | start again |
| S2 held | pause |
| LED0 | on while the ball rises |

## Build and simulate

```sh
(cd 1.gowin && gw_sh ../../run-gowin.tcl)
bash 2.sim/run-sim.sh            # lint, then the bench: the HDMI timing at the pins
PICS=1 SIMS=verilator bash 2.sim/run-sim.sh   # also the GIF and the trace (0.doc), from the frame bench
```

## Waves

```sh
WAVES=1 bash 2.sim/run-sim.sh   # then open 2.sim/tb_hdmi.wavecrux in WaveCrux (File > Open)
```

The view sits on the end of a frame. `frame_done` pulses after the last visible line. The game state (`ball_y`, `falling`) changes only there, once a frame, while the screen is blank. Then `vsync` gives its pulse, and a new frame starts:

<div align="center">
  <img alt="From the bench, the end of the first frame in 1280x720 RB2, line by line from line 719 to 735. blank goes high at the end of line 719's visible part and stays high. frame_done is high for one clock at x = 0 of line 720, marked by a dashed line: the game takes its step there. ball_y is 660 until then and 657 right after: one step of 3 pixels, up. falling stays 0 and LED0 stays lit: the ball is rising. vsync, active low in RB2, is low for 8 lines, from line 727 to the end of line 734" width="100%" src="0.doc/waves-frame-step.png">
</div>

## Try it yourself

1. **Gravity.** Let the ball fall faster and faster, then turn it round at the ground. You need a speed register.
2. **Sideways.** Move the ball left and right too, and bounce it off the edges, as lab 0's square does.
3. **A bigger ball.** Set `BALL_R` to 80. What breaks, and which widths must grow? (The circle picture above has the hint.)
4. **Bold: a ring.** Paint only the pixels where `dx*dx + dy*dy` is between two radii.

## Go further

- [Flappy Bird](https://en.wikipedia.org/wiki/Flappy_Bird): the game these labs grow into.
- [Project F: FPGA Pong](https://projectf.io/posts/fpga-pong/): a game in logic, no CPU, painted from the screen position.
- [Two's complement](https://en.wikipedia.org/wiki/Two%27s_complement): how `spos_t` holds a negative `dx`.

[Next: HDMI lab 3: jumping (game step 2) >](../LAB_3---Jumping/README.md)<!-- nav -->
