[< Prev: HDMI lab 3: jumping (game step 2)](../LAB_3---Jumping/README.md) · [Back to **HDMI123**](../README.md)<!-- nav -->

# HDMI lab 4: obstacles (game step 3)

A bird that flies needs something to dodge.

A green pipe comes from the right, 6 pixels per frame, with a gap the ball can fly through. When it has left the screen on the left, it starts again on the right.

## What is new

- `pipe_x`: the pipe's left edge, signed: it goes below 0 as the pipe leaves the screen, and starts again at the right once the whole pipe is gone.
- Painting in layers: the pipe is drawn over the ball, the ball over the sky. The first `if` that matches wins.
- The gap is from `GAP_TOP` to `GAP_BOT`, set from the screen height, so it works in every video mode.

Nothing happens yet when the ball hits the pipe: that is lab 5.

| Button, LED | |
|---|---|
| S1 | start again |
| S2 held | fly up |
| LED0 | on while the ball rises |

Try: move the gap to a new height each time the pipe comes back.

## Build and simulate

```sh
cd 1.gowin && gw_sh ../../run-gowin.tcl
bash 2.sim/run-sim.sh
```

## Waves

```sh
WAVES=1 bash 2.sim/run-sim.sh   # then open 2.sim/tb_hdmi.wavecrux in WaveCrux (File > Open)
```

The view sits on the end of a frame. `frame_done` pulses after the last visible line. The game state (`ball_y`, `falling`, `ball_top`, and new: `pipe_x`) changes only there, once a frame, while the screen is blank. Then `vsync` gives its pulse, and a new frame starts.

[Next: HDMI lab 5: hitbox (game step 4) >](../LAB_5---Hitbox/README.md)<!-- nav -->
