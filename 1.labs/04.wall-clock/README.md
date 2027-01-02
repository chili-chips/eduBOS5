[< Prev: 3. Fake frame buffer](../03.fake-frame-buffer/README.md) · [Back to **eduBOS5**](../../README.md) · [Next: 5. Debug and bring-up >](../05.debug-bringup/README.md)<!-- nav -->

# Wall clock

Your RTC counts seconds in binary. Nobody reads binary on a wall. Let's turn 45296 into 12:34:56, in digits a hand tall.

**What you'll build:** a big clock on the HDMI screen: HH:MM:SS in seven-segment digits, made of [mega-characters](../03.fake-frame-buffer/README.md). The time comes from the [RTC](../01.poor-student-RTC/README.md). S1 adds an hour, S2 a minute. Still no CPU: two hardware state machines do it all.

Two parts. **Part 1** builds the clock and finds its slowest paths in the timing reports. **Part 2** cuts the lab's own slowest with a pipeline stage, fixes everything the extra clock shifted, and meets the next slowest path: the main lesson of timing closure.

<div align="center">
  <img alt="The bench's picture of the screen: 12:34:56 in large orange seven-segment digits on black; the segments that are off show in a very dim brown" width="80%" src="0.doc/sim-frame.png">
</div>

**Where it lives:** a digital watch, a microwave and a car dashboard all turn a binary count into decimal digits. Seven-segment digits sit on alarm clocks, fuel pumps and lift panels. And game consoles change the score between two frames, so you never see half a number. Every chip that ships has closed timing: its slowest path fits its clock.

## Part 1: the clock, and its slowest path

### How it works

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

The shared blocks are used, not copied: the HDMI core of [02.HDMI123](../../2.rtl/1.lib/video/hdmi), the frame buffer of [03.fake-frame-buffer](../03.fake-frame-buffer/0.ffb-core), `button_press` of [GPIO lab 3](../00.GPIO-LED-PushButton/LAB_3---PatternsAndButtons/README.md), and `rtc`, `debounce`, `fpga_pll` of [2.rtl](../../2.rtl/README.md). The six LEDs show the seconds in binary.

### Two state machines

<div align="center">
  <img alt="The two FSMs. clock_reader: S_LOAD, S_WAIT, S_READ, S_READ_SEC, S_CHECK, then S_SET on a press, or S_CONV and S_SEND on a new second, back to S_WAIT. clock_painter: S_CHARS_W, S_CHARS, S_CLEAR_W, S_CLEAR, then S_IDLE and S_DRAW in a loop" width="100%" src="0.doc/wall-clock-fsms.png">
</div>

**The reader** wakes every millisecond (part 2 adds a state, `S_CALC`, before `S_CHECK`). It reads `nsec` first. That read makes the RTC copy its seconds in the same clock, so the seconds it reads next belong to the same moment. Read the seconds first, and they could change between the two reads: a torn time. [Lab 1](../01.poor-student-RTC/README.md) shows why.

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

### Find the critical path

At 108 MHz a signal has 9.26 ns to get from one flop, through gates and wires, to the next. The slowest such path sets the clock: the **critical path**. Both tool flows report it.

**Gowin EDA:** `gw_sh run-gowin.tcl`, then open `1.gowin/impl/pnr/lab_4.tr`.

| Look for | Part 1 shows |
|---|---|
| Max Frequency Summary | `clk_108`: Fmax 110.383 MHz against 108: met, 2 % to spare |
| Setup Paths Table | the worst paths, the least slack first. 1st: the RTC's seconds + 1 (`u_rtc/sec_inc_0` to `sec_inc_56`), slack 0.200 ns. 6th: the reader's `S_CHECK` (`u_reader/sec_q_2` to `set_sec_54`), 0.461 ns |
| A path's report | **From**, **To**: the two flops. A line a step: `tC2Q` the flop, `tINS` a cell, `tNET` a wire. Path Statistics: logic and routing |

The lab's SDC also asks for the reader's own 10 worst paths (`report_timing -mod_ins {u_reader}`, in [`timing.sdc`](1.gowin/constraints/timing.sdc)). The reader's worst, read off the report:

| | |
|---|---|
| From, to | `sec_q` bit 2, `set_sec` bit 54 |
| On the way | `sec_q` + 60 or + 3600: the carry up to bit 54, in 8 LUTs (Gowin built this add without the carry chain); then the choice: the hour press or the minute one? |
| Logic, routing | 3.63 ns, 4.91 ns: on an FPGA the wires cost more than the gates |
| Slack | + 0.46 ns: met, by 5 % |

**nextpnr (Apicula):** `bash 3.apicula/run-apicula.sh`, then `3.apicula/build/nextpnr.log`, below "Routing complete":

- `Max frequency for clock 'clk'`: 71 to 82 MHz by seed, FAIL at 108.
- `Critical path report for clock 'clk'`: a line a step (clk-to-q, logic, routing, setup), each with its source line, "Defined in".

Trust the "Defined in" lines, not the names: Yosys names a net after whatever it met first (`u_s2.btn_DFFC_D_Q_...` looks like the S2 button, and is not). This path is the RTC's nanosecond step, [`rtc.sv`](../../2.rtl/1.lib/rtc.sv) lines 52 to 55: `frac` + 28, its carry, then `nsec` + 9 + that carry, two adders in series. It starts at the reset flop (`fpga_pll.sv`) and goes through an RTC flop's asynchronous clear to its output. That step happens only as reset starts. Gowin EDA checks it apart (recovery, removal); nextpnr times it as data: about 3.4 ns of the 12.3 ns. Tie the reset to 1 (an experiment), and nextpnr's worst is 9.1 to 10.1 ns: the RTC's `nsec` or `sec_to_hms`'s subtractor.

💡 Neither flow puts the reader first. In Gowin EDA it is the 6th path, 0.46 ns from failing: the slowest path of this lab's own logic. Part 2 cuts it.

## Part 2: a pipeline stage, and what it shifts

`S_CHECK` does a lot in one clock: two 64-bit adds, a 64-bit compare, a three-way choice, the next state. Split it: compute in one clock, into flops, and choose in the next. That is a **pipeline stage**.

```systemverilog
S_CALC:  sum_hour <= sec_q + 3600;   sum_min <= sec_q + 60;   // flops
         is_new   <= ~shown_ok | (sec_q != shown);
S_CHECK: if (hour_pend) set_sec <= sum_hour; ...              // only choose
```

`PIPE_CHECK = 1` on [`clock_reader`](1.gowin/src/clock_reader.sv) (and `top`) turns it on; 0 is part 1, unchanged. Both parts build from the same sources.

### Everything the extra clock moved

The stage shortens the path. But whatever was timed to that clock now comes one clock later. Find each one, account for it, fix it.

<div align="center">
  <img alt="Two rows of clock slots. Part 1: S_READ, S_READ_SEC, S_CHECK (add, compare, choose; red), S_SET: a press costs 4 clocks, 37 ns. Part 2: S_READ, S_READ_SEC (nsec + 9), S_CALC (add, compare), S_CHECK (choose), S_SET: 5 clocks, less the 9 ns added, still 37 ns. Below, four notes: a new state; the load a clock later; the press flags read and cleared in one clock; nothing to fix for conv_start, shown and the poll" width="100%" src="0.doc/lab4-shift.png">
</div>

| What | Part 1 | Part 2 | Fix |
|---|---|---|---|
| The states | `S_READ_SEC`, `S_CHECK` | `S_CALC` between them | a new state; 9 states need 4 bits |
| The load's `nsec` | the read's: a press costs 4 clocks | the load comes 5 clocks after the read | `nsec` + 9 ns, one RTC clock; past 1 s, wrap it and add 3601 or 61 s. A press costs 4 clocks again |
| The press flags | read and cleared in `S_CHECK` | the same | none, as long as the read and the clear stay in one clock |
| The compare `sec_q != shown` | in `S_CHECK` | in `S_CALC` | none: `shown` changes only in `S_CHECK` |
| `conv_start`, `conv_sec` | `S_CHECK`, `sec_q` | one clock later | none: `sec_q` holds until the next read |
| The poll | every 1 ms | the loop is a clock longer | none: the tick runs on its own, the loop takes under 1,000 of its 108,000 clocks |

### The bench catches each shift

[`tb_clock.sv`](2.sim/tb_clock.sv) now:

- presses at exact clocks after a read: S1 in the 3rd clock (part 2: `S_CALC`, the new one), S2 in the 4th (`S_CHECK`);
- checks every load: the RTC moves by + 1 hour or + 1 minute, less the 4 clocks of the press (36 to 40 ns);
- counts the loads: one a press, no more.

Two bugs of part 2 are planted in the reader (`SHIFT_BUG`), to show they are caught:

<img src="../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail, as it must.

| `SHIFT_BUG` | The bug | The bench |
|---|---|---|
| 1 | the load's `nsec` not corrected | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> "a press lost 46 ns, want 36 to 40" |
| 2 | the flags read in `S_CALC`, still cleared in `S_CHECK` | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> the S1 press lands in `S_CALC`'s clock and is lost, "+ 1 hour never shown" |

### Did it help? The critical path moves

<div align="center">
  <img alt="Bars against a red line at 9.26 ns, Gowin EDA. Part 1: clock_reader S_CHECK, sec_q + 3600 or + 60 and the choice into set_sec, 8.76 ns, slack 0.46; rtc seconds + 1, 9.02 ns, slack 0.20, the worst. Part 2: clock_reader S_READ_SEC, the nsec fix, 7.18 ns, slack 2.05; set_sec + 1 into the RTC's load, 8.59 ns, slack 0.64, now the worst. Each bar split into logic and routing" width="100%" src="0.doc/lab4-critical-path.png">
</div>

| | Part 1 | Part 2 |
|---|---|---|
| Gowin EDA: Fmax | 110.4 MHz ✅ | 116.0 MHz ✅ |
| its worst path | RTC seconds + 1, 9.02 ns, + 0.20 ns | `set_sec` + 1, the RTC's load, 8.59 ns, + 0.64 ns |
| the reader's worst | `S_CHECK`: the add and the choice, 8.76 ns, + 0.46 ns | `nsec` + 9 (the fix), 7.18 ns, + 2.05 ns |
| LUT+ALU, registers | 1416, 927 | 1610, 1089 |
| Apicula (nextpnr): Fmax, seeds 1 to 4 | 71 to 82 MHz ❌ | 79 to 82 MHz ❌ |
| its worst path | reset, then the RTC's `nsec` | the same |

- The reader: its add and choice leave `S_CHECK`. Its slowest is now the fix itself, `nsec` + 9 and its wrap: 2 ns to spare.
- The next path shows up. On a press the RTC loads `set_sec` + 1 into its `sec_inc`: a 64-bit add from a reader flop to an RTC flop. It was in part 1 too, just not in the top 25. Now it sets the chip's Fmax: 116.0 MHz.
- The RTC's seconds + 1, part 1's worst, is now under 7.4 ns: the same logic, placed elsewhere. The placer moves a path by a nanosecond or two, so read the MHz with care. The stage's real win is the reader's margin.
- nextpnr: no change. Its worst path is in the RTC, which the stage does not touch.
- The price: 162 flops, 194 LUTs and ALUs, and a clock of latency.

💡 Measure first: a stage helps only the path it cuts, and then the next one is the worst. Here it is the RTC's load, `set_sec` + 1, in a lab 1 block that eduSOC shares: not in this lab.

## The real-life concept

- **An FSM drives a datapath.** The reader and the painter do what a small CPU would do in software, as fixed hardware.
- **Binary to decimal** costs real logic. Pick the method by what you have spare: here, time, so one subtractor.
- **Update in the blanking**, or keep two buffers: the two classic answers to tearing.
- **A clock domain crossing** by handshake: the bus is held still, and one control bit crosses through synchronizers.
- **Timing closure:** the slowest path sets the clock. Find it in the report, cut it with a register, then fix all that the extra clock shifted. A CPU pipeline is this, many times over.

## Run it

Simulation (WSL or Linux; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup):

```sh
bash 2.sim/run-sim.sh            # lint, HDMI pin bench, the clock bench of both parts; output in 2.sim/output
PARTS=2 bash 2.sim/run-sim.sh    # part 2 only (PARTS=1: part 1)
BUGS=1 bash 2.sim/run-sim.sh     # also the two planted bugs of part 2: each must FAIL
SIMS=verilator bash 2.sim/run-sim.sh # the backup: the same in Verilator
WAVES=1 bash 2.sim/run-sim.sh    # also tb_clock.fst and 2.sim/tb_clock.wavecrux, for WaveCrux
PICS=1 bash 2.sim/run-sim.sh     # also draw the pictures of 0.doc (Python 3, matplotlib)
SEED=7 bash 2.sim/run-sim.sh     # other random register start values and clock phases
```

The clock bench, [`tb_clock.sv`](2.sim/tb_clock.sv), runs the whole design except the PLLs and the HDMI pins, at the real clock rates. It **reads the time off the screen**: three points of each segment, decoded into digits, compared with the RTC. It runs twice, for each part:

| Run | Starts at | Must show, in order |
|---|---|---|
| noon | 45295 s + 0.9 s | 12:34:55, 12:34:56; S1: 13:34:56; S2: 13:35:56 |
| midnight | 4320086399 s + 0.9 s (day 50000, past 2^32) | 23:59:59, 00:00:00; S1: 01:00:00; S2: 01:01:00 |

It also checks that every pixel outside the clock is black, every write lands in the blanking, each pass fits in one blanking, the screen is never more than 19 ms behind the RTC, and each press costs the clock 4 clocks.

**Waves.** `2.sim/tb_clock.wavecrux` opens in [WaveCrux](https://wavecrux.app) (File > Open) on the new second of the noon run, 12:34:56. The reader (`u_reader.state`) holds the new `sec_q`, 45296. `conv_start` starts sec_to_hms: in about 3.6 µs `u_conv.hms` fills with the digits 12 34 56 (read it in hex). `send` flips `req_a`; on the pixel clock `req_b` passes its flops, `new_b` pulses and `hms_b` takes the digits.

<div align="center">
  <img alt="WaveCrux view of the new second of the noon run: sec_q goes from 45295 to 45296, conv_start pulses, step counts 0 to 6, hms becomes 123456 and conv_done rises; then send, req_a and req_b, new_b and hms_b carry the new time to the screen" width="100%" src="0.doc/tb_clock-wavecrux.png">
</div>

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                 # part 1 -> impl/pnr/lab_4.fs; fails if timing is missed
gw_sh run-gowin.tcl 2                               # part 2 -> impl/lab_4_part2/impl/pnr/lab_4_part2.fs
openFPGALoader -b tangnano20k impl/pnr/lab_4.fs     # or the Gowin Programmer
```

Gowin EDA cannot set a parameter of the top, so for part 2 the script builds a copy of `top.sv` with `PIPE_CHECK = 1`. Open tools: `bash 3.apicula/run-apicula.sh` (part 1) or `bash 3.apicula/run-apicula.sh 2` (part 2, in `3.apicula/build/part2`).

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, Gowin EDA 1.9.12.04, OSS CAD Suite 2026-12-09:

| Check | Part 1 | Part 2 |
|---|---|---|
| Verilator lint; HDMI pin bench (timing at the pins) | ✅ | ✅ |
| `tb_clock` noon and midnight, JanusHDL `--xprop merge` and Verilator: 4 times shown, every pixel checked, the day rolls over past 2^32 s | ✅ | ✅ |
| A press costs the clock | 37, 38 ns ✅ | 37, 38 ns ✅ |
| `SHIFT_BUG` 1, 2 | | <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> <img src="../../0.doc/images/caught.svg" height="16" alt="caught"> |
| Writes outside the blanking; screen behind the RTC | 0; under 19 ms | 0; under 19 ms |
| eduBOS5 `run-lint.sh`, all phases incl. CDC (`checkrtl`); `run-format.sh --check`; LintCrux | 0 findings; clean; clean | 0 findings |
| Gowin, 1280 x 720 RB2: system clock 108 MHz | Fmax 110.4 MHz ✅ | Fmax 116.0 MHz ✅ |
| Gowin: pixel clock 60.48 MHz | Fmax 102.4 MHz ✅ | Fmax 102.5 MHz ✅ |
| Gowin resources | 1416 LUT+ALU (7%), 927 registers | 1610 LUT+ALU (8%), 1089 registers |
| Apicula, seeds 1 to 4: system clock | 71 to 82 MHz ❌ | 79 to 82 MHz ❌ |

Both: 11 BSRAM (10 frame buffer, 1 pieces ROM), 2 PLLs. The slowest path at 108 MHz in Gowin EDA: the shared RTC's 64-bit seconds counter (part 1), the RTC's load of `set_sec` + 1 (part 2); in nextpnr, the RTC's nanosecond step ([Find the critical path](#find-the-critical-path), [Did it help?](#did-it-help-the-critical-path-moves)).

**Status:** simulated; board test pending.

## Try it yourself

1. Blink the colon: lit on even seconds, unlit on odd ones.
2. A 12-hour clock: hours 1 to 12, and AM/PM on the LEDs.
3. Change the colours in `clock_pkg.sv`, or the bar thickness in `make-pieces.py`, and look at `frame.ppm`.
4. Count down: a kitchen timer from 10:00 to 00:00, set with the buttons.
5. **Bold:** replace the divisions by 10 with double dabble: shift the binary number left, and before each shift add 3 to any BCD digit of 5 or more. How many clocks and LUTs, compared to now?
6. **Timing:** plant your own shift bug: clear the press flags in `S_CALC`. Does the bench catch it? Which check, and why?
7. **Timing:** a stage with no extra clock. Add 3600 and 60 in `S_READ_SEC`, straight to the RTC's latched seconds (`from_rtc`), next to `sec_q`. No new state: what is left to shift? Where does the path start now, and what is its slack?
8. **Timing, bold:** cut the RTC's nanosecond step, nextpnr's worst: keep `frac_carry` of the next clock in a flop, so `nsec` + 9 + carry is one adder. What does the flop shift, and what does [lab 1](../01.poor-student-RTC/README.md)'s bench say?

## Go further

- [Double dabble](https://en.wikipedia.org/wiki/Double_dabble): binary to decimal digits with shifts and small adds.
- [Seven-segment display](https://en.wikipedia.org/wiki/Seven-segment_display): where the digit shape comes from.
- [Screen tearing](https://en.wikipedia.org/wiki/Screen_tearing): what you see when a picture changes mid-frame.
- [Clock domain crossing](https://en.wikipedia.org/wiki/Clock_domain_crossing): metastability, synchronizers, handshakes.
- [Static timing analysis](https://en.wikipedia.org/wiki/Static_timing_analysis): how the tools find the slowest path, without a simulation.
- [Retiming](https://en.wikipedia.org/wiki/Retiming): moving registers across logic, the stage of exercise 7 done by a tool.

## Later

[06.CPU123](../06.CPU123): the same jobs in software.

[Next: 5. Debug and bring-up >](../05.debug-bringup/README.md)<!-- nav -->

-----------
#### End-of-Document
