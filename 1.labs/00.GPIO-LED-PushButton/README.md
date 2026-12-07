[Back to **eduBOS5**](../../README.md)

# GPIO: LEDs and push buttons (planned)

The first lab: light the LEDs, read the buttons. The Tang Nano 20K has six LEDs and two buttons (S1, S2). No CPU: shift registers and small state machines do it all.

| Lab | Topic |
|---|---|
| [0](LAB_0---IntroToolsSetup) | tools setup: Gowin EDA, Verilator, Docker |
| [1](LAB_1---My1stCrudeVerilogBlinker) | a first Verilog blinker |
| [2](LAB_2---BlinkerBuster) | blinker buster |
| 3 (planned) | LED patterns and buttons: below |

**Hardware of lab 3:** LED patterns from shift registers, picked and paced by the buttons:

| Pattern | How |
|---|---|
| moving one | one lit LED walks along: a rotating shift register holding a single 1 |
| moving zero | one dark LED walks along: the same with a single 0 |
| thermometer | the LEDs fill up one by one, then empty: shift in 1s, then 0s |
| Bang | the finale: a pattern of the FSM's choosing, all six LEDs at once |

- a clock divider, so a step is slow enough to see;
- S1 picks the next pattern, S2 changes the speed: a small FSM;
- a button comes from outside the clock domain: a two-flop synchronizer first;
- a button bounces for milliseconds: the debouncer waits until it is steady ([`debounce.sv`](../../2.rtl/1.lib/debounce.sv));
- an edge detector turns "held" into "pressed once".

**The real-life concept:** registers that move bits, state machines; the outside world is slow, noisy and asynchronous to your clock.

**Later, with the CPU:** the same LEDs and buttons as eduSOC's `gpio` registers, from C ([07.UART](../07.UART) onward).

-----------
#### End-of-Document
