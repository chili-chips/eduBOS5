[Back to **eduBOS5**](../../../README.md)

# CPU123 lab 17: the timer (planned)

A tick: an interrupt at a steady rate, the heartbeat of a scheduler.

- `mtime`: a 64-bit counter. The [RTC](../../01.poor-student-RTC) already is one, read the safe way;
- `mtimecmp`: when `mtime` reaches it, the timer interrupt is pending until software writes a new value;
- writing a 64-bit compare value from a 32-bit CPU without a false interrupt in between (the RTC lab's lesson, once more);
- the full Zicntr counters (`cycle`, `time`, `instret`) as CSRs.

**Software:** a 1 ms tick that counts, a `delay_ms()` that sleeps on the tick instead of busy-waiting.

**Why:** FreeRTOS's port needs exactly `mtime` and `mtimecmp` for its tick ([09.TetriSaraj-RTOS](../../09.TetriSaraj-RTOS)).

-----------
#### End-of-Document
