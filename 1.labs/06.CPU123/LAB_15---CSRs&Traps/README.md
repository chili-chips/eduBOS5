[Back to **eduBOS5**](../../../README.md)

# CPU123 lab 15: CSRs and traps (planned)

Today eduBOS5 halts on `ecall`, `ebreak` and every CSR instruction. This lab gives it the machine-mode trap system of RISC-V.

- **Zicsr:** `csrrw`, `csrrs`, `csrrc` and their immediate forms: read and change a CSR in one instruction;
- **the trap CSRs:** `mtvec` (where the handler is), `mepc` (where to come back), `mcause` (why), `mtval` (the bad address or instruction), `mscratch` (a spare register for the handler), `mstatus`;
- **taking a trap:** save the PC in `mepc`, jump to `mtvec`; `mret` back;
- `ecall`, `ebreak`, an illegal instruction and a misaligned access become traps instead of a halt.

**Software:** a trap handler in assembly: save the registers, call C, restore, `mret`.

**Why:** the base every operating system stands on; FreeRTOS's tasks yield with `ecall` ([09.TetriSaraj-RTOS](../../09.TetriSaraj-RTOS)).

-----------
#### End-of-Document
