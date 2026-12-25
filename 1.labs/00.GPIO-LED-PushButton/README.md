[Back to **eduBOS5**](../../README.md) · [Next: GPIO lab 0: tools setup >](LAB_0---IntroToolsSetup/README.md)<!-- nav -->

# GPIO: LEDs and push buttons

Press a button once. Your FPGA may see it ten times. Find out why, then fix it.

**What you'll build:** six LEDs that chase, fill up and flash, in patterns you pick and pace with the two buttons (S1, S2) of the Tang Nano 20K. No CPU: shift registers and small state machines do it all.

**Where it lives:** every keyboard, game controller and microwave keypad cleans up the same bouncing contacts, and every chip that reads the outside world needs the synchronizer you build here.

| Lab | Topic |
|---|---|
| [0](LAB_0---IntroToolsSetup/README.md) | tools setup: WSL2, Verilator, WaveCrux, Gowin EDA; a blinker from bench to board. Simulated; board test pending |
| [1](LAB_1---My1stCrudeVerilogBlinker/README.md) | a first Verilog blinker, line by line: flops, a strobe, a shift register. Simulated; board test pending |
| [2](LAB_2---BlinkerBuster/README.md) | blinker buster: a clock enable, and why a clock made by logic loses. Simulated; board test pending |
| [3](LAB_3---PatternsAndButtons) | LED patterns and buttons: below. Simulated; board test pending |

## How it works (lab 3)

<div align="center">
  <img alt="Lab 3: PLL, clock divider, two button chains (synchronizer, debouncer, edge detector), pattern and speed FSMs, step counter, shift register, six LEDs" width="100%" src="LAB_3---PatternsAndButtons/0.doc/lab3-blocks.png">
</div>

Follow a press from left to right:

- **The clock.** `fpga_pll` makes 108 MHz from the 27 MHz oscillator. It holds the reset until the PLL locks.
- **The clock divider.** It counts to 540 000. Then it gives a one-clock **tick**: every 5 ms.
- **The synchronizer.** The button changes whenever it likes, not on our clock. A flop can go metastable when that happens. So two flops in a row: the second gives the first a whole clock to settle.
- **The debouncer.** A contact bounces for a few ms. [`debounce.sv`](../../2.rtl/1.lib/debounce.sv) looks at the button once per tick. Three "pressed" samples in a row: pressed. One "released" sample: released.
- **The edge detector.** "Pressed now, not a clock ago" is one pulse. Hold the button for a minute: still one press.
- **The FSMs.** S1 moves the pattern FSM on, S2 the speed FSM.
- **The step counter.** It counts ticks. Every 64, 32, 16 or 8 ticks, the LEDs take a step.
- **The shift register.** Six flops, one per LED. Each step makes the next value from the one before.

### The patterns

<div align="center">
  <img alt="The four patterns as rows of six LEDs, step by step, from the simulation" width="100%" src="LAB_3---PatternsAndButtons/0.doc/led-patterns.png">
</div>

| Pattern | The step |
|---|---|
| moving one | rotate: the top bit comes back in at the bottom |
| moving zero | the same rotate, from `111110` |
| thermometer | shift in the top bit, inverted. 1s fill up, then 0s empty it: a Johnson counter, 12 steps |
| Bang | grow by one LED on each side: `001100`, `011110`, `111111`. Then dark. Then again |

A new pattern starts at once, from its first value.

### The two FSMs

<div align="center">
  <img alt="Pattern FSM: ONE, ZERO, THERMO, BANG in a ring, moved by S1. Speed FSM: SLOW, MEDIUM, FAST, TURBO in a ring, moved by S2" width="100%" src="LAB_3---PatternsAndButtons/0.doc/lab3-fsm.png">
</div>

Each is a ring of four states. A press moves it one state on. No press: it stays.

### Bounce, and the fix

The bench presses S1 like a finger: the contact bounces on the way down and on the way up. Here is a press with the debouncer, and one without it:

<div align="center">
  <img alt="One bouncy press of S1: with the debouncer one press pulse, without it one pulse per bounce" width="100%" src="LAB_3---PatternsAndButtons/0.doc/bounce.png">
</div>

With the debouncer: one press. Without it: every bounce is a press, on the way down and on the way up.

Why does it work? A bounce here lasts less than two ticks. It can never give three "pressed" samples in a row. On the board, that covers bounces up to 10 ms: plenty for a push button. The price: the press counts 15 to 20 ms after the contact settles. Nobody notices.

**The real-life concept:** registers that move bits, state machines; the outside world is slow, noisy and asynchronous to your clock.

## Run it

Simulation (WSL or Linux; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup):

```sh
cd LAB_3---PatternsAndButtons
bash 2.sim/run-sim.sh           # lint, then the bench with and without the debouncer
SIMS=verilator bash 2.sim/run-sim.sh # the backup: the same in Verilator
WAVES=1 bash 2.sim/run-sim.sh   # also tb_lab_3.fst of each run, and 2.sim/tb_lab_3.wavecrux
PICS=1 bash 2.sim/run-sim.sh    # also redraw led-patterns.png and bounce.png (matplotlib)
```

The bench (`2.sim/tb_lab_3.sv`) drives the chip's pins only. It presses S1 and S2 with random bounces. It checks every LED change against its own list of each pattern. It also times every step: 64, 32, 16 or 8 ticks, for the speed it expects. The tick is 20 clocks in the bench, not 540 000, so a run takes seconds. `draw-sim.py` draws the pictures above from its traces.

**Waves.** Open `2.sim/tb_lab_3.wavecrux` in [WaveCrux](https://wavecrux.app) (File > Open). It shows one press of S1. The pin `u_s1.btn` bounces; `btn_sync` copies the bounces; `btn_clean` waits for a quiet tick and rises once. Then one `next_pattern` pulse, and `leds` jump to the next pattern. Zoom into the bounces: they last less than a microsecond.

<div align="center">
  <img alt="WaveCrux view of one press of S1, 221 to 235 µs: u_s1.btn bounces, btn_sync copies the bounces, btn_clean rises once; one next_pattern pulse moves the pattern from 0 to 1; tick pulses, and leds change from 010000 to 111110 at the next step" width="100%" src="LAB_3---PatternsAndButtons/0.doc/tb_lab_3-wavecrux.png">
</div>

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd LAB_3---PatternsAndButtons/1.gowin
gw_sh run-gowin.tcl                                   # -> impl/pnr/lab_3.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/lab_3.fs       # or the Gowin Programmer
```

Pins: 27 MHz on 4, S1 on 88, S2 on 87 (high while pressed), LED0..LED5 on 15 to 20 (low lights). All of them are on the board: no wires to add.

<div align="center">
  <img alt="The Tang Nano 20K, top view, USB-C up: lab 3's pins marked. S1 on pin 88 (btn[0], next pattern), S2 on pin 87 (btn[1], next speed), LED0 to LED5 on pins 15, 16, 17, 18, 19, 20 (led_n[0] to led_n[5]); all other pins unused" width="100%" src="LAB_3---PatternsAndButtons/0.doc/tang-nano-20k.lab3-pins.png">
</div>

**No board yet?** [softfpga](https://senolgulgonul.github.io/softfpga) runs a small Verilog design in the browser, on a virtual Tang Nano 9K or iCEBreaker: try a blinker of your own there, with the 9K's pins, before you build for the 20K.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.41.0, Gowin EDA 1.9.12.04:

| Check | Result |
|---|---|
| Verilator lint of `lab_3` | clean |
| bench, debouncer in: 4 S1 and 4 S2 presses (one held long), 83 steps, 52 step times | ✅ one change per press; seeds 1 to 12 |
| bench, debouncer out: 5 S1 presses | ✅ the pattern moved 49 times |
| the same two runs in JanusHDL `--strict --xprop merge` | ✅ |
| eduBOS5 `run-lint.sh` (all phases); `run-format.sh --check`; LintCrux | 0 findings; clean; clean |
| Gowin, GW2AR-18 | timing met: 108 MHz, Fmax 261 MHz; 92 LUT, 61 FF (8 of them in the I/O blocks), 1 PLL |

Not yet tried on the board.

## Try it yourself

1. Make the moving one bounce back at the ends instead of wrapping around.
2. Count presses on the LEDs in binary. Then take the debouncer out (`DEBOUNCE` in `lab_3.sv`): how far off is the count?
3. Invent your own pattern and give it a slot in the FSM. Teach the bench its list, too.
4. Bold: a reaction game. Light an LED at a random moment, time how fast the player presses, show the time in binary.

**Later, with the CPU:** the same LEDs and buttons as eduSOC's `gpio` registers, from C ([07.UART](../07.UART) onward).

## Go further

- [Contact bounce](https://en.wikipedia.org/wiki/Switch#Contact_bounce), and the [Ultimate Guide to Switch Debounce](https://eejournal.com/article/ultimate-guide-to-switch-debounce-part-1) (EEJournal), with scope pictures of real bounces.
- [Metastability](https://en.wikipedia.org/wiki/Metastability_(electronics)): why the synchronizer has two flops, not one.
- [Shift register](https://en.wikipedia.org/wiki/Shift_register), and its twisted cousin, the [Johnson counter](https://en.wikipedia.org/wiki/Johnson_counter).

[Next: GPIO lab 0: tools setup >](LAB_0---IntroToolsSetup/README.md)<!-- nav -->

-----------
#### End-of-Document
