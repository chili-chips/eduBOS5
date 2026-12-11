[< Prev: HDMI lab 1: video modes](../LAB_1---VideoModes/README.md) · [Back to **HDMI123**](../README.md)<!-- nav -->

# HDMI lab 2: animation (game step 1)

Every game starts with something that moves.

A small game, built in six steps: a bird (a yellow ball) flies through pipes. Each lab's `1.gowin/src/top.sv` is the previous one plus a few lines: compare them side by side.

Here the ball flies up to the top of the screen and falls back to the ground, again and again.

## What you learn

- **Drawing a circle.** A pixel is in the ball when `dx*dx + dy*dy <= R*R`, with `dx`, `dy` its distance from the centre. Only inside the ball's square are the squares worked out: small numbers, small multipliers.
- **State, once per frame.** `ball_y` and `falling` change on `frame_done`, in the blanking. 3 pixels per frame at 60 Hz is 180 pixels per second.
- **Signed numbers.** `dx` can be negative: `spos_t` is a signed type, one bit wider than the screen position.
- **Buttons.** S1 and S2 are synchronized to the pixel clock (two flops) before the game reads them.

| Button, LED | |
|---|---|
| S1 | start again |
| S2 held | pause |
| LED0 | on while the ball rises |

Try: gravity. Let the ball fall faster and faster, then turn it round at the ground.

## Build and simulate

```sh
cd 1.gowin && gw_sh ../../run-gowin.tcl
bash 2.sim/run-sim.sh            # lint, then the bench: the HDMI timing at the pins
```

## Waves

```sh
WAVES=1 bash 2.sim/run-sim.sh   # then open 2.sim/tb_hdmi.wavecrux in WaveCrux (File > Open)
```

The view sits on the end of a frame. `frame_done` pulses after the last visible line. The game state (`ball_y`, `falling`) changes only there, once a frame, while the screen is blank. Then `vsync` gives its pulse, and a new frame starts.

[Next: HDMI lab 3: jumping (game step 2) >](../LAB_3---Jumping/README.md)<!-- nav -->
