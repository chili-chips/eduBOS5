[< Prev: HDMI lab 6: constant flight (game step 5)](../LAB_6---ConstantFlight/README.md) · [Back to **HDMI123**](../README.md) · [Next: 3. Fake frame buffer >](../../03.fake-frame-buffer/README.md)<!-- nav -->

# HDMI lab 7: flight on click (game step 6)

Press once, flap once. Harder than it sounds.

**What you'll build:** the swallow beats its wings once each time S2 is pressed: 8 phases, 4 frames each (about half a second), then the LEDs rest until the next press. From the simulation, four presses; the second comes during a beat and is ignored:

<div align="center">
  <img alt="Animated, from the frame bench, in real time, one GIF frame every 2 frames, 98 frames: S2 is pressed four times, for 3 frames each, at frames 8, 22, 46 and 80. Each press lifts the ball: it climbs from the ground into the gap and above. Under the screen, the six LEDs: the press at 8 starts a wing beat of 32 frames, the press at 22 comes during it and is ignored, the press at 46 starts the second beat and the press at 80 the third. The run stops before the pipe reaches the ball" width="60%" src="0.doc/clicks.gif">
</div>

**Where it lives:** every mechanical button and key bounces for a few milliseconds when pressed. Keyboards and game pads debounce their keys, or one press would count as many.

## What is new

- An edge detector, sampled once per frame: `s2_q` is S2 at the last `frame_done`, so `btn_sync[1] & ~s2_q` at `frame_done` is one press. Sampling at 60 Hz also debounces the button: its bounces last a few ms, a frame 16.7 ms.
- `beating`: a beat runs to its end; a press during a beat is ignored.
- The table ends on all-dark, so the LEDs rest between beats.

<div align="center">
  <img alt="Lab 7: one press, one wing beat, an edge detector sampled once per frame. btn_sync[1], S2 now, feeds s2_q, which takes S2 on frame_done, and an AND gate: S2 and not s2_q and frame_done and not beating. A press means S2 is down at this frame_done and was up at the last one: one press, one edge, however long S2 is held. The beat: from idle (beating = 0, LEDs dark), a press goes to beating (phase 0 to 7, 4 frames each), and after phase 7 it goes back to idle. A press during the beat is ignored, and the beat runs to its end. 8 times 4 = 32 frames, 0.53 s a beat. The table ends on all-dark, so the LEDs rest between beats. Frame by frame, S2 pressed three times, frame_done 0 to 43, with rows S2, s2_q, press, beating with its phase, and the six LEDs. S2 is held at frame_done 2 to 4: a press at 2, and beating runs phases 0 to 7 from 2 to 33. S2 at 12 and 13 is a press during the beat, crossed out and ignored. S2 at 36 to 38 starts the next beat at 36. Debounce for free: a button bounces for a few ms and a frame is 16.7 ms, so sampled once a frame, a bouncing press gives one edge, at most a frame late" width="100%" src="0.doc/click-edge.png">
</div>

The run, frame by frame: one beat per press, none for the press during a beat.

<div align="center">
  <img alt="The frame bench's run of lab 7, frame by frame, 98 frames. Top, the ball's centre: from the ground at 660, climbing after each press, to about 400 at frame 96. Second, pipe_x: from 1280 down to about 700, not yet at the ball. Third, S2: pressed at frames 8, 22, 46 and 80, 3 frames each. Bottom, LED0 to LED5: a beat from frame 8 to 40, none for the press at 22, a beat from 46 to 78, and one from 80 on: each beat lights LED2 and LED3, then LED1 to LED4, then all six, then the outer four, then LED0 and LED5, then all dark" width="100%" src="0.doc/trace.png">
</div>

| Button, LED | |
|---|---|
| S1 | start again |
| S2 | fly up (held), one wing beat (each press) |
| LED0..LED5 | the wings |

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

The view sits on the end of a frame. `frame_done` pulses after the last visible line. The game state (`ball_y`, `pipe_x`, `game_over`, and `wing_phase`, now one beat per S2 press) changes only there, once a frame, while the screen is blank. Then `vsync` gives its pulse, and a new frame starts.

## Try it yourself

1. **Count the beats.** Show the count on the LEDs at game over.
2. **A score.** Count the pipes passed instead.
3. **Queue a press.** Let a press during a beat start the next beat right after it.
4. **Bold: no debounce.** Sample S2 every pixel clock instead of once a frame. What would a real, bouncing button do now?

## Go further

- [Contact bounce](https://en.wikipedia.org/wiki/Switch#Contact_bounce): why a button press is many presses.
- [Project F: FPGA Pong](https://projectf.io/posts/fpga-pong/): more game logic, with buttons, in an FPGA.

[Back to **HDMI123**](../README.md)

[Next: 3. Fake frame buffer >](../../03.fake-frame-buffer/README.md)<!-- nav -->
