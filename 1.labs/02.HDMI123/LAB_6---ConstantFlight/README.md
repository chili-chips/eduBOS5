[< Prev: HDMI lab 5: hitbox (game step 4)](../LAB_5---Hitbox/README.md) · [Back to **HDMI123**](../README.md)<!-- nav -->

# HDMI lab 6: constant flight (game step 5)

Your board's six LEDs become the bird's wings.

The ball is a swallow. The board's six LEDs beat its wings all the time, until game over: they light from the middle outwards, all six, then go dark from the middle outwards, one phase every 16 frames.

## What is new

- `wings_n`: a function with the 8 phases of a wing beat, as a table (`unique case`). 0 lights an LED.
- `wing_frames` counts frames, `wing_phase` steps through the table: a second clock divider, this one in frames.

| Button, LED | |
|---|---|
| S1 | start again |
| S2 held | fly up |
| LED0..LED5 | the wings |

Try: your own wing beat. Change the table, or the 16 frames per phase.

## Build and simulate

```sh
cd 1.gowin && gw_sh ../../run-gowin.tcl
bash 2.sim/run-sim.sh
```

## Waves

```sh
WAVES=1 bash 2.sim/run-sim.sh   # then open 2.sim/tb_hdmi.wavecrux in WaveCrux (File > Open)
```

The view sits on the end of a frame. `frame_done` pulses after the last visible line. The game state (`ball_y`, `pipe_x`, `game_over`, and new: `wing_phase`, the wings on `led_n`) changes only there, once a frame, while the screen is blank. Then `vsync` gives its pulse, and a new frame starts.

[Next: HDMI lab 7: flight on click (game step 6) >](../LAB_7---FlightOnClick/README.md)<!-- nav -->
