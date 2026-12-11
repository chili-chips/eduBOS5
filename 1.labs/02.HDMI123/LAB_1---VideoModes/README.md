[< Prev: HDMI lab 0: test pattern](../LAB_0---TestPattern/README.md) · [Back to **HDMI123**](../README.md)<!-- nav -->

# HDMI lab 1: video modes

Why does a PC monitor take 1280x720 at 60.5 MHz, while a TV wants 74.25 MHz for the same picture?

The test pattern of lab 0, in another video mode. A mode is a set of numbers: how many pixels and lines are visible, how long the blanking is, where the syncs sit, and the pixel clock. The top's `MODE` parameter picks one; the back end and the PLL follow it.

## What you learn

- **A line and a frame.** Each line: the visible pixels, the front porch, the H sync, the back porch. Each frame: the visible lines, then the same in lines, with the V sync. The totals and the frame rate set the pixel clock: total pixels x total lines x 60 Hz.
- **Two families.** CEA-861 (TVs and monitors) has a long blanking from the CRT days. VESA CVT reduced blanking v2 (RB2) keeps it short: the same 1280x720 needs 60.5 MHz, not 74.25 MHz. PC monitors take RB2; many TVs do not.
- **Clocks from a PLL.** HDMI sends 10 bits per pixel on each channel, so the serializers run at 5x the pixel clock on both edges. The Gowin rPLL makes that 5x clock from the board's 27 MHz with whole-number dividers; `CLKDIV` divides it by 5 into the pixel clock ([`fpga_hdmi_pll.sv`](../0.hdmi-core/GOWIN/fpga_hdmi_pll.sv)). Where 27 MHz cannot hit the standard exactly, the frame rate moves a little.
- **TMDS.** Each 8-bit colour becomes a 10-bit symbol with few transitions and a balanced number of ones and zeros ([`hdmi_tmds_enc.sv`](../0.hdmi-core/hdmi_tmds_enc.sv)); in the blanking, four control symbols carry the syncs on channel 0.

## The modes

| `MODE` | Visible | Total | H front/sync/back, polarity | V front/sync/back, polarity | Pixel clock MHz: standard / here | Frame rate | Monitors |
|---|---|---|---|---|---|---|---|
| `MODE_1280X720_CEA` | 1280x720 | 1650x750 | 110/40/220 + | 5/5/20 + | 74.25 / 74.25 | 60.00 Hz | TVs and monitors (CEA-861 VIC 4, VESA DMT) |
| `MODE_1280X720_RB2` | 1280x720 | 1360x741 | 8/32/40 + | 7/8/6 - | 60.466 / 60.48 | 60.01 Hz | PC monitors; the default of the other labs |
| `MODE_1024X768_RB2` | 1024x768 | 1104x790 | 8/32/40 + | 8/8/6 - | 52.33 / 52.20 | 59.85 Hz | PC monitors |
| `MODE_800X600_RB2` | 800x600 | 880x618 | 8/32/40 + | 4/8/6 - | 32.63 / 32.40 | 59.58 Hz | PC monitors |
| `MODE_1280X960_RB2` | 1280x960 | 1360x988 | 8/32/40 + | 14/8/6 - | 80.62 / 81.00 | 60.28 Hz | PC monitors |

The rPLL settings (IDIV, FBDIV, ODIV) and its limits are in `fpga_hdmi_pll.sv`: all five modes fit (serial clock 162 to 405 MHz; the GW2AR-18 PLL goes to 625 MHz). 1920x1080 at 60 Hz needs a 742.5 MHz serial clock: out of reach, so it is not a mode.

## Try it

Set `MODE` in [`1.gowin/src/top.sv`](1.gowin/src/top.sv) (here `MODE_1280X720_CEA`, the TV mode), rebuild, and see which modes your monitor takes. Its on-screen menu shows the mode it sees. Buttons and LEDs: as in lab 0.

## Build and simulate

```sh
cd 1.gowin && gw_sh ../../run-gowin.tcl
bash 2.sim/run-sim.sh            # lint, then the bench in all five modes (MODES="0 1 2 3 4")
```

For each mode the bench checks, at the HDMI pins: the line and frame totals, the sync widths and polarities, the visible pixels and lines, both front porches, the pixel clock against the PLL settings and the standard (1%), the frame rate (59.5 to 60.5 Hz), and the white frame of the pattern. The bench first checks the mode against its own table of the standards, and the PLL settings against the GW2AR-18 limits. `WAVES=1` writes an FST of the first 3 lines after the first V sync and of the next V sync: open it in WaveCrux.

## Waves

```sh
WAVES=1 bash 2.sim/run-sim.sh   # then open 2.sim/tb_hdmi.wavecrux in WaveCrux (File > Open)
```

The view sits on the end of a line, in mode 0, the first of `MODES`. `x` counts past the last visible pixel. `blank` rises, `hsync` gives its pulse, and `tmds` carries control symbols (the syncs) instead of pixels. After the blanking, `x` is 0 and `y` one line down.

[Next: HDMI lab 2: animation (game step 1) >](../LAB_2---Animation/README.md)<!-- nav -->
