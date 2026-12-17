[< Prev: HDMI lab 2: animation (game step 1)](../LAB_2---Animation/README.md) · [Back to **HDMI123**](../README.md) · [Next: HDMI lab 4: obstacles (game step 3) >](../LAB_4---Obstacles/README.md)<!-- nav -->

# HDMI lab 3: jumping (game step 2)

A game is a picture that listens to you.

**What you'll build:** the ball lies on the ground. Press S2 and it jumps: each frame S2 is held sets the top of the jump `JUMP` (100) pixels above the ball, so it climbs while you hold S2 (up to `TOP`). Let go and it finishes the jump, then falls back. From the simulation: a tap, then a long press.

<div align="center">
  <img alt="Animated, from the frame bench, in real time, one GIF frame every 3 frames: the yellow ball rests on the ground. At frame 20 S2 is tapped for one frame: the ball hops 100 pixels and falls back. From frame 90 S2 is held for 50 frames: the ball climbs all the while, goes on 100 pixels after S2 is let go, to about y = 415, then falls back to the ground by frame 255. Under the screen: the frame number, S1 and S2 (lit while pressed) and the six LEDs, LED0 lit while the ball rises" width="60%" src="0.doc/jump.gif">
</div>

**Where it lives:** one-button games live on this: Flappy Bird's bird rises only when you tap.

## What is new

- `ball_top`: where the ball rises to. S2 sets it `JUMP` pixels above the ball, never above `TOP`.
- The ball no longer turns round at the ground: it stays there until S2.
- S2 is handled after the move in the same frame, so a press wins over the fall; while S2 holds the ball up, it does not fall.

<div align="center">
  <img alt="Lab 3: one frame step, in the RTL's order, on frame_done. 1, move, the first if that matches. Rise when falling == 0 and ball_y is above ball_top: ball_y minus 3. Fall when (falling == 1 or S2 not held) and ball_y is above the ground, 660: ball_y plus 3, falling = 1. Otherwise stay: resting on the ground, or held up by S2 at its top. 2, then S2, if held: falling = 0, and ball_top = ball_y minus 100 if ball_y is more than 160, else 60 (TOP). That ball_y is the one before this frame's move. A press wins over the fall: both write falling in the same clock, and the non-blocking write that comes last in the code, S2's, is the one that sticks. An example, the ball's height frame by frame: a one-frame tap sets ball_top = 560, and the ball goes up 102 pixels and back down. S2 held keeps ball_top 100 pixels above the ball, so the ball climbs to TOP 60 and stays there while S2 is held. Let go and it falls. Reset or S1: ball_y = ball_top = 660 and falling = 1, so the ball rests on the ground. LED0 is on while falling = 0" width="100%" src="0.doc/jump-states.png">
</div>

The same run, frame by frame: the tap lifts the ball 100 pixels; the long press keeps lifting the top, and the ball climbs until 100 pixels after you let go.

<div align="center">
  <img alt="The frame bench's run of lab 3, frame by frame. Top, the ball's centre: on the ground at 660, a hop to 561 after the one-frame tap at frame 20, back on the ground at frame 90; then a climb while S2 is held from frame 90 to 139, on to its top near 415 at frame 174, and a fall back to 660 by frame 255. Middle, S2: a one-frame tap at 20, held from 90 to 139. Bottom, LED0: lit while the ball rises, frames 21 to 55 and 91 to 174" width="100%" src="0.doc/trace.png">
</div>

| Button, LED | |
|---|---|
| S1 | start again |
| S2 held | fly up |
| LED0 | on while the ball rises |

## Build and simulate

```sh
cd 1.gowin && gw_sh ../../run-gowin.tcl
bash 2.sim/run-sim.sh            # lint, then the bench, S2 held
PICS=1 SIMS=verilator bash 2.sim/run-sim.sh   # also the GIF and the trace, from the frame bench
```

## Waves

```sh
WAVES=1 bash 2.sim/run-sim.sh   # then open 2.sim/tb_hdmi.wavecrux in WaveCrux (File > Open)
```

The view sits on the end of a frame. `frame_done` pulses after the last visible line. The game state (`ball_y`, `falling`, and new: `ball_top`, set by S2 on `btn_sync`) changes only there, once a frame, while the screen is blank. Then `vsync` gives its pulse, and a new frame starts.

## Try it yourself

1. **A real jump.** Give the ball a speed that S2 sets and that gravity takes away each frame.
2. **Higher or lower.** Change `JUMP`. With the frame bench (`PICS=1`), what does the trace show?
3. **Bold: a double jump.** Allow a second press in the air, but only one, until the ball lands.

## Go further

- [Flappy Bird](https://en.wikipedia.org/wiki/Flappy_Bird): one tap, one flap.
- [Project F: FPGA Pong](https://projectf.io/posts/fpga-pong/): buttons into a game state machine, in logic.

[Next: HDMI lab 4: obstacles (game step 3) >](../LAB_4---Obstacles/README.md)<!-- nav -->
