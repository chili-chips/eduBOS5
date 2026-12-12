[< Prev: CPU123 lab 14: interrupts](../LAB_14---Interrupts/README.md) · [Back to **eduBOS5**](../../../README.md)<!-- nav -->

# CPU123 lab 15: the timer (planned)

Every RTOS has a heartbeat. Here you give eduBOS5 one.

A tick: an interrupt at a steady rate, the heartbeat of a scheduler.

- `mtime`: a 64-bit counter. The [RTC](../../01.poor-student-RTC) already is one, read the safe way;
- `mtimecmp`: when `mtime` reaches it, the timer interrupt is pending until software writes a new value;
- writing a 64-bit compare value from a 32-bit CPU without a false interrupt in between (the RTC lab's lesson, once more);
- the Zicntr counters (`cycle`, `time`, `instret`) are already there (`EN_COUNTERS`); here `time` comes from the RTC, as `mtime`.

**Software:** a 1 ms tick that counts, a `delay_ms()` that sleeps on the tick instead of busy-waiting.

**Why:** FreeRTOS's port needs exactly `mtime` and `mtimecmp` for its tick ([09.TetriSaraj-RTOS](../../09.TetriSaraj-RTOS)).

**Try it:** an LED that blinks at exactly 1 Hz from the tick; then a 100 µs tick: how much CPU time is left?

## Go further

- [Programmable interval timer](https://en.wikipedia.org/wiki/Programmable_interval_timer): the Intel 8253, the original timer chip of IBM PC compatibles.

[Next: CPU123 lab 16: a context switch >](../LAB_16---ContextSwitch/README.md)<!-- nav -->

-----------
#### End-of-Document
