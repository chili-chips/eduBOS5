[< Prev: HDMI lab 2: animation (game step 1)](../LAB_2---Animation/README.md) · [Back to **HDMI123**](../README.md)<!-- nav -->

# HDMI lab 3: jumping (game step 2)

A game is a picture that listens to you.

The ball lies on the ground. Press S2 and it jumps: each frame S2 is held sets the top of the jump `JUMP` (100) pixels above the ball, so it climbs while you hold S2 (up to `TOP`). Let go and it finishes the jump, then falls back.

## What is new

- `ball_top`: where the ball rises to. S2 sets it `JUMP` pixels above the ball, never above `TOP`.
- The ball no longer turns round at the ground: it stays there until S2.
- S2 is handled after the move in the same frame, so a press wins over the fall; while S2 holds the ball up, it does not fall.

| Button, LED | |
|---|---|
| S1 | start again |
| S2 held | fly up |
| LED0 | on while the ball rises |

Try: a real jump. Give the ball a speed that S2 sets and that gravity takes away each frame.

## Build and simulate

```sh
cd 1.gowin && gw_sh ../../run-gowin.tcl
bash 2.sim/run-sim.sh            # lint, then the bench, S2 held
```

## Waves

```sh
WAVES=1 bash 2.sim/run-sim.sh   # then open 2.sim/tb_hdmi.wavecrux in WaveCrux (File > Open)
```

The view sits on the end of a frame. `frame_done` pulses after the last visible line. The game state (`ball_y`, `falling`, and new: `ball_top`, set by S2 on `btn_sync`) changes only there, once a frame, while the screen is blank. Then `vsync` gives its pulse, and a new frame starts.

[Next: HDMI lab 4: obstacles (game step 3) >](../LAB_4---Obstacles/README.md)<!-- nav -->
