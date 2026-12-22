[< Prev: GPIO lab 0: tools setup](../LAB_0---IntroToolsSetup/README.md) · [Back to **GPIO**](../README.md) · [Next: GPIO lab 2: blinker buster >](../LAB_2---BlinkerBuster/README.md)<!-- nav -->

# GPIO lab 1: my first crude Verilog blinker

The "hello world" of hardware: a counter and a blinking LED. Thirty lines of SystemVerilog, and each line is a piece of hardware. This lab reads them one by one.

**What you'll build:** lab 0's blinker, now understood: six LEDs that toggle, or fill up like a thermometer while S2 is held.

**Where it lives:** a counter and a strobe pace almost everything in a chip: a UART's bits, a screen's lines, a timer's ticks.

<div align="center">
  <img alt="Block diagram of the blinker on the Tang Nano 20K. The 27 MHz oscillator on pin 4 clocks everything. S1 on pin 88 goes to a reset synchronizer that sets at once and ends 2 clocks later: srst. S2 on pin 87 goes through mode_sync, 2 flops. srst resets cnt, 23 bits, plus 1 a clock, 4 bits in the bench. When cnt is all ones, strobe gives a step every 0.31 s. leds, 6 flops: with S2 let go they toggle, with S2 held they shift in the inverted top bit, a thermometer. LED flops, where 0 lights, drive pins 15 to 20, LED0 to LED5" width="100%" src="0.doc/lab1-blocks.png">
</div>

## How it works

All in [`lab_1.sv`](1.gowin/src/lab_1.sv).

### The module: the chip's pins

```systemverilog
module lab_1 #(
    parameter int CNT_BITS = 23  // a step every 2**CNT_BITS clocks
) (
    input  logic       clk_27,    // 27 MHz oscillator
    input  logic       rst_btn,   // S1: 1 while pressed. Reset
    input  logic       mode_btn,  // S2: 1 while pressed. THERMOMETER
    output logic [5:0] led_n      // LED0..LED5: 0 lights
);
```

A module is a box of hardware: inputs on the left, outputs on the right. This one is the whole chip, so its ports are pins; [`pinout.cst`](1.gowin/constraints/pinout.cst) says which. A **parameter** is a number fixed when the hardware is built: 23 on the board, 4 in the bench.

### Flip-flops: `always_ff` and `<=`

```systemverilog
always_ff @(negedge srst_n or posedge clk_27) begin : _blink
  if (srst_n == 1'b0) begin
    cnt    <= '0;
    strobe <= 1'b0;
    leds   <= '0;
  end
  else begin
    cnt    <= cnt + 1'b1;
    strobe <= &cnt[CNT_BITS-1:1] & ~cnt[0];  // the strobe, below
    if (strobe == 1'b1) begin
      if (mode_sync[1] == 1'b0) leds <= ~leds;                   // TOGGLE
      else                      leds <= {leds[4:0], ~leds[5]};  // THERMOMETER
    end
  end
end : _blink
```

- `always_ff @(negedge srst_n or posedge clk_27)`: flip-flops that take a new value at each rising clock edge, and their reset value at once when `srst_n` falls.
- `<=` is the **non-blocking** assignment: every flop takes its new value at the same instant, from the old values. That is what flops do. (`=`, blocking, is for `always_comb`, plain logic.)
- `'0` is all zeros, at whatever width the signal has.
- `cnt + 1'b1`: SystemVerilog sizes a sum to its widest operand and the signal it goes to: 23 bits here. The carry out of the top bit is lost, so the counter wraps from all ones to 0. No cast needed.

### The strobe

```systemverilog
strobe <= &cnt[CNT_BITS-1:1] & ~cnt[0];  // cnt is 1...10: all 1s next clock
```

`&` ANDs all bits together. The strobe is a flop, so it sees `cnt` one clock early: at `1...10`. A clock later `cnt` is all 1s, and the strobe is 1. That is one clock in every 2<sup>23</sup>, 0.31 s at 27 MHz. Why a flop, not `assign strobe = &cnt`? A flop gives a clean signal, and no AND gate sits in front of every LED flop. The LEDs stay on the 27 MHz clock; the strobe only says *when*. That is a **clock enable**, the right way to slow things down ([lab 2](../LAB_2---BlinkerBuster/README.md) shows the wrong one).

### The thermometer: a shift register

`{leds[4:0], ~leds[5]}` moves each bit up one place, and puts the top bit, inverted, in at the bottom: `000000`, `000001`, `000011`, ... `111111`, `111110`, ... `000000`. Twelve steps a round: a Johnson counter.

### Reset and the buttons

The buttons change whenever they like, not on our clock. A flop that samples a changing input can go **metastable**: neither 0 nor 1 for a while. So S2 passes two flops (`mode_sync`) before the logic sees it. S1 sets the reset at once (`posedge rst_btn`), and the reset ends two clocks after S1 is let go, on the clock.

Every lab uses one reset style: `srst_n`, active low, taken asynchronously by every flop (`negedge srst_n`). Why: the reset works with no clock running, as at power-up or with the PLL not locked yet. Its release comes from a synchronizer, two flops on the clock, so every flop leaves the reset on the same edge.

Without a reset, a flop starts at whatever value: Verilator starts it at random, JanusHDL at X. Gowin loads every flop with its reset value when the FPGA is configured, so the reset also runs at power-up.

## Run it

Simulation (WSL; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup):

```sh
bash 2.sim/run-sim.sh            # lint, then the bench: PASS or FAIL
WAVES=1 bash 2.sim/run-sim.sh    # also 2.sim/tb_lab_1.fst, for its WaveCrux session 2.sim/tb_lab_1.wavecrux
SIMS=verilator bash 2.sim/run-sim.sh # the backup: the same in Verilator
```

**WaveCrux:** open `2.sim/tb_lab_1.wavecrux` (*File > Open*) after a `WAVES=1` run: the clock, S1, S2, the reset, the counter, the strobe and the LEDs: toggles first, then the thermometer while S2 is held.

<div align="center">
  <img alt="WaveCrux view of the bench, 0 to 12 µs: clk_27; a short press of rst_btn (S1) and the reset srst; cnt counting; a strobe pulse every 16 clocks; leds move one step on each pulse, and from about 3.5 µs, while mode_btn (S2) is held, they fill as a thermometer; led_n is leds inverted" width="100%" src="0.doc/tb_lab_1-wavecrux.png">
</div>

The bench, [`tb_lab_1.sv`](2.sim/tb_lab_1.sv), is SystemVerilog too. It makes the 27 MHz clock (`forever #18.518ns clk_27 = ~clk_27`), presses S1 and S2 like a finger, and checks every LED step: its value, and that it comes 16 clocks after the one before (`CNT_BITS = 4`). It ends with `PASS`, or names the errors and exits 1.

Board: as in [lab 0](../LAB_0---IntroToolsSetup/README.md#step-3-build-windows), with `lab_1.gprj` (`gw_sh run-gowin.tcl`, then `openFPGALoader -b tangnano20k impl/pnr/lab_1.fs` or the Gowin Programmer).

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.41.0, Gowin EDA 1.9.12.04:

| Check | Result |
|---|---|
| Verilator lint of `lab_1` | clean |
| `tb_lab_1`, Verilator and JanusHDL `--strict --xprop merge`; seeds 1 to 6 | ✅ |
| eduBOS5 `run-lint.sh`, all phases; `run-format.sh --check`; LintCrux | 0 findings (S1 waived in `iob`, as lab 0); clean; clean |
| Gowin, timing | met: 27 MHz, Fmax 305.9 MHz |
| Gowin, resources | 44 logic, 40 registers (7 in the I/O blocks) |

**Status:** simulated; board test pending.

## Try it yourself

1. What happens when you press S1? Why do all LEDs go dark, and with which pattern do they start again?
2. Hold S2, then let it go before the thermometer completes a round. What do the LEDs do next? Check your answer in WaveCrux.
3. Make the counter 25 bits, then 21. How fast is a step now? Where can your eye no longer see the blinking?
4. **Bold:** make S2 reverse the thermometer instead (empty from the top). Change the bench's expected step too, and make it pass.

## Go further

- [Flip-flop](https://en.wikipedia.org/wiki/Flip-flop_(electronics)): the one-bit memory behind every `always_ff`.
- [Johnson counter](https://en.wikipedia.org/wiki/Ring_counter#Johnson_counter): the thermometer's real name.
- [Metastability](https://en.wikipedia.org/wiki/Metastability_(electronics)): why buttons pass two flops.

[Next: GPIO lab 2: blinker buster >](../LAB_2---BlinkerBuster/README.md)<!-- nav -->

-----------
#### End-of-Document
