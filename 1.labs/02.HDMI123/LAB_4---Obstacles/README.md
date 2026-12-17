[< Prev: HDMI lab 3: jumping (game step 2)](../LAB_3---Jumping/README.md) · [Back to **HDMI123**](../README.md) · [Next: HDMI lab 5: hitbox (game step 4) >](../LAB_5---Hitbox/README.md)<!-- nav -->

# HDMI lab 4: obstacles (game step 3)

A bird that flies needs something to dodge.

**What you'll build:** a green pipe comes from the right, 6 pixels per frame, with a gap the ball can fly through. When it has left the screen on the left, it starts again on the right. From the simulation: S2 held for 20 frames takes the ball through the gap; on the next pass the ball stays on the ground, and the pipe slides over it.

<div align="center">
  <img alt="Animated, from the frame bench, in real time, one GIF frame every 3 frames: the green pipe with its gap comes in from the right, 6 pixels a frame. S2 is held from frame 52 to 71: the ball rises into the gap, passes the pipe at its top near y = 503 and falls back to the ground. The pipe leaves on the left and comes back on the right; on this second pass the ball stays on the ground and the pipe slides over it, painted on top: no collision yet. Under the screen: the frame number, S1 and S2 (lit while pressed) and the six LEDs, LED0 lit while the ball rises" width="60%" src="0.doc/pipe.gif">
</div>

**Where it lives:** painting the far things first and the near ones over them is called the painter's algorithm in computer graphics. Here it is one chain of `if`s, decided again for every pixel.

## What is new

- `pipe_x`: the pipe's left edge, signed: it goes below 0 as the pipe leaves the screen, and starts again at the right once the whole pipe is gone.
- Painting in layers: the pipe is drawn over the ball, the ball over the sky. The first `if` that matches wins.
- The gap is from `GAP_TOP` to `GAP_BOT`, set from the screen height, so it works in every video mode.

<div align="center">
  <img alt="Lab 4: the pipe's position is a signed number, and the paint goes in layers. A number line of pipe_x from minus 34 to 1280 under the screen, x = 0 to 1279. The pipe, 40 pixels wide, starts at 1280, just off the right edge, and moves minus 6 a frame. Its last position is minus 34, with 6 columns still on screen; then pipe_x = 1280 again, because one more step would leave nothing on screen. 220 frames a pass, 3.7 s. Why signed: spos_t is 13 bits, signed, minus 4096 to 4095. Unsigned and 12 bits wide, minus 4 would be 4092, x at least pipe_x would never hold, and the pipe would vanish at once instead of sliding out on the left. The pipe with its gap: in_pipe = x at least pipe_x and below pipe_x + 40, and y below 450 or at least 620. The gap is lines 450 to 619, 170 high, and the ball is 101; both come from the screen height (VA minus 270, VA minus 100). Painting in layers, the first if that matches wins: if in_pipe, green, over else if in_ball, yellow, over else sky. To scale, with ball_y = 440 and pipe_x = 650, the pipe shows where pipe and ball meet" width="100%" src="0.doc/pipe-and-layers.png">
</div>

Nothing happens yet when the ball hits the pipe: that is lab 5. The run, frame by frame:

<div align="center">
  <img alt="The frame bench's run of lab 4, frame by frame. Top, the ball's centre against the gap, lines 450 to 620, shaded green: on the ground at 660, up to about 503 at frame 105, back on the ground by frame 157. Second, pipe_x: from 1280 down by 6 a frame to minus 34 at frame 220, then from 1280 again, crossing the ball's columns, 590 to 690, at frames 99 to 121 and again from about frame 319 on, with nothing happening. Third, S2: held from frame 52 to 71. Bottom, LED0: lit while the ball rises, frames 53 to 105" width="100%" src="0.doc/trace.png">
</div>

| Button, LED | |
|---|---|
| S1 | start again |
| S2 held | fly up |
| LED0 | on while the ball rises |

## Build and simulate

```sh
cd 1.gowin && gw_sh ../../run-gowin.tcl
bash 2.sim/run-sim.sh
PICS=1 SIMS=verilator bash 2.sim/run-sim.sh   # also the GIF and the trace, from the frame bench
```

## Waves

```sh
WAVES=1 bash 2.sim/run-sim.sh   # then open 2.sim/tb_hdmi.wavecrux in WaveCrux (File > Open)
```

The view sits on the end of a frame. `frame_done` pulses after the last visible line. The game state (`ball_y`, `falling`, `ball_top`, and new: `pipe_x`) changes only there, once a frame, while the screen is blank. Then `vsync` gives its pulse, and a new frame starts.

## Try it yourself

1. **A new gap each time.** Move the gap to a new height each time the pipe comes back.
2. **Unsigned.** Make `pipe_x` a plain `pos_t`. What does the pipe do at the left edge, and why?
3. **Ball in front.** Swap the two `if`s of the paint. Which looks right for a game?
4. **Bold: faster and faster.** Speed the pipe up by a pixel each pass.

## Go further

- [Painter's algorithm](https://en.wikipedia.org/wiki/Painter%27s_algorithm): far things first, near things over them.
- [Two's complement](https://en.wikipedia.org/wiki/Two%27s_complement): what `pipe_x = -34` looks like in 13 bits.

[Next: HDMI lab 5: hitbox (game step 4) >](../LAB_5---Hitbox/README.md)<!-- nav -->
