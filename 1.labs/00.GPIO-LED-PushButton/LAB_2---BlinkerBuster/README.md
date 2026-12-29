[< Prev: GPIO lab 1: my first crude Verilog blinker](../LAB_1---My1stCrudeVerilogBlinker/README.md) · [Back to **GPIO**](../README.md) · [Next: GPIO lab 3: LED patterns and buttons >](../LAB_3---PatternsAndButtons/README.md)<!-- nav -->

# GPIO lab 2: blinker buster

Lab 1 slowed the LEDs down with a strobe. There is a quicker hack: use a slow counter bit as the clock. It works on the bench. It is also the classic beginner's bug. This lab builds both, and shows why the hack loses.

**What you'll build:** lab 1's blinker, paced by the counter's top bit: once with an edge detector (a clock enable), once with the top bit as a clock.

**Where it lives:** every real design slows things down with clock enables, never with clocks made by logic. Timing tools, clock networks and CDC checkers all assume it.

<div align="center">
  <img alt="Block diagram of lab 2. As in lab 1: the 27 MHz oscillator on pin 4, S1 on pin 88 to the reset synchronizer, srst_n to every flop, S2 on pin 87 to mode_sync, 2 flops. cnt is of type cnt_t, CNT_WIDTH = 23 bits; its top bit cnt[22] goes two ways. With CLK_FROM_CNT = 0, as built, a clock enable: an edge detector turns the top bit's rise into a one-clock step, and leds run on clk_27, toggle or shift. With CLK_FROM_CNT = 1, crude, a clock from logic: leds run on cnt[22] as a clock: late, skewed, a second clock domain. Both feed the LED flops on clk_27, where 0 lights, pins 15 to 20. Gowin warns for the crude way: WARN TA1132, cnt[22] was determined to be a clock but was not created" width="100%" src="0.doc/lab2-blocks.png">
</div>

## How it works

All in [`lab_2.sv`](1.gowin/src/lab_2.sv); the parameter `CLK_FROM_CNT` picks the way.

### Strobes: once, not twice

Lab 1's strobe is 1 for exactly one clock: while `cnt` is all 1s. Check only the top 22 bits, `&cnt[22:1]`, and it is 1 for two clocks in a row: the step happens twice. A strobe must be true for one clock per event.

### The top bit, the right way: an edge detector

The top bit of a 23-bit counter is low for 2<sup>22</sup> clocks, then high for 2<sup>22</sup>. It rises once every 2<sup>23</sup> clocks. To act once per rise:

```systemverilog
assign step = cnt[CNT_WIDTH-1] & ~top_q;  // high now, low a clock ago
always_ff @(posedge clk_27) top_q <= cnt[CNT_WIDTH-1];
```

`step` is one clock long, and the LEDs still run on `clk_27`: a **clock enable**.

### The top bit, the crude way: a clock from logic

```systemverilog
always_ff @(negedge srst_n or posedge cnt[CNT_WIDTH-1]) ...
```

Shorter, and the bench passes. On the chip, it costs:

- **Late and skewed.** `cnt[22]` is a flop output on general routing, not the clock network: it reaches each LED flop at a different time.
- **Unchecked.** Gowin finds a clock it was not told about: `WARN (TA1132) : 'cnt[22]' was determined to be a clock but was not created`. Nothing in that domain is timed.
- **A second clock domain.** The LEDs now cross from `cnt[22]` back to `clk_27`; S2 crosses the other way. Each crossing is a chance for metastability.

At 0.3 s per step, the board blinks fine either way. In a real design, the same hack fails at random, on some boards, at some temperatures.

### Your own type

```systemverilog
typedef logic [CNT_WIDTH-1:0] cnt_t;
cnt_t cnt;
cnt <= cnt + cnt_t'(1);
```

`cnt_t'(1)` makes a 1 of the counter's width, whatever `CNT_WIDTH` is. Change the width in one place; the rest follows.

## Run it

Simulation (WSL; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup):

```sh
bash 2.sim/run-sim.sh            # lint, then the bench, both ways: PASS or FAIL
WAVES=1 bash 2.sim/run-sim.sh    # also 2.sim/tb_lab_2.fst, for its WaveCrux session 2.sim/tb_lab_2.wavecrux
SIMS=verilator bash 2.sim/run-sim.sh # the backup: the same in Verilator
```

**WaveCrux:** open `2.sim/tb_lab_2.wavecrux` (*File > Open*) after a `WAVES=1` run: the clock enable (`CLK_FROM_CNT = 0`): the counter, the one-clock `step` at each rise of its top bit, and the LEDs.

<div align="center">
  <img alt="WaveCrux view of the bench, 0 to 12 µs: clk_27; a short press of rst_btn (S1) and the reset srst; cnt counting; a step pulse every 16 clocks; leds move one step on each pulse, and from about 3.5 µs, while mode_btn (S2) is held, they fill as a thermometer; led_n is leds inverted" width="100%" src="0.doc/tb_lab_2-wavecrux.png">
</div>

The bench, [`tb_lab_2.sv`](2.sim/tb_lab_2.sv), is lab 1's: the same steps, 16 clocks apart (`CNT_WIDTH = 4`). `run-sim.sh` runs it with `CLK_FROM_CNT` = 1, then 0. Both pass: a simulator has no wires and no skew. The difference shows only in the chip.

Board: as in [lab 0](../LAB_0---IntroToolsSetup/README.md#step-3-build-windows), with `lab_2.gprj`.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.41.0, Gowin EDA 1.9.12.04:

| Check | Result |
|---|---|
| Verilator lint of `lab_2` (`CLK_FROM_CNT = 0`) | clean |
| `tb_lab_2`, both ways, Verilator and JanusHDL `--strict --xprop merge`; seeds 1 to 6 | ✅ |
| eduBOS5 `run-lint.sh`, all phases; `run-format.sh --check`; LintCrux | 0 findings (S1 waived in `iob`, as lab 0); clean; clean |
| Gowin, `CLK_FROM_CNT = 0` | timing met: 27 MHz, Fmax 305.3 MHz; 37 logic, 40 registers (7 in the I/O blocks) |
| Gowin, `CLK_FROM_CNT = 1` | built, with `WARN (TA1132) 'cnt[22]' was determined to be a clock but was not created`: the LED flops go untimed |

**Status:** simulated; board test pending.

## Try it yourself

1. Set `CLK_FROM_CNT` to 1 and build. Find the TA1132 warning, and look for `cnt[22]` in the timing report. Is anything on it timed?
2. Change lab 1's strobe to `strobe <= &cnt[CNT_BITS-1:1];`. What does the bench say? Why?
3. Make the LEDs step on the top bit's **fall** instead of its rise.
4. **Bold:** in `CLK_FROM_CNT = 1`, add a `create_generated_clock` for `cnt[22]` to `timing.sdc` (divide by 2<sup>23</sup>). Does the warning go? Is the design right now?

## Go further

- [Clock gating](https://en.wikipedia.org/wiki/Clock_gating) and why FPGAs prefer clock enables.
- [Clock domain crossing](https://en.wikipedia.org/wiki/Clock_domain_crossing): what the crude way buys you.
- [Shift register](https://en.wikipedia.org/wiki/Shift_register): the thermometer, again.

[Next: GPIO lab 3: LED patterns and buttons >](../LAB_3---PatternsAndButtons/README.md)<!-- nav -->

-----------
#### End-of-Document
