[Back to **eduBOS5**](../../../README.md)

# CPU123 lab 16: interrupts (planned)

So far the CPU asks: it polls a flag until something happens. With an interrupt, the hardware tells it.

- `mstatus.MIE` (all on/off), `mie` (which ones), `mip` (which are pending);
- taking an interrupt between two instructions: which instruction finishes, which waits, what the pipeline must flush;
- an external interrupt line from eduSOC's peripherals (a UART byte, a button);
- `MPIE`: interrupts off inside the handler, back on at `mret`.

**Software:** a button that interrupts the game loop of [08.TetriSaraj-Bare](../../08.TetriSaraj-Bare); a critical section (interrupts off for a few instructions).

**Why:** polling vs interrupts; latency; what must be saved so the interrupted program never notices.

-----------
#### End-of-Document
