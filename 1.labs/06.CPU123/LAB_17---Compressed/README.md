[< Prev: CPU123 lab 16: a context switch](../LAB_16---ContextSwitch/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: CPU123 lab 18: an instruction cache >](../LAB_18---ICache/README.md)<!-- nav -->

# CPU123 lab 17: compressed instructions (planned)

**Status:** ⚪ planned as a lab. eduBOS5 already has it, as `PLUS_RVC` (off by default); this page is the plan for building it step by step.

Every RISC-V instruction so far is 32 bits. Most programs use a few of them over and over: add a small constant, move a register, load from the stack, jump a short way. The C extension gives those a second, 16-bit form. The same program gets 11 to 27 % smaller, and the CPU still runs exactly the same 32-bit instructions inside.

**What you'll build:** an expander in front of the decoder. It turns each 16-bit instruction into the one 32-bit instruction it stands for, so the decoder, the ALU and everything after them stay as they are. Then the fetch learns to step by 2 bytes, not only 4.

💡 **Why phones and microcontrollers have it:** code sits in flash, and flash costs money and energy. Arm's Cortex-M runs Thumb-2, the same idea: short forms of the common instructions, mixed freely with the long ones.

## How it works

**One instruction, two lengths.** The two lowest bits tell them apart: `11` is a 32-bit instruction, anything else (`00`, `01`, `10`, the three *quadrants*) a 16-bit one.

| 16-bit | Stands for | What makes it short |
|---|---|---|
| `c.addi a0, 1` | `addi a0, a0, 1` | the destination is also the source; a 6-bit constant |
| `c.mv a0, a1` | `add a0, x0, a1` | no constant at all |
| `c.lw a0, 4(a1)` | `lw a0, 4(a1)` | 3-bit register fields: only x8 to x15, the ones compilers use most |
| `c.lwsp ra, 12(sp)` | `lw ra, 12(sp)` | the base is always `sp`: the stack |
| `c.j label` | `jal x0, label` | an 11-bit offset: ±2 KB |

**The expander is one table.** For each 16-bit pattern it gives the 32-bit instruction: move the register fields, sign-extend and reorder the constant bits. It is pure wiring and small multiplexers, with no state. An illegal pattern (all zeros, for one) becomes an illegal 32-bit instruction, so the existing trap handles it.

**The fetch steps by 2.** IMEM still gives one 32-bit word a clock, but now an instruction can start in the middle of it:

- a word can hold two 16-bit instructions;
- a 32-bit instruction can start in the upper half and end in the next word. A 16-bit buffer keeps that upper half until the next word arrives.

**The rest is small:** PC + 2 after a 16-bit instruction; jump and branch targets may now be any even address (IALIGN = 16), so a jump to `...2` is no longer misaligned; `mepc` keeps bit 1; `misa` reports C. Trap handlers stay on 4-byte addresses, because `mtvec` needs it.

## The steps

| # | Step | What it adds | How we check it |
|---|---|---|---|
| 1 | **The expander:** the table, alone | a combinational block, 16 bits in, 32 bits out | every 16-bit pattern against the GNU assembler and objdump; a planted bug: one wrong immediate bit |
| 2 | **The fetch steps by 2:** the halfword PC and the upper-half buffer | a 32-bit instruction across two words | a bench with 16- and 32-bit instructions at every alignment, and jumps into the middle of a word |
| 3 | **Traps and CSRs:** `mepc` bit 1, `misa.C`, the illegal patterns | the C extension as the spec defines it | riscv-formal's `COMPRESSED` checks; the riscv-tests' `rv32uc` |
| 4 | **Compile with C:** `-march=rv32imc` | smaller programs | the same programs, the same output, with and without C |
| 5 | **Measure:** LUTs, Fmax, code size, clocks | the price of every saved byte | a table, below |

## What eduBOS5 measured

`PLUS_RVC` on eduBOS5 gives these numbers today; the lab's chip should land close to them.

**Code size (`.text`):**

| Program | RV32IM | RV32IMC | Smaller by |
|---|---|---|---|
| TetriSaraj | 10,264 B | 7,804 B | 24 % |
| TetriSaraj with FreeRTOS | 15,572 B | 11,852 B | 24 % |
| FreeRTOS demo | 6,800 B | 4,996 B | 27 % |
| composer (lab 22) | 7,156 B | 6,664 B | 7 % |
| voice (lab 22) | 3,956 B | 3,540 B | 11 % |

Programs full of multiplies and arrays (lab 22) shrink least: few of their instructions have a short form.

**The price:**

| | Without C | With C |
|---|---|---|
| expander | — | about 133 LUT (Gowin) |
| eduSOC on Gowin | 113.9 MHz | 110.1 MHz: meets 108 MHz |
| clocks | — | the same (the voice frame, TetriSaraj start-up) |

**The lesson in the timing:** the decoder is 17 LUTs, the expander 133. Put in front of the decoder, the expander adds a whole layer of logic between IMEM and the register file, and eduBOS5 ran at 86 MHz. Moved beside it, it got most of the speed back: the register numbers and the opcode decode come straight from the 16-bit fields, and the expanded word goes only to the instruction register. That left 103 MHz: the register number choice still asked "is it `c.mv`, which reads x0?". The last step takes x0 off the address. The read address picks only among the 5-bit field, the 3-bit one and sp, one `funct3` bit per quadrant; whether the operand is x0 (`c.li`, `c.mv`, `c.beqz`, `c.bnez`) is worked out beside it and clears the register file's read register. 109 MHz, and not a clock more. The lab's last question: what else in a design waits on a choice it could make beside the path, not in it?

## Where it goes

eduBOS5 has it under `PLUS_RVC`, as its other add-ons (`PLUS_HW_MUL`, `PLUS_IRQ`):

- **`PLUS_RVC = 0` (the default):** no expander, no halfword fetch; eduBOS5 builds exactly as before.
- **`PLUS_RVC = 1`:** the expander and the halfword fetch are built in, and the firmware compiles with `-march=rv32imc`.

## Questions

1. Why only x8 to x15 in the 3-bit fields? Look at the RISC-V calling convention: which registers are they?
2. `c.addi16sp` scales its constant by 16, `c.lwsp` by 4. Why different?
3. With C, a 32-bit instruction can cross a word. What would break if IMEM could not give the next word in the next clock (lab 18's cache)?
4. **Bold:** count, in TetriSaraj's listing, how many instructions have a 16-bit form. Does it match the 24 %?

## Go further

- [The RISC-V "C" extension](https://github.com/riscv/riscv-isa-manual): the Unprivileged spec, chapter "C" (Compressed Instructions).
- [Thumb (ARM)](https://en.wikipedia.org/wiki/ARM_architecture_family#Thumb): the same idea on Arm.

[Next: CPU123 lab 18: an instruction cache >](../LAB_18---ICache/README.md)<!-- nav -->

-----------
#### End-of-Document
