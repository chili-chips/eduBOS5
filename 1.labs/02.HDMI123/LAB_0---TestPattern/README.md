[< Prev: 2. HDMI123: video labs](../README.md) · [Back to **HDMI123**](../README.md)<!-- nav -->

# HDMI lab 0: test pattern

Your first picture on a monitor. The Tang Nano 20K sends 1280x720 at 60 Hz over its HDMI port: colour bars, a grey ramp, a tartan, a white frame on the outermost pixels, and a square that bounces around.

## What you learn

- **A video signal is a scan.** The back end ([`hdmi_backend.sv`](../0.hdmi-core/hdmi_backend.sv)) counts `x` (pixels in a line) and `y` (lines in a frame), visible part first, then the blanking, with the syncs in it. For each `x`, `y` your logic returns the colour, `pix`, in the same clock: that is all a front end does.
- **Painting with comparators.** [`hdmi_test_pattern.sv`](../0.hdmi-core/hdmi_test_pattern.sv): the bar is which eighth of the screen `x` is in; the grey ramp is `x` scaled to 0..255 by a multiply and a shift, no divider; the tartan is bits of `x` and `y`.
- **Moving things.** The square moves once per frame, on `frame_done`, while the beam is in the blanking. Each frame shows it whole: no tearing.
- **The white frame checks the timing.** If a monitor shows all four white edges, every pixel arrives where it should.

## Try it

| Button, LED | |
|---|---|
| S2 held | the square stands still |
| S1 | the square goes back to the top left corner |
| LED0..LED5 | a frame counter: LED0 toggles every 32 frames (about 0.5 s) |

Change the pattern in `hdmi_test_pattern.sv`: a circle, a checkerboard (`x[5] ^ y[5]`), your own colours.

## Build and simulate

```sh
cd 1.gowin && gw_sh ../../run-gowin.tcl   # or open lab_0.gprj in the Gowin IDE, Run All
bash 2.sim/run-sim.sh                     # Verilator lint, then the bench in JanusHDL
```

The bench ([`tb_hdmi.sv`](../0.hdmi-core/sim/tb_hdmi.sv)) reads the HDMI pins like a monitor: it recovers the bits, decodes the symbols and checks the timing, the white frame and the black bar next to it.

## Waves

```sh
WAVES=1 bash 2.sim/run-sim.sh   # then open 2.sim/tb_hdmi.wavecrux in WaveCrux (File > Open)
```

The view sits on the end of a line. `x` counts past the last visible pixel. `blank` rises, `hsync` gives its pulse, and `tmds` carries control symbols (the syncs) instead of pixels. After the blanking, `x` is 0 and `y` one line down.

[Next: HDMI lab 1: video modes >](../LAB_1---VideoModes/README.md)<!-- nav -->
