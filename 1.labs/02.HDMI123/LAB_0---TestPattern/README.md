[< Prev: 2. HDMI123: video labs](../README.md) · [Back to **HDMI123**](../README.md) · [Next: HDMI lab 1: video modes >](../LAB_1---VideoModes/README.md)<!-- nav -->

# HDMI lab 0: test pattern

Your first picture on a monitor, and not one byte of it is stored anywhere.

**What you'll build:** the Tang Nano 20K sends 1280x720 at 60 Hz over its HDMI port: colour bars, a grey ramp, a tartan, a white frame on the outermost pixels, and a square that bounces around. Here is frame 60, as the simulation sends it:

<div align="center">
  <img alt="Frame 60 of the simulation, 1280x720, decoded from the TMDS symbols the top sends. The top three fifths: eight colour bars, 160 pixels each, white, yellow, cyan, green, magenta, red, blue, black. Then a grey ramp from black at the left to white at the right, then a tartan of the bits of x and y. A 1-pixel white frame runs round the edge. The 64x64 square, at x = 121, y = 121 after 60 frames of 2 pixels, shows the inverse of what is under it: black on the white bar, blue on the yellow one" width="100%" src="0.doc/frame.png">
</div>

**Where it lives:** TV studios have lined up their monitors with colour bars for decades (the SMPTE bars). A pattern like this one tells you at a glance whether the colours, the edges and the timing are right.

## How it works

**A video signal is a scan.** The back end ([`hdmi_backend.sv`](../../../2.rtl/1.lib/video/hdmi/hdmi_backend.sv)) counts `x` (pixels in a line) and `y` (lines in a frame): the visible part first, then the blanking, with the syncs in it. For each `x`, `y` your logic returns the colour, `pix`, in the same clock. That is all a front end does.

<div align="center">
  <img alt="A frame is a scan, in 1280x720 RB2. x counts 0 to 1359: visible 0 to 1279, front porch 8 (1280 to 1287), H sync 32 (1288 to 1319), back porch 40 (1320 to 1359). y counts 0 to 740: visible 0 to 719, front porch 7 lines (720 to 726), V sync 8 lines (727 to 734), back porch 6 lines (735 to 740). The blanking is drawn far wider than it is: 80 of 1360 pixels, 21 of 741 lines. The beam runs each line left to right, 1360 clocks, then the next line; after line 740 it goes back to x = 0, y = 0. A red dot at x = 0, y = 720 marks frame_done: the visible part is done, and the square of lab 0 and the game move then, in the blanking, so every frame shows them whole. For each x, y your logic returns pix, 24 bits of r, g, b, in the same clock. RB2 syncs: hsync high for x 1288 to 1319, vsync low for y 727 to 734. At 60.48 MHz a pixel is 16.5 ns, a line 22.49 µs, a frame 16.66 ms: 60.01 frames a second. 1360 x 741 = 1 007 760 clocks a frame, 921 600 of them visible pixels (91%)" width="100%" src="0.doc/scan.png">
</div>

**Painting with comparators.** [`hdmi_test_pattern.sv`](../../../2.rtl/1.lib/video/hdmi/hdmi_test_pattern.sv) needs no memory: each region is a comparison of `x` and `y`. The bar is which eighth of the screen `x` is in; the grey ramp is `x` scaled to 0..255 by a multiply and a shift, no divider; the tartan is bits of `x` and `y`.

<div align="center">
  <img alt="Painting with comparators: the test pattern on a monitor, and how hdmi_test_pattern.sv paints each region from x and y alone, with no memory. 1, the white frame: x == 0, x == 1279, y == 0 or y == 719 paints white; it is tested first and wins over the rest. 2, eight colour bars above line 432, three fifths of 720: bar = k where x is at least k x 160, then r = ~bar[1], g = ~bar[2], b = ~bar[0]; a table gives bars 000 to 111 as white, yellow, cyan, green, magenta, red, blue, black. 3, a grey ramp above line 576: grey = (x x 13107) shifted right by 16, which is x x 256 / 1280 with a multiply and a shift and no divider, 0 at the left to 255 at the right. 4, a tartan in the rest, from bits of x and y: r = {y[5], x[5], y[5], x[5], 4'h4}, g = {y[6], x[3], y[6], x[3], 4'h3}, b = {x[7], y[1], x[7], y[1], 4'h2}. 5, the 64x64 square paints the inverse of what is under it, here cyan on the red bar; it moves 2 px a frame on frame_done and bounces inside the white frame; S2 held stops it, S1 sends it back to (1, 1)" width="100%" src="0.doc/test-pattern-recipe.png">
</div>

**Moving things.** The square moves once per frame, on `frame_done`, while the beam is in the blanking. Each frame shows it whole: no tearing.

**The white frame checks the timing.** If a monitor shows all four white edges, every pixel arrives where it should.

| Button, LED | |
|---|---|
| S2 held | the square stands still |
| S1 | the square goes back to the top left corner |
| LED0..LED5 | a frame counter: LED0 toggles every 32 frames (about 0.5 s) |

## Build and simulate

```sh
cd 1.gowin && gw_sh ../../run-gowin.tcl   # or open lab_0.gprj in the Gowin IDE, Run All
bash 2.sim/run-sim.sh                     # Verilator lint, then the bench in JanusHDL
```

The bench ([`tb_hdmi.sv`](../../../2.rtl/1.lib/video/hdmi/sim/tb_hdmi.sv)) reads the HDMI pins like a monitor: it recovers the bits, decodes the symbols and checks the timing, the white frame and the black bar next to it.

## Waves

```sh
WAVES=1 bash 2.sim/run-sim.sh   # then open 2.sim/tb_hdmi.wavecrux in WaveCrux (File > Open)
```

The view sits on the end of a line. `x` counts past the last visible pixel. `blank` rises, `hsync` gives its pulse, and `tmds` carries control symbols (the syncs) instead of pixels. After the blanking, `x` is 0 and `y` one line down:

<div align="center">
  <img alt="From the bench, the end of a line in 1280x720 RB2, 100 pixel clocks from x = 1270. Braces mark the parts: visible up to x = 1279, front porch 8 (1280 to 1287), H sync 32 (1288 to 1319), back porch 40 (1320 to 1359), then x = 0 of the next line. blank rises a clock after x reaches 1280 and falls a clock after x is back at 0. hsync is high for 32 clocks, from a clock after x = 1288. TMDS channel 0 carries pixel symbols, changing every clock, then control symbol C2 (vsync 1, hsync 0: RB2's V sync is active low) for the front porch, C3 during the H sync, C2 again for the back porch, then pixels: a clock after blank and hsync" width="100%" src="0.doc/waves-line-end.png">
</div>

`WAVES=1 PICS=1` redraws this page's frame and wave picture from the run.

## Try it yourself

1. **A checkerboard.** Replace the tartan with `x[5] ^ y[5]`. How big is a square, and why?
2. **A ring.** Paint a white ring in the middle of the screen, from `dx*dx + dy*dy`.
3. **Your own colours.** Change the bar colours. Which bit of `bar` switches red, green, blue off?
4. **Bold: a faster square.** Make it move 5 pixels a frame. Does it still bounce inside the white frame? Read the turn-round tests first.

## Go further

- [Raster scan](https://en.wikipedia.org/wiki/Raster_scan): the picture, line by line, left to right.
- [SMPTE color bars](https://en.wikipedia.org/wiki/SMPTE_color_bars): the test pattern of the TV studios.
- [Project F: Beginning FPGA Graphics](https://projectf.io/posts/fpga-graphics/): the same ideas on other boards.

[Next: HDMI lab 1: video modes >](../LAB_1---VideoModes/README.md)<!-- nav -->
