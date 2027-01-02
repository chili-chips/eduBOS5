[< Prev: HDMI lab 5: hitbox (game step 4)](../LAB_5---Hitbox/README.md) · [Back to **HDMI123**](../README.md) · [Next: HDMI lab 7: flight on click (game step 6) >](../LAB_7---FlightOnClick/README.md)<!-- nav -->

# HDMI lab 6: constant flight (game step 5)

Your board's six LEDs become the bird's wings.

**What you'll build:** the ball is a swallow. The board's six LEDs beat its wings all the time, until game over: they light from the middle outwards, all six, then go dark from the middle outwards, one phase every 16 frames. From the simulation, the screen and the LEDs (drawn under it), with lab 5's buttons:

<div align="center">
  <img alt="Animated, from the frame bench, in real time, one GIF frame every 3 frames: lab 5's game with the same buttons, and under the screen the six LEDs beating the swallow's wings: lit from the middle outwards until all six are on, then dark from the middle outwards, a phase every 16 frames. The ball passes the first pipe through its gap; on the second pass it hits the pipe at frame 319; from frame 320 the screen is red and the LEDs are dark" width="60%" src="0.doc/wings.gif">
</div>

**Where it lives:** games animate their sprites the same way: a frame counter picks the next picture of a short table every few frames.

## What is new

- `wings_n`: a function with the 8 phases of a wing beat, as a table (`unique case`). 0 lights an LED.
- `wing_frames` counts frames, `wing_phase` steps through the table: a second clock divider, this one in frames.

<div align="center">
  <img alt="Lab 6: a wing beat on the LEDs, 8 phases, 16 frames each. wings_n(wing_phase) drives LED5 to LED0, and a 0 lights the LED. Phase 0, 111111, frames 0 to 15: all dark. Phase 1, 110011, frames 16 to 31: LED3 and LED2 lit. Phase 2, 100001, frames 32 to 47: LED4 to LED1 lit. Phases 3, 4 and 5, 000000, frames 48 to 95: all six lit. Phase 6, 001100, frames 96 to 111: LED5, LED4, LED1, LED0 lit, the middle dark. Phase 7, 011110, frames 112 to 127: only LED5 and LED0 lit. The chain: frame_done, 60 a second, drives wing_frames, 4 bits counting 0 to 15. At 15 it goes back to 0, and wing_phase, 3 bits, adds 1, 0 to 7 and then 0 again. wing_phase goes into the wings_n table, a unique case, and out on led_n, 6 pins. It is a clock divider in frames: it counts frame_done pulses, not clocks. 128 frames make a beat, 2.13 s at 60 Hz. At game over the counters stop and the LEDs go dark" width="100%" src="0.doc/wing-beat.png">
</div>

The run, frame by frame: the LEDs beat every 128 frames and go dark at game over.

<div align="center">
  <img alt="The frame bench's run of lab 6, frame by frame. Top, the ball's centre and the gap, second pipe_x, third S2, as in lab 5: through the gap on the first pass, game over from frame 320, shaded red. Bottom, LED0 to LED5, lit in orange: a wing beat every 128 frames, phases of 16 frames: LED2 and LED3 first, then LED1 to LED4, then all six for 48 frames, then the outer four, then only LED0 and LED5, then all dark; two and a half beats, then dark from game over on" width="100%" src="0.doc/trace.png">
</div>

| Button, LED | |
|---|---|
| S1 | start again |
| S2 held | fly up |
| LED0..LED5 | the wings |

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

The view sits on the end of a frame. `frame_done` pulses after the last visible line. The game state (`ball_y`, `pipe_x`, `game_over`, and new: `wing_phase`, the wings on `led_n`) changes only there, once a frame, while the screen is blank. Then `vsync` gives its pulse, and a new frame starts.

## Try it yourself

1. **Your own wing beat.** Change the table, or the 16 frames per phase.
2. **Faster when rising.** Beat the wings twice as fast while the ball goes up.
3. **Bold: draw the wings.** Put two wings on the ball on the screen too, in step with the LEDs.

## Go further

- [Frequency divider](https://en.wikipedia.org/wiki/Frequency_divider): a counter divides a clock; here, the frame rate.
- [Sprite (computer graphics)](https://en.wikipedia.org/wiki/Sprite_(computer_graphics)): the moving pictures of 2D games.

[Next: HDMI lab 7: flight on click (game step 6) >](../LAB_7---FlightOnClick/README.md)<!-- nav -->
