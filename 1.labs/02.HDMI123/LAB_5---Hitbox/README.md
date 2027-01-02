[< Prev: HDMI lab 4: obstacles (game step 3)](../LAB_4---Obstacles/README.md) · [Back to **HDMI123**](../README.md) · [Next: HDMI lab 6: constant flight (game step 5) >](../LAB_6---ConstantFlight/README.md)<!-- nav -->

# HDMI lab 5: hitbox (game step 4)

A game needs a way to lose.

**What you'll build:** hit the pipe and the game is over: everything stops and the screen turns red, until S1. From the simulation, with the same buttons as lab 4: through the gap on the first pass, into the pipe on the second.

<div align="center">
  <img alt="Animated, from the frame bench, in real time, one GIF frame every 3 frames: the green pipe with its gap comes in from the right, 6 pixels a frame. S2 is held from frame 52 to 71: the ball rises into the gap, passes the pipe at its top, y = 504, and falls back to the ground. On the second pass the ball stays on the ground; at frame 319 its box meets the lower pipe, and from frame 320 the whole screen is red: game over, nothing moves. Under the screen: the frame number, S1 and S2 (lit while pressed) and the six LEDs, LED0 lit while the ball rises" width="60%" src="0.doc/crash.gif">
</div>

**Where it lives:** games test collisions with simple shapes, boxes or circles, called hitboxes, not with the exact outline: cheap, and close enough.

## What is new

- `hit`: the ball's box (its square, 2 `BALL_R` + 1 pixels wide) overlaps the pipe, outside the gap. A box is cheap to test: four comparisons, no multiplier. It is a little bigger than the round ball, so a near miss at a corner counts as a hit.
- `game_over`: set on a hit, at the frame step; it stops the ball and the pipe and paints the screen red.

<div align="center">
  <img alt="Lab 5: the hitbox, a near miss that counts, and game over. A close-up with pipe_x = 556 and ball_y = 490. The pipe covers x 556 to 595 above the gap; the gap is lines 450 to 619. The yellow ball's centre is (640, 490), and its dashed orange box, 101 by 101, covers x 590 to 690 and y 440 to 540. The box overlaps the pipe in 6 by 10 pixels, marked red. The nearest pipe pixel, (595, 449), is 61 pixels from the centre, more than R = 50, so the ball itself misses by about 11 pixels. hit takes four compares and no multiplier: pipe_x at most 690, the pipe's left edge not right of the box (640 plus 50); pipe_x plus 40 more than 590, its right edge past the box's left (640 minus 50); and either ball_y below 500, the box top above the gap (450 plus 50), or ball_y plus 50 at least 620, its bottom in the lower pipe. The example: 556 at most 690, 596 more than 590, 490 below 500, so hit = 1. Safe in the gap: ball_y from 500 to 569, 70 positions. A box is cheap and a little too big: its corners stick out past the circle, so a near miss there counts as a hit. At frame_done with hit = 1, game_over = 1: the steps stop, ball and pipe stand still, and the whole screen is red until S1 starts again. Paint order, the first that matches wins: game_over, then in_pipe, then in_ball, then sky" width="100%" src="0.doc/hitbox.png">
</div>

The run, frame by frame. The ball's box fits the gap only for `ball_y` 500 to 569, so S2 must be timed: held for 20 frames, it gets the ball through only when the hold starts between frames 47 and 67 (the run starts at 52).

<div align="center">
  <img alt="The frame bench's run of lab 5, frame by frame. Top, the ball's centre against the gap, lines 450 to 620, shaded green: on the ground at 660, then up to 504 at frame 105 and back to the ground by frame 157. Second, pipe_x: from 1280 down by 6 a frame to minus 34 at frame 219, then from 1280 again; a band marks the ball's columns, 590 to 690. The first pass crosses the band at frames 99 to 121, while the ball is in the gap. The second reaches the band at frame 319 with the ball on the ground: game over from frame 320, shaded red to the end. Third, S2: held from frame 52 to 71. Bottom, LED0: lit while the ball rises, frames 53 to 105" width="100%" src="0.doc/trace.png">
</div>

| Button, LED | |
|---|---|
| S1 | start again |
| S2 held | fly up |
| LED0 | on while the ball rises |

## Build and simulate

```sh
(cd 1.gowin && gw_sh ../../run-gowin.tcl)
bash 2.sim/run-sim.sh
PICS=1 SIMS=verilator bash 2.sim/run-sim.sh   # also the GIF and the trace, from the frame bench
```

## Waves

```sh
WAVES=1 bash 2.sim/run-sim.sh   # then open 2.sim/tb_hdmi.wavecrux in WaveCrux (File > Open)
```

The view sits on the end of a frame. `frame_done` pulses after the last visible line. The game state (`ball_y`, `pipe_x`, and new: `hit`, `game_over`) changes only there, once a frame, while the screen is blank. Then `vsync` gives its pulse, and a new frame starts.

## Try it yourself

1. **An exact hit.** Mark a hit when a pixel being painted is both ball and pipe, and read that flag at `frame_done`. How many more frames of S2 timing pass now?
2. **Lives.** Give the player three: a hit takes one and restarts the pipe; the third ends the game.
3. **Bold: a fair box.** Shrink the box by a few pixels at each side. How much can it shrink before a real touch is missed?

## Go further

- [Collision detection](https://en.wikipedia.org/wiki/Hitbox): hitboxes and the cheap tests games use.
- [Minimum bounding box](https://en.wikipedia.org/wiki/Minimum_bounding_box): the axis-aligned box, four comparisons.

[Next: HDMI lab 6: constant flight (game step 5) >](../LAB_6---ConstantFlight/README.md)<!-- nav -->
