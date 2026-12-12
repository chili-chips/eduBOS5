[< Prev: 3. Fake frame buffer](../03.fake-frame-buffer/README.md) · [Back to **eduBOS5**](../../README.md)<!-- nav -->

# Wall clock

Your RTC counts seconds in binary. Nobody reads binary on a wall. Let's turn 45296 into 12:34:56, in digits a hand tall.

**What you'll build:** a big clock on the HDMI screen: HH:MM:SS in seven-segment digits, made of [mega-characters](../03.fake-frame-buffer/README.md). The time comes from the [RTC](../01.poor-student-RTC/README.md). S1 adds an hour, S2 a minute. Still no CPU: two hardware state machines do it all.

<div align="center">
  <img alt="The bench's picture of the screen: 12:34:56 in large orange seven-segment digits on black; the segments that are off show in a very dim brown" width="80%" src="0.doc/sim-frame.png">
</div>

**Where it lives:** a digital watch, a microwave and a car dashboard all turn a binary count into decimal digits. Seven-segment digits sit on alarm clocks, fuel pumps and lift panels. And game consoles change the score between two frames, so you never see half a number.

## How it works

<div align="center">
  <img alt="Block diagram. System clock side, 108 MHz: fpga_pll, two button_press blocks, rtc, clock_reader, sec_to_hms. Pixel clock side, 60.48 MHz: hdmi_backend, pieces ROM, clock_painter, fake_frame_buffer. hms_sync sits on the border and carries the time across" width="100%" src="0.doc/wall-clock-blocks.png">
</div>

Five steps, one block each:

| Step | Block | Clock |
|---|---|---|
| 1. Count the time | [`rtc`](../../2.rtl/1.lib/rtc.sv), as in [the RTC lab (01)](../01.poor-student-RTC/README.md): 64-bit seconds, and nanoseconds | 108 MHz |
| 2. Read it, safely | [`clock_reader`](1.gowin/src/clock_reader.sv): an FSM, the CPU's stand-in | 108 MHz |
| 3. Seconds to HH:MM:SS | [`sec_to_hms`](1.gowin/src/sec_to_hms.sv): long division, one bit a clock | 108 MHz |
| 4. Cross to the screen's clock | [`hms_sync`](1.gowin/src/hms_sync.sv): a handshake | both |
| 5. Draw, in the blanking | [`clock_painter`](1.gowin/src/clock_painter.sv) writes the [fake frame buffer](../03.fake-frame-buffer/0.ffb-core) | 60.48 MHz |

The shared blocks are used, not copied: the HDMI core of [02.HDMI123](../02.HDMI123/0.hdmi-core), the frame buffer of [03.fake-frame-buffer](../03.fake-frame-buffer/0.ffb-core), `button_press` of [GPIO lab 3](../00.GPIO-LED-PushButton/README.md), and `rtc`, `debounce`, `fpga_pll` of [2.rtl](../../2.rtl/README.md). The six LEDs show the seconds in binary.

### Two state machines

<div align="center">
  <img alt="The two FSMs. clock_reader: S_LOAD, S_WAIT, S_READ, S_READ_SEC, S_CHECK, then S_SET on a press, or S_CONV and S_SEND on a new second, back to S_WAIT. clock_painter: S_CHARS_W, S_CHARS, S_CLEAR_W, S_CLEAR, then S_IDLE and S_DRAW in a loop" width="100%" src="0.doc/wall-clock-fsms.png">
</div>

**The reader** wakes every millisecond. It reads `nsec` first. That read makes the RTC copy its seconds in the same clock, so the seconds it reads next belong to the same moment. Read the seconds first, and they could change between the two reads: a torn time. [Lab 1](../01.poor-student-RTC/README.md) shows why.

If the second is new, the reader starts the conversion and hands the digits on. A press waits for the next read. Then the reader loads the RTC with the time plus 3600 or 60 seconds, and the `nsec` it just read. All in one go, so the clock loses only the 4 clocks (37 ns) from the read to the load.

Why every millisecond, and not once a second? The RTC has no "new second" signal. Polling every millisecond shows a new second at most 1 ms late. The screen still changes once a second.

**The painter** works only in the blanking. At start, it paints the 16 characters into the frame buffer, then clears the map. After that, it waits for a new time and draws the clock's tiles.

### Seconds to HH:MM:SS

The RTC counts seconds since a start: 45296 means 12:34:56 on the first day. By hand:

| Divide | Result | What it gives |
|---|---|---|
| 45296 ÷ 86400 | 0, rest **45296** | the time of day (whole days dropped) |
| 45296 ÷ 3600 | **12**, rest 2096 | hours |
| 2096 ÷ 60 | **34**, rest **56** | minutes, seconds |
| 12 ÷ 10, 34 ÷ 10, 56 ÷ 10 | 1 r 2, 3 r 4, 5 r 6 | the six digits |

Six divisions. A divider that finishes in one clock would be big and slow. So `sec_to_hms` divides the school way, in binary: one quotient bit a clock. Each clock it moves the next bit of the dividend into the rest, and asks: does the divisor fit? Yes: subtract, quotient bit 1. No: quotient bit 0.

The bench logged every step of the real hardware:

<div align="center">
  <img alt="Two tables from the bench. Top: the six divisions of 45296, each with quotient and rest; the digits 1 2 3 4 5 6. Bottom: the last six clocks of 56 divided by 10, bit by bit: the trial, whether 10 fits, the rest and the quotient bits, ending in 101 = 5, rest 6" width="90%" src="0.doc/divide.png">
</div>

64 clocks a division, 6 divisions: 384 clocks, 3.6 µs. One 18-bit subtractor does it all. That is the choice here: **slow, small, and easy to check by hand**. The clock has a whole second to spare, so speed does not matter.

A faster trick turns binary into decimal digits with no divider: shift, and add 3 to any digit of 5 or more ([double dabble](https://en.wikipedia.org/wiki/Double_dabble)). It still needs the divisions by 3600 and 60 first. Try it below.

### The screen: tiles and pieces

<div align="center">
  <img alt="The bench's frame with the 40 x 30 tile grid drawn on it. A dashed box marks the clock, 33 x 9 tiles from column 3, row 10. Smaller boxes mark the slots: H H colon M M colon S S" width="100%" src="0.doc/screen-layout.png">
</div>

The frame buffer shows 40 x 30 tiles of 32 x 24 pixels, each tile one of 16 characters. A digit is 4 x 9 tiles: 128 x 216 pixels. Each tile holds one **piece** of a segment:

<div align="center">
  <img alt="The 16 characters: 0 and 8 blank; 1 to 7 the pieces lit, in orange: left end, middle and right end of a horizontal bar, top, middle and bottom of a vertical bar, a dot; 9 to 15 the same pieces unlit, very dim" width="100%" src="0.doc/pieces.png">
</div>

Seven pieces, each lit or unlit, plus blank: all 16 characters, used up exactly. Bit 3 of a character ID says "unlit", bits 2..0 name the piece. Unlit segments stay faintly visible, like on a real display. Lit and unlit differ in brightness, not only in colour.

<div align="center">
  <img alt="The digits 0 to 9 and the colon, built from the pieces on a 4 x 9 tile grid; the segments that are off show dim" width="100%" src="0.doc/digits.png">
</div>

So a digit is two table lookups: the digit's segment pattern (`seg7` in [`clock_pkg.sv`](1.gowin/src/clock_pkg.sv)), then the piece of each tile. [`make-pieces.py`](1.gowin/make-pieces.py) draws the pieces into a ROM file, `src/pieces.INIT.vh`: 8 pieces x 32 lines of 32 bits. Open it: the 1s draw the pieces.

### No tearing: write only in the blanking

<div align="center">
  <img alt="Timeline of one frame from the bench: 720 lines of picture, then 21 lines of blanking, 28560 clocks. Below it, the three painter passes inside the blanking: 12288 writes for the characters, 2048 to clear the map, 297 to draw the time, each starting as the blanking starts" width="100%" src="0.doc/blanking.png">
</div>

While the screen shows the picture, the frame buffer reads its RAMs. A write then could show half the old time and half the new: **tearing**. So every pass of the painter starts as the blanking starts (`vblank` rises), and ends well before the blanking does. The longest pass, the characters, takes 12289 of the 28560 clocks. The painter checks this at elaboration, for its video mode.

### Crossing clocks: `hms_sync`

<div align="center">
  <img alt="The hms_sync handshake. System clock side: hold_a keeps the digits, req_a flips at each send. Pixel clock side: req_b passes two flops, a third remembers it; a flip makes hms_b take the digits. The flip goes back through two flops and clears busy" width="100%" src="0.doc/hms-sync.png">
</div>

The time is made at 108 MHz and drawn at 60.48 MHz: two clocks with no fixed relation. 24 bits can't just cross, since each bit could land in a different clock. So only one bit crosses, through two flops: a flip that says "new digits". The digits sit still in `hold_a` meanwhile, and the other side takes them only after it sees the flip. The flip comes back, too: until it does, the reader waits (`busy`).

## The real-life concept

- **An FSM drives a datapath.** The reader and the painter do what a small CPU would do in software, as fixed hardware.
- **Binary to decimal** costs real logic. Pick the method by what you have spare: here, time, so one subtractor.
- **Update in the blanking**, or keep two buffers: the two classic answers to tearing.
- **A clock domain crossing** by handshake: the bus is held still, and one control bit crosses through synchronizers.

## Run it

Simulation (WSL or Linux; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup):

```sh
bash 2.sim/run-sim.sh            # lint, HDMI pin bench, two clock benches; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh # the backup: the same in Verilator
WAVES=1 bash 2.sim/run-sim.sh    # also tb_clock.fst and 2.sim/tb_clock.wavecrux, for WaveCrux
PICS=1 bash 2.sim/run-sim.sh     # also draw the pictures of 0.doc (Python 3, matplotlib)
SEED=7 bash 2.sim/run-sim.sh     # other random register start values and clock phases
```

The clock bench, [`tb_clock.sv`](2.sim/tb_clock.sv), runs the whole design except the PLLs and the HDMI pins, at the real clock rates. It **reads the time off the screen**: three points of each segment, decoded into digits, compared with the RTC. It runs twice:

| Run | Starts at | Must show, in order |
|---|---|---|
| noon | 45295 s + 0.9 s | 12:34:55, 12:34:56; S1: 13:34:56; S2: 13:35:56 |
| midnight | 4320086399 s + 0.9 s (day 50000, past 2^32) | 23:59:59, 00:00:00; S1: 01:00:00; S2: 01:01:00 |

It also checks that every pixel outside the clock is black, every write lands in the blanking, each pass fits in one blanking, and the screen is never more than 19 ms behind the RTC.

**Waves.** `2.sim/tb_clock.wavecrux` opens in [WaveCrux](https://wavecrux.app) (File > Open) on the new second of the noon run, 12:34:56. The reader (`u_reader.state`) holds the new `sec_q`, 45296. `conv_start` starts sec_to_hms: in about 3.6 µs `u_conv.hms` fills with the digits 12 34 56 (read it in hex). `send` flips `req_a`; on the pixel clock `req_b` passes its flops, `new_b` pulses and `hms_b` takes the digits.

<div align="center">
  <img alt="WaveCrux view of the new second of the noon run: sec_q goes from 45295 to 45296, conv_start pulses, step counts 0 to 6, hms becomes 123456 and conv_done rises; then send, req_a and req_b, new_b and hms_b carry the new time to the screen" width="100%" src="0.doc/tb_clock-wavecrux.png">
</div>

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                 # -> impl/pnr/lab_4.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_4.fs     # or the Gowin Programmer
```

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.36.0, Gowin EDA 1.9.12.04, 2026-12-11:

| Check | Result |
|---|---|
| Verilator lint; HDMI pin bench (timing at the pins) | PASS |
| `tb_clock` noon, Verilator: 14 frames, 4 times shown, every pixel checked | PASS |
| `tb_clock` midnight, Verilator: the day rolls over, seconds past 2^32 | PASS |
| `tb_clock` midnight, JanusHDL `--xprop merge` | PASS |
| Writes outside the blanking; screen behind the RTC | 0; under the bench limit of 19 ms |
| eduBOS5 `run-lint.sh`, all phases incl. CDC (`checkrtl`); `run-format.sh --check`; LintCrux | 0 findings; clean; clean |
| Gowin, 1280 x 720 RB2 | timing met: system clock 108 MHz, Fmax 108.7 MHz; pixel clock 60.48 MHz, Fmax 94.3 MHz |
| Gowin resources | 1431 LUT+ALU (7%), 929 registers, 14 BSRAM (13 frame buffer, 1 pieces ROM), 2 PLLs |

The slowest path at 108 MHz is the shared RTC's own 64-bit seconds counter: little room left, but met.

**Status:** simulated; board test pending.

## Try it yourself

1. Blink the colon: lit on even seconds, unlit on odd ones.
2. A 12-hour clock: hours 1 to 12, and AM/PM on the LEDs.
3. Change the colours in `clock_pkg.sv`, or the bar thickness in `make-pieces.py`, and look at `frame.ppm`.
4. Count down: a kitchen timer from 10:00 to 00:00, set with the buttons.
5. **Bold:** replace the divisions by 10 with double dabble: shift the binary number left, and before each shift add 3 to any BCD digit of 5 or more. How many clocks and LUTs, compared to now?

## Go further

- [Double dabble](https://en.wikipedia.org/wiki/Double_dabble): binary to decimal digits with shifts and small adds.
- [Seven-segment display](https://en.wikipedia.org/wiki/Seven-segment_display): where the digit shape comes from.
- [Screen tearing](https://en.wikipedia.org/wiki/Screen_tearing): what you see when a picture changes mid-frame.
- [Clock domain crossing](https://en.wikipedia.org/wiki/Clock_domain_crossing): metastability, synchronizers, handshakes.

## Later

[06.CPU123](../06.CPU123): the same jobs in software.

[Next: 5. Debug and bring-up >](../05.debug-bringup/README.md)<!-- nav -->

-----------
#### End-of-Document
