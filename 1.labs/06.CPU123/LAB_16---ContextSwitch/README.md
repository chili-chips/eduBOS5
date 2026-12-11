[< Prev: CPU123 lab 15: the timer](../LAB_15---Timer/README.md) · [Back to **eduBOS5**](../../../README.md)<!-- nav -->

# CPU123 lab 16: a context switch (planned)

Your phone runs dozens of programs on a few cores. The trick behind it fits in a page of code.

The last step before an RTOS: two programs that share one CPU, switched by the timer.

- a stack per task in DMEM (or the SDRAM): how big, and what happens when it is too small;
- on each tick: save all registers of the running task on its stack, keep its stack pointer, load the other task's, `mret` into it;
- `ecall` to give the CPU away early (yield);
- what the hardware must guarantee: precise traps, `mepc` exact, nothing half-done.

**Software:** a minimal round-robin scheduler in a page of C and assembly: two LED patterns that run "at the same time".

**Why:** this is what FreeRTOS does on every tick, so its port ([09.TetriSaraj-RTOS](../../09.TetriSaraj-RTOS)) holds no surprises.

**Where it lives:** during the Apollo 11 Moon landing, a radar flooded the guidance computer with extra work. Its scheduler dropped the low-priority jobs and kept the landing going: the famous 1202 alarm.

**Try it:** two LED patterns, then three tasks, then a task whose stack is too small: what breaks first?

## Go further

- [Context switch](https://en.wikipedia.org/wiki/Context_switch).
- [Apollo Guidance Computer](https://en.wikipedia.org/wiki/Apollo_Guidance_Computer): its scheduler, and the 1202 alarm of the first Moon landing.

[Next: 7. UART >](../../07.UART/README.md)<!-- nav -->

-----------
#### End-of-Document
