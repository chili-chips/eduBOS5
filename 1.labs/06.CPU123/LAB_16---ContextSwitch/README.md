[Back to **eduBOS5**](../../../README.md)

# CPU123 lab 16: a context switch (planned)

The last step before an RTOS: two programs that share one CPU, switched by the timer.

- a stack per task in DMEM (or the SDRAM): how big, and what happens when it is too small;
- on each tick: save all registers of the running task on its stack, keep its stack pointer, load the other task's, `mret` into it;
- `ecall` to give the CPU away early (yield);
- what the hardware must guarantee: precise traps, `mepc` exact, nothing half-done.

**Software:** a minimal round-robin scheduler in a page of C and assembly: two LED patterns that run "at the same time".

**Why:** this is what FreeRTOS does on every tick, so its port ([09.TetriSaraj-RTOS](../../09.TetriSaraj-RTOS)) holds no surprises.

-----------
#### End-of-Document
