[Back to **eduBOS5**](../../README.md)

# GPIO: LEDs and push buttons (planned)

Press a button once. Your FPGA may see it ten times. Find out why, then fix it.

**What you'll build:** six LEDs that chase, fill up and flash, in patterns you pick and pace with the two buttons (S1, S2) of the Tang Nano 20K. No CPU: shift registers and small state machines do it all.

**Where it lives:** every keyboard, game controller and microwave keypad cleans up the same bouncing contacts, and every chip that reads the outside world needs the synchronizer you build here.

| Lab | Topic |
|---|---|
| [0](LAB_0---IntroToolsSetup) | tools setup: Gowin EDA, Verilator, Docker |
| [1](LAB_1---My1stCrudeVerilogBlinker) | a first Verilog blinker |
| [2](LAB_2---BlinkerBuster) | blinker buster |
| 3 (planned) | LED patterns and buttons: below |

## How it works (lab 3)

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

## Try it yourself

1. Make the moving one bounce back at the ends instead of wrapping around.
2. Count presses on the LEDs in binary. Then take the debouncer out: how far off is the count?
3. Invent your own pattern and give it a slot in the FSM.
4. A reaction game: light an LED at a random moment, time how fast the player presses, show the time in binary.

**Later, with the CPU:** the same LEDs and buttons as eduSOC's `gpio` registers, from C ([07.UART](../07.UART) onward).

## Go further

- [Contact bounce](https://en.wikipedia.org/wiki/Switch#Contact_bounce), and the [Ultimate Guide to Switch Debounce](https://eejournal.com/article/ultimate-guide-to-switch-debounce-part-1) (EEJournal), with scope pictures of real bounces.
- [Metastability](https://en.wikipedia.org/wiki/Metastability_(electronics)): why the synchronizer has two flops, not one.
- [Shift register](https://en.wikipedia.org/wiki/Shift_register).

-----------
#### End-of-Document
