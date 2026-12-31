[< Prev: CPU123 lab 16: a context switch](../LAB_16---ContextSwitch/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: CPU123 lab 18: an instruction cache >](../LAB_18---ICache/README.md)<!-- nav -->

# CPU123 lab 17: compressed instructions (planned)

**Status:** ⚪ planned as a lab. eduBOS5 already has it, as `PLUS_RVC` (off by default); this page is the plan for building it step by step.

Every RISC-V instruction so far is 32 bits. Most programs use a few of them over and over: add a small constant, move a register, load from the stack, jump a short way. The C extension gives those a second, 16-bit form. The same program gets 7 to 27 % smaller, and the CPU still runs exactly the same 32-bit instructions inside.

**What you'll build:** an expander beside the decoder. It turns each 16-bit instruction into the one 32-bit instruction it stands for, so the ALU and everything after it stay as they are. The register numbers and the decode come straight from the 16-bit fields, so the expander stays off the busy path. Then the fetch learns to step by 2 bytes, not only 4.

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

**The expander is one table.** For each 16-bit pattern it gives the 32-bit instruction: move the register fields, sign-extend and reorder the constant bits. It is pure wiring and small multiplexers, with no state. A reserved pattern (all zeros, for one) gives 0, which is no instruction: eduBOS5 halts on it, as on any unknown one.

**Beside the decoder, not in front of it.** The expander is big, the decoder small. In front of the decoder, the expander adds a whole layer of logic between IMEM and the register file. So eduBOS5 takes the register numbers (`rvc_rs1`, `rvc_rs2`) and the opcode decode (`rvc_decode`) straight from the 16-bit fields, and the expanded word goes only to the instruction register ([`edubos5.sv`](../../../2.rtl/2.eduBOS5/edubos5.sv)):

```systemverilog
      assign word        = imem_rdat;
      assign lo          = word[15:0];
      assign is32        = (lo.quadrant == NOT_RVC);
      assign instr_f     = is32 ? word : rvc_expand(lo);
      assign op32_f      = word.opcode;

      // The register numbers straight from the fetched bits: the expander
      // and the decode run beside the register file read, and end at the
      // instruction registers (g_instr_reg)
      assign rs1_addr    = is32 ? word.grp.reg2reg.rs1 : rvc_rs1(lo);
      assign rs2_addr    = is32 ? word.grp.reg2reg.rs2 : rvc_rs2(lo);

      // x0, beside the address: the register file clears the read
      assign rs1_x0      = rvc_rs1_x0(lo);
      assign rs2_x0      = rvc_rs2_x0(lo);

      // The decode too: a 16-bit one's from its group, beside the expander
      assign instr_dec_f = is32 ? dec32_f : rvc_decode(lo);
```

`rvc_rs1` picks only among the 5-bit field, the 3-bit one and `sp`, by the quadrant and one `funct3` bit (`rvc_rs1_src`). x0 is not among them. `c.li` and `c.mv` read x0 as rs1, `c.beqz` and `c.bnez` as rs2: `rvc_rs1_x0` and `rvc_rs2_x0` tell those, and the register file clears its read ([`edubos5_rf.sv`](../../../2.rtl/2.eduBOS5/edubos5_rf.sv)). All of them live in [`edubos5_pkg.sv`](../../../2.rtl/2.eduBOS5/edubos5_pkg.sv).

**The fetch steps by 2.** The PC counts halfwords, and an instruction can start in the middle of a word. So IMEM holds halfwords ([`imem.sv`](../../../2.rtl/2.eduBOS5/imem.sv)): port A reads halfword `h`, port B `h+1`. The 32 bits from any 2-byte address come in one read:

- a 16-bit instruction is the low half; the upper half is not used;
- a 32-bit instruction across two words comes whole, with no buffer and no clock more, in sequence or after a jump.

A load from IMEM, or a UART write, takes both ports, on the word's two halves. The block RAMs are the same as with words.

**The rest is small:** the link address of `jal`, `jalr` is `pc + 2` after a 16-bit one, `pc + 4` after a 32-bit one (`link_addr`); jump and branch targets may now be any even address (IALIGN = 16), so a jump to `...2` is no longer misaligned; `mepc` keeps bit 1; with `PLUS_IRQ`, `misa` reports C. Trap handlers stay on 4-byte addresses, because `mtvec` needs it.

## The steps

| # | Step | What it adds | How we check it |
|---|---|---|---|
| 1 | **The expander:** the table, alone | a combinational block, 16 bits in, 32 bits out | riscv-formal's 25 compressed checks; a planted bug: `c.sw`'s offset bits 2 and 6 swapped |
| 2 | **The fetch steps by 2:** the halfword PC and the halfword IMEM | a 32-bit instruction across two words, in one read | [`tb_imem`](../../../5.sim/3.blocks/tb_imem.sv): random fetches at any alignment; [`tb_rvc`](../../../5.sim/1.core/tb_rvc.sv): 16- and 32-bit instructions at every alignment, jumps into the middle of a word, `c.jal` linking to `pc + 2` |
| 3 | **Beside the decoder:** `rvc_rs1`, `rvc_rs2`, `rvc_decode`, the x0 clears | the expander off the register file's path | every one of the 65,536 patterns against `rvc_expand`; a planted bug: `c.li`'s x0 not cleared |
| 4 | **Traps and CSRs:** `mepc` bit 1, `misa.C`, the reserved patterns | the C extension as the spec defines it | riscv-formal, `RVC=1 LEGAL=1`: 69 of 69 checks |
| 5 | **Compile with C:** `-march=rv32imc` | smaller programs | the same programs, the same output, with and without C |
| 6 | **Measure:** LUTs, Fmax, code size, clocks | the price of every saved byte | a table, below |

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
| the core in eduSOC (Gowin synthesis) | 2127 LUT, 323 ALU, 922 FF | 2435 LUT, 355 ALU, 927 FF |
| eduSOC on Gowin | 113.9 MHz | 110.1 MHz: meets 108 MHz |
| Xilinx, the core and IMEM alone, at 250 MHz | WNS -0.79 ns | WNS -1.39 ns (about 186 MHz) |
| clocks | — | the same (the voice frame, the FreeRTOS switches, TetriSaraj start-up) |

**The lesson in the timing:** the IMEM data comes in the clock that also reads the register file. With the expander in front of the decoder, that path ran through the whole table, and eduBOS5 made only 86 MHz. Beside it, the read address waits only on which field it takes; whether the operand is x0 is worked out next to it and clears the read afterwards. 110 MHz, and not a clock more. The worst path is now a load address into the halfword IMEM, not the expander. The lab's last question: what else in a design waits on a choice it could make beside the path, not in it?

## Where it goes

eduBOS5 has it under `PLUS_RVC`, as its other add-ons (`PLUS_HW_MUL`, `PLUS_IRQ`), on the 3-state core ([the core's README](../../../2.rtl/2.eduBOS5/README.md#plus_rvc-compressed-instructions)):

- **`PLUS_RVC = 0` (the default):** no expander, word IMEM; eduBOS5 builds exactly as before.
- **`PLUS_RVC = 1`:** the expander and the halfword IMEM are built in, and the firmware compiles with `-march=rv32imc`. In eduSOC: `PLUS_RVC_BUILD` in [`soc_pkg.sv`](../../../2.rtl/3.eduSOC/soc_pkg.sv).

## Questions

1. Why only x8 to x15 in the 3-bit fields? Look at the RISC-V calling convention: which registers are they?
2. `c.addi16sp` scales its constant by 16, `c.lwsp` by 4. Why different?
3. eduBOS5's IMEM reads halfwords `h` and `h+1` in the same clock. With lab 18's cache, `h+1` may sit in the next cache line, and that line may miss. What must the fetch do then?
4. **Bold:** count, in TetriSaraj's listing, how many instructions have a 16-bit form. Does it match the 24 %?

## Go further

- [The RISC-V "C" extension](https://github.com/riscv/riscv-isa-manual): the Unprivileged spec, chapter "C" (Compressed Instructions).
- [Thumb (ARM)](https://en.wikipedia.org/wiki/ARM_architecture_family#Thumb): the same idea on Arm.

[Next: CPU123 lab 18: an instruction cache >](../LAB_18---ICache/README.md)<!-- nav -->

-----------
#### End-of-Document
