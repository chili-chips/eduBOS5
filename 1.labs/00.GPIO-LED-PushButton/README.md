[Back to **eduBOS5**](../../README.md) · [Next: GPIO lab 0: tools setup >](LAB_0---IntroToolsSetup/README.md)<!-- nav -->

# GPIO: LEDs and push buttons

Six LEDs and two buttons: the smallest hardware there is, and where every chip designer starts. Four short labs take you from an empty PC to a light show you steer with the buttons.

**What you'll build:** your tool setup, a first blinker read line by line, the classic clock bug and its fix, and then six LEDs that chase, fill up and flash, in patterns you pick and pace with the two buttons (S1, S2) of the Tang Nano 20K. No CPU: counters, shift registers and small state machines do it all.

**Where it lives:** every keyboard, game controller and microwave keypad cleans up the same bouncing contacts, and every chip that reads the outside world needs the synchronizer you build here.

| Lab | Topic |
|---|---|
| [0](LAB_0---IntroToolsSetup/README.md) | tools setup: WSL2, Verilator, WaveCrux, Gowin EDA; a blinker from bench to board |
| [1](LAB_1---My1stCrudeVerilogBlinker/README.md) | a first Verilog blinker, line by line: flops, a strobe, a shift register |
| [2](LAB_2---BlinkerBuster/README.md) | blinker buster: a clock enable, and why a clock made by logic loses |
| [3](LAB_3---PatternsAndButtons/README.md) | LED patterns and buttons: synchronizer, debouncer, edge detector, two FSMs |

All four are simulated, in CI too; the board test is pending.

## How it works (lab 3)

Where the four labs end up:

<div align="center">
  <img alt="Lab 3: PLL, clock divider, two button chains (synchronizer, debouncer, edge detector), pattern and speed FSMs, step counter, shift register, six LEDs" width="100%" src="LAB_3---PatternsAndButtons/0.doc/lab3-blocks.png">
</div>

A press goes through a synchronizer, a debouncer and an edge detector, and comes out as one clean pulse: `button_press`, which later labs reuse. S1's pulse moves the pattern FSM on, S2's the speed FSM. The walk-through, the bench and the results: [lab 3](LAB_3---PatternsAndButtons/README.md).

**Later, with the CPU:** the same LEDs and buttons as eduSOC's `gpio` registers, from C ([07.UART](../07.UART) onward).

[Next: GPIO lab 0: tools setup >](LAB_0---IntroToolsSetup/README.md)<!-- nav -->

-----------
#### End-of-Document
