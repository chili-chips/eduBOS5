[< Prev: CPU123 lab 13: CSRs and traps](../LAB_13---CSRs&Traps/README.md) · [Back to **eduBOS5**](../../../README.md)<!-- nav -->

# CPU123 lab 14: interrupts (planned)

Stop asking "anything yet?" a million times a second. Let the hardware tap the CPU on the shoulder.

So far the CPU asks: it polls a flag until something happens. With an interrupt, the hardware tells it.

- `mstatus.MIE` (all on/off), `mie` (which ones), `mip` (which are pending);
- taking an interrupt between two instructions: which instruction finishes, which waits, what the pipeline must flush;
- an external interrupt line from eduSOC's peripherals (a UART byte, a button);
- `MPIE`: interrupts off inside the handler, back on at `mret`.

**Software:** a button that interrupts the game loop of [08.TetriSaraj-Bare](../../08.TetriSaraj-Bare); a critical section (interrupts off for a few instructions).

**Why:** polling vs interrupts; latency; what must be saved so the interrupted program never notices.

**Try it:** count button presses in an interrupt while the main loop blinks; then measure, in simulation, the clocks from the button edge to the handler's first instruction.

## Go further

- [Interrupt](https://en.wikipedia.org/wiki/Interrupt).

[Next: CPU123 lab 15: the timer >](../LAB_15---Timer/README.md)<!-- nav -->

-----------
#### End-of-Document
