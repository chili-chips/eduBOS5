[< Prev: CPU123 lab 12: VProc](../LAB_12---VProc/README.md) · [Back to **eduBOS5**](../../../README.md)<!-- nav -->

# CPU123 lab 13: CSRs and traps (planned)

What should a CPU do when it meets an instruction it cannot run? Today eduBOS5 just stops. A real CPU asks for help.

Today eduBOS5 halts on `ecall`, `ebreak` and every CSR instruction but the Zicntr counter reads (`EN_COUNTERS`, on in eduSOC). This lab gives it the machine-mode trap system of RISC-V.

- **Zicsr:** `csrrw`, `csrrs`, `csrrc` and their immediate forms: read and change a CSR in one instruction;
- **the trap CSRs:** `mtvec` (where the handler is), `mepc` (where to come back), `mcause` (why), `mtval` (the bad address or instruction), `mscratch` (a spare register for the handler), `mstatus`;
- **taking a trap:** save the PC in `mepc`, jump to `mtvec`; `mret` back;
- `ecall`, `ebreak` and an illegal instruction become traps instead of a halt; a misaligned access, a trap instead of silently using the aligned word.

**Software:** a trap handler in assembly: save the registers, call C, restore, `mret`.

**Why:** the base every operating system stands on; FreeRTOS's tasks yield with `ecall` ([09.TetriSaraj-RTOS](../../09.TetriSaraj-RTOS)).

**Try it:** make an illegal instruction print its address and carry on; then turn `ecall` into a tiny system call that prints a character.

## Go further

- [Trap (computing)](https://en.wikipedia.org/wiki/Trap_(computing)): traps, exceptions and system calls.

[Next: CPU123 lab 14: interrupts >](../LAB_14---Interrupts/README.md)<!-- nav -->

-----------
#### End-of-Document
