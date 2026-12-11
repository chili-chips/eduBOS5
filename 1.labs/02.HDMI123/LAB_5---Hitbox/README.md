[< Prev: HDMI lab 4: obstacles (game step 3)](../LAB_4---Obstacles/README.md) · [Back to **HDMI123**](../README.md)<!-- nav -->

# HDMI lab 5: hitbox (game step 4)

A game needs a way to lose.

Hit the pipe and the game is over: everything stops and the screen turns red, until S1.

## What is new

- `hit`: the ball's box (its square, 2 `BALL_R` + 1 pixels wide) overlaps the pipe, outside the gap. A box is cheap to test: four comparisons, no multiplier. It is a little bigger than the round ball, so a near miss at a corner counts as a hit.
- `game_over`: set on a hit, at the frame step; it stops the ball and the pipe and paints the screen red.

| Button, LED | |
|---|---|
| S1 | start again |
| S2 held | fly up |
| LED0 | on while the ball rises |

Try: a hit test that is exact. Mark a hit when a pixel being painted is both ball and pipe, and read that flag at `frame_done`.

## Build and simulate

```sh
cd 1.gowin && gw_sh ../../run-gowin.tcl
bash 2.sim/run-sim.sh
```

## Waves

```sh
WAVES=1 bash 2.sim/run-sim.sh   # then open 2.sim/tb_hdmi.wavecrux in WaveCrux (File > Open)
```

The view sits on the end of a frame. `frame_done` pulses after the last visible line. The game state (`ball_y`, `pipe_x`, and new: `hit`, `game_over`) changes only there, once a frame, while the screen is blank. Then `vsync` gives its pulse, and a new frame starts.

[Next: HDMI lab 6: constant flight (game step 5) >](../LAB_6---ConstantFlight/README.md)<!-- nav -->
