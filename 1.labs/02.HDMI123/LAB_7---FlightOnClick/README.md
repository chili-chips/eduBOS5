[< Prev: HDMI lab 6: constant flight (game step 5)](../LAB_6---ConstantFlight/README.md) · [Back to **HDMI123**](../README.md)<!-- nav -->

# HDMI lab 7: flight on click (game step 6)

Press once, flap once. Harder than it sounds.

The swallow beats its wings once each time S2 is pressed: 8 phases, 4 frames each (about half a second), then the LEDs rest until the next press.

## What is new

- An edge detector, sampled once per frame: `s2_q` is S2 at the last `frame_done`, so `btn_sync[1] & ~s2_q` at `frame_done` is one press. Sampling at 60 Hz also debounces the button: its bounces last a few ms, a frame 16.7 ms.
- `beating`: a beat runs to its end; a press during a beat is ignored.
- The table ends on all-dark, so the LEDs rest between beats.

| Button, LED | |
|---|---|
| S1 | start again |
| S2 | fly up (held), one wing beat (each press) |
| LED0..LED5 | the wings |

Try: count the wing beats and show the count on the LEDs at game over; or count the pipes passed, as a score.

## Build and simulate

```sh
cd 1.gowin && gw_sh ../../run-gowin.tcl
bash 2.sim/run-sim.sh
```

## Waves

```sh
WAVES=1 bash 2.sim/run-sim.sh   # then open 2.sim/tb_hdmi.wavecrux in WaveCrux (File > Open)
```

The view sits on the end of a frame. `frame_done` pulses after the last visible line. The game state (`ball_y`, `pipe_x`, `game_over`, and `wing_phase`, now one beat per S2 press) changes only there, once a frame, while the screen is blank. Then `vsync` gives its pulse, and a new frame starts.

[Back to **HDMI123**](../README.md)

[Next: 3. Fake frame buffer >](../../03.fake-frame-buffer/README.md)<!-- nav -->
