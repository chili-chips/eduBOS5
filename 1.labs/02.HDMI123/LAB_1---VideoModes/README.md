[< Prev: HDMI lab 0: test pattern](../LAB_0---TestPattern/README.md) · [Back to **HDMI123**](../README.md) · [Next: HDMI lab 2: animation (game step 1) >](../LAB_2---Animation/README.md)<!-- nav -->

# HDMI lab 1: video modes

Why does a PC monitor take 1280x720 at 60.5 MHz, while a TV wants 74.25 MHz for the same picture?

**What you'll build:** the test pattern of lab 0, in five video modes. A mode is a set of numbers: how many pixels and lines are visible, how long the blanking is, where the syncs sit, and the pixel clock. The top's `MODE` parameter picks one; the back end and the PLL follow it.

**Where it lives:** before your PC sends a picture, it reads the monitor's list of modes over the HDMI cable (the EDID). Reduced blanking exists because flat panels, unlike CRTs, need no time for the beam to fly back.

## A line and a frame

Each line: the visible pixels, the front porch, the H sync, the back porch. Each frame: the visible lines, then the same in lines, with the V sync. The totals and the frame rate set the pixel clock: total pixels x total lines x 60 Hz. CEA-861 (TVs and monitors) keeps the long blanking of the CRT days; VESA CVT reduced blanking v2 (RB2) keeps it short, so the same 1280x720 needs 60.5 MHz, not 74.25 MHz. PC monitors take RB2; many TVs do not.

<div align="center">
  <img alt="Two frames of 1280x720 drawn to scale; the back end counts x along a line and y down the frame, in the order visible, front porch, sync, back porch. Left, CEA-861 VIC 4 for TVs and monitors: H total 1650 = 1280 + 110 + 40 + 220, with the H front porch at x 1280 to 1389, H sync at x 1390 to 1429 and H back porch at x 1430 to 1649; V total 750, with V front porch 5 lines at y 720 to 724, V sync 5 lines at y 725 to 729 and V back porch 20 lines at y 730 to 749; both syncs + (high); pixel clock 1650 x 750 x 60 Hz = 74.25 MHz, which the PLL makes exactly. Right, CVT reduced blanking v2 for PC monitors: H total 1360 = 1280 + 8 + 32 + 40, with the front porch at x 1280 to 1287, sync at x 1288 to 1319 and back porch at x 1320 to 1359; V total 741, with V front porch 7 lines at y 720 to 726, V sync 8 lines at y 727 to 734 and V back porch 6 lines at y 735 to 740; H sync + (high), V sync - (low); 1360 x 741 x 60 Hz = 60.466 MHz, and here 60.48 MHz from 27 MHz gives 60.01 Hz. The same picture with fewer clocks: RB2 sends 1 007 760 pixel clocks a frame, CEA 1 237 500, 19 % fewer" width="100%" src="0.doc/video-timing.png">
</div>

| `MODE` | Visible | Total | H front/sync/back, polarity | V front/sync/back, polarity | Pixel clock MHz: standard / here | Frame rate | Monitors |
|---|---|---|---|---|---|---|---|
| `MODE_1280X720_CEA` | 1280x720 | 1650x750 | 110/40/220 + | 5/5/20 + | 74.25 / 74.25 | 60.00 Hz | TVs and monitors (CEA-861 VIC 4, VESA DMT) |
| `MODE_1280X720_RB2` | 1280x720 | 1360x741 | 8/32/40 + | 7/8/6 - | 60.466 / 60.48 | 60.01 Hz | PC monitors; the default of the other labs |
| `MODE_1024X768_RB2` | 1024x768 | 1104x790 | 8/32/40 + | 8/8/6 - | 52.33 / 52.20 | 59.85 Hz | PC monitors |
| `MODE_800X600_RB2` | 800x600 | 880x618 | 8/32/40 + | 4/8/6 - | 32.63 / 32.40 | 59.58 Hz | PC monitors |
| `MODE_1280X960_RB2` | 1280x960 | 1360x988 | 8/32/40 + | 14/8/6 - | 80.62 / 81.00 | 60.28 Hz | PC monitors |

The same pattern in all five, from the simulation, to one scale. The pattern scales itself: it is painted from fractions of the screen.

<div align="center">
  <img alt="From the frame bench, frame 30 of the test pattern in each of the five modes, drawn to one scale, each inside a grey band for its blanking. 0: 1280x720 CEA, total 1650 x 750, with a wide grey band at the right and a thin one below. 1: 1280x720 RB2, total 1360 x 741, the same picture with a thin band. 2: 1024x768 RB2, total 1104 x 790. 3: 800x600 RB2, total 880 x 618. 4: 1280x960 RB2, total 1360 x 988. In every mode the eight bars, the grey ramp, the tartan and the white frame fill the visible part; the 64x64 square is at x = 61, y = 61, the same size in every mode, so it covers more of the smaller screens" width="100%" src="0.doc/modes.png">
</div>

## Clocks from a PLL

HDMI sends 10 bits per pixel on each channel, so the serializers run at 5x the pixel clock, on both edges. The Gowin rPLL makes that 5x clock from the board's 27 MHz with whole-number dividers; `CLKDIV` divides it by 5 into the pixel clock ([`fpga_hdmi_pll.sv`](../../../2.rtl/1.lib/video/hdmi/GOWIN/fpga_hdmi_pll.sv)). Where 27 MHz cannot hit the standard exactly, the frame rate moves a little. All five modes fit the GW2AR-18's PLL (serial clock 162 to 405 MHz; the PLL goes to 625 MHz). 1920x1080 at 60 Hz needs 742.5 MHz: out of reach, so it is not a mode.

<div align="center">
  <img alt="The 27 MHz oscillator on pin 4 feeds the rPLL in fpga_hdmi_pll.sv: divide by IDIV_SEL + 1 to the PFD (3 to 500 MHz), multiply by FBDIV_SEL + 1 to CLKOUT (up to 625 MHz), and the VCO = CLKOUT x ODIV_SEL (500 to 1250 MHz). CLKOUT is clk_ser, 5 x the pixel clock, 2 bits a clock on both edges. CLKDIV divides it by 5 into clk_pix, which drives the x, y counters, the front end, the TMDS encoders and the serializers. srst_n stays low until the rPLL locks. The five modes, as IDIV, FBDIV, ODIV, PFD, VCO, clk_ser, clk_pix, standard clock and frame rate: 1280x720 CEA 3, 54, 2, 6.75, 742.5, 371.25, 74.25, 74.25 MHz, 60.00 Hz; 1280x720 RB2 4, 55, 2, 5.4, 604.8, 302.4, 60.48, 60.466 MHz, 60.01 Hz; 1024x768 RB2 2, 28, 2, 9, 522, 261, 52.2, 52.33 MHz, 59.85 Hz; 800x600 RB2 0, 5, 4, 27, 648, 162, 32.4, 32.63 MHz, 59.58 Hz; 1280x960 RB2 0, 14, 2, 27, 810, 405, 81, 80.621 MHz, 60.28 Hz. All inside the GW2AR-18 limits. Worked out for 720p RB2: 27 / 5 = 5.4 MHz, x 56 = 302.4 MHz, / 5 = 60.48 MHz. No 1920x1080 at 60 Hz: 2200 x 1125 x 60 Hz = 148.5 MHz, x 5 = 742.5 MHz, above the 625 MHz limit" width="100%" src="0.doc/pll-clocks.png">
</div>

## TMDS

Each 8-bit colour becomes a 10-bit symbol ([`hdmi_tmds_enc.sv`](../../../2.rtl/1.lib/video/hdmi/hdmi_tmds_enc.sv)). Step 1 cuts the transitions (fewer edges, less to radiate); step 2 keeps the line's ones and zeros balanced (no DC on the cable). In the blanking, four control symbols carry the syncs on channel 0. They have 7 or 8 transitions, a data symbol never more than 5, so a receiver tells them apart.

<div align="center">
  <img alt="TMDS in hdmi_tmds_enc.sv, worked out for the game labs' sky, 0x21; bits written 9 to 0, bit 0 sent first. The byte 0010 0001 has 2 ones and 3 transitions. Step 1, fewer transitions: q[0] = d[0] and q[i] = d[i] XOR q[i-1], or XNOR when the byte has more than 4 ones, or exactly 4 with d[0] = 0; bit 8 says which. 0x21 has 2 ones, so XOR: q = 1 0001 1111, 1 transition in bits 7 to 0 instead of 3. Step 2, DC balance: dc_bias counts ones minus zeros sent in the line, in steps of 2, and goes back to 0 in the blanking. The line's first 0x21 goes out as it is, 01 0001 1111, and dc_bias goes from 0 to +1. The next 0x21 leans the same way, so bits 7 to 0 are inverted and bit 9 is set: 11 1110 0000, 5 ones and 5 zeros, and dc_bias stays +1. Step 3, in the blanking: channel 0 sends {vsync, hsync}, channels 1 and 2 send 00. ctl 00 is 1101010100 and ctl 01 is 0010101011, 7 transitions each; ctl 10 is 0101010100 and ctl 11 is 1010101011, 8 transitions each; a data symbol has at most 5. In RB2 the V sync is active low, so a normal line's blanking sends ctl 10 or 11" width="100%" src="0.doc/tmds-encoder.png">
</div>

Then each symbol goes out one bit at a time, bit 0 first, on its own differential pair, next to a fourth pair with the clock:

<div align="center">
  <img alt="Four lanes: tmds[0] (blue and the syncs), tmds[1] (green) and tmds[2] (red), 10 bits each, and the constant 00000_11111, each go through an OSER10 10:1 serializer and a TLVDS_OBUF to the pairs D0 on pins 35/36, D1 on 37/38, D2 on 39/40 and CLK on 33/34. Each OSER10 takes a whole symbol on clk_pix and sends its 10 bits on both edges of clk_ser = 5 x clk_pix. One pixel clock at 1280x720 RB2: clk_pix 60.48 MHz, 16.53 ns; clk_ser 302.4 MHz, five periods; the CLK pair high for 5 bit times and low for 5; the D0 pair sends the line's first 0x21, symbol 01 0001 1111, bit 0 first, each bit 1.653 ns. The receiver samples in the middle of each tenth of the CLK pair's period, as tb_hdmi.sv does. 60.48 MHz x 10 bits = 604.8 Mbit/s a pair; 3 data pairs = 1.81 Gbit/s" width="100%" src="0.doc/tmds-serializer.png">
</div>

## Build and simulate

```sh
(cd 1.gowin && gw_sh ../../run-gowin.tcl)
bash 2.sim/run-sim.sh            # lint, then the bench in all five modes (MODES="0 1 2 3 4")
```

For each mode the bench checks, at the HDMI pins: the line and frame totals, the sync widths and polarities, the visible pixels and lines, both front porches, the pixel clock against the PLL settings and the standard (1%), the frame rate (59.5 to 60.5 Hz), and the white frame of the pattern. The bench first checks the mode against its own table of the standards, and the PLL settings against the GW2AR-18 limits. `WAVES=1` writes an FST of the first 3 lines after the first V sync and of the next V sync: open it in WaveCrux.

## Waves

```sh
WAVES=1 bash 2.sim/run-sim.sh   # then open 2.sim/tb_hdmi.wavecrux in WaveCrux (File > Open)
```

The view sits on the end of a line, in mode 0, the first of `MODES`. `x` counts past the last visible pixel. `blank` rises, `hsync` gives its pulse, and `tmds` carries control symbols (the syncs) instead of pixels. After the blanking, `x` is 0 and `y` one line down. The end of a frame, line by line, from the same FST:

<div align="center">
  <img alt="From the bench, in mode 0, 1280x720 CEA: the end of a frame, line by line, from line 719, the last visible one, to line 731. blank is low for the visible part of line 719 and high from its end on: every later line is blanking. hsync gives a short pulse once a line, 1650 pixel clocks apart. frame_done is high for one clock at x = 0 of line 720. vsync, active high in CEA, is high for 5 lines, from line 725 to the end of line 729" width="100%" src="0.doc/waves-frame-end.png">
</div>

And two pixels at the pins, bit by bit:

<div align="center">
  <img alt="From the bench, in mode 0, 1280x720 CEA: two pixels of the white bottom line at the pins, 20 bit times. clk_pix, and clk_ser at 5 times its rate. The TMDS clock pair is high for 5 bit times and low for 5: a symbol starts at each of its rising edges, marked red. Data pair 0, blue, carries 10 bits a pixel clock, read b0 to b9 in the middle of each tenth: the first symbol is 1000000000 (b9 to b0), the second 0011111111. Both are white, 0xFF: the encoder sends the first one inverted and the second as it is, so the line stays DC balanced. 74.25 MHz pixel clock: 742.5 Mbit/s on each data pair" width="100%" src="0.doc/waves-serial.png">
</div>

`WAVES=1 PICS=1` redraws the mode picture and these two from the run.

## Try it yourself

1. **Your monitor.** Set `MODE` in [`1.gowin/src/top.sv`](1.gowin/src/top.sv) (here `MODE_1280X720_CEA`, the TV mode), rebuild, and see which modes your monitor takes. Its on-screen menu shows the mode it sees. Buttons and LEDs: as in lab 0.
2. **Count the clocks.** In 1280x720 RB2, what share of the pixel clocks is blanking? In CEA?
3. **A new mode.** Find the RB2 numbers for 1280x800 (CVT), add the mode to `hdmi_pkg.sv`, and find rPLL dividers for it. How close to 60 Hz do you get?
4. **Bold: decode a symbol.** Take the two symbols in the serial picture above and undo the encoder by hand: bit 9, then bit 8. Which byte is it?

## Go further

- [Coordinated Video Timings](https://en.wikipedia.org/wiki/Coordinated_Video_Timings): where reduced blanking comes from.
- [Project F: Video Timings](https://projectf.io/posts/video-timings-vga-720p-1080p/): porches and syncs of the common modes.
- [Extended Display Identification Data](https://en.wikipedia.org/wiki/Extended_Display_Identification_Data): how a monitor tells the PC its modes.

[Next: HDMI lab 2: animation (game step 1) >](../LAB_2---Animation/README.md)<!-- nav -->
