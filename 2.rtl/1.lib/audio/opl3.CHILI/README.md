<!--
SPDX-FileCopyrightText: 2026 Chili.CHIPS

SPDX-License-Identifier: BSD-3-Clause
-->

[Back to **audio**](../README.md)

# opl3.CHILI: the small OPL3

A YMF262 (OPL3) FM synthesizer, the same samples as Nuked-OPL3, bit for bit. It is [lab 19 part 11](../../../../1.labs/19.soundblaster/LAB_11---SmallChip/README.md)'s chip: one datapath for 36 operators, 4 steps a slot. On the GW2AR-18, with part 11's player and I2S: 1274 logic, 4 block RAMs (3 the chip's), one DSP; 118.8 MHz, so it runs on eduSOC's 108 MHz clock, every path in one clock. The lab builds it step by step; this is its final version.

<div align="center">
  <img alt="The small OPL3: the host bus, the chip-wide registers and the timers; the registers by slot in one block RAM; one operator datapath, its state in a second block RAM; the mix, a ring of 4 sums. One operator takes three slots: R its reads, C its sums and tables, M the mix" width="100%" src="../../../../1.labs/19.soundblaster/0.doc/lab19-small.png">
</div>

## Structure

Two packages hold every type; each module is one block.

| File | What |
|---|---|
| [`opl3_regs_pkg.sv`](opl3_regs_pkg.sv) | the register map as types: register numbers, each register's fields, slot, operator and channel numbers. Lab 19 parts 2 to 11 share it |
| [`opl3_pkg.sv`](opl3_pkg.sv) | the chip's own: the sample clock, the host's write, the slot's steps, the block RAMs' pages and words, the operator's sizes, tables and helpers, the mix's weights |
| [`opl3.sv`](opl3.sv) | the top: the slot sweep after each sample strobe, the blocks below |
| [`opl3_host_if.sv`](opl3_host_if.sv), [`opl3_regs.sv`](opl3_regs.sv), [`opl3_timers.sv`](opl3_timers.sv) | the host bus, the chip-wide registers, the timers ([lab 19 part 2](../../../../1.labs/19.soundblaster/LAB_2---HostRegsTimers/README.md); parts 2 to 11 use them) |
| [`opl3s_regs.sv`](opl3s_regs.sv) | the registers by slot, in one block RAM; the keys |
| [`opl3s_op.sv`](opl3s_op.sv) | the operator: one datapath, decoded into flops a step ahead, its state in one block RAM; two DSPs: the phase step, the feedback shift |
| [`opl3s_mix.sv`](opl3s_mix.sv) | the mix: a ring of 4 sums past one adder, the term in a flop first |
| [`opl3s_sdp.sv`](opl3s_sdp.sv) | the block RAM: 256 x 32, a write enable per byte |
| [`opl3-tables.INIT.vh`](opl3-tables.INIT.vh) | the log-sine and exponent ROM, written by lab 19's [`make_tables.py`](../../../../1.labs/19.soundblaster/0.common/make_tables.py): do not edit |

**Bench:** part 11's [`run-sim.sh`](../../../../1.labs/19.soundblaster/LAB_11---SmallChip/2.sim/run-sim.sh) (the chip against Nuked-OPL3, 0 samples differ); in the Sound Blaster card, [part 8](../../../../1.labs/19.soundblaster/LAB_8---eduSOC/README.md)'s. File list: `opl3_chili_own_rtl` in [`sources.sh`](../../../../6.build/hw_build.lint/sources.sh), in compile order; include this folder for the tables.

**Tried, not kept.** Each measured on part 11. The first two rows against the chip at 35 MHz (Gowin 1308 logic, 8 RAM16, 4 block RAMs, 89.3 MHz; Apicula 1717 LUT4, 568 ALU, 721 DFF), the shift row against the chip at 108 MHz with its exponent shifter in logic (1254 logic, 110.1 MHz). The byte-serial chip and its write log: [part 11's page](../../../../1.labs/19.soundblaster/LAB_11---SmallChip/README.md#tried-not-kept).

| Change | Gowin: logic, RAM16, block RAMs, Fmax | Apicula: LUT4, ALU, DFF, RAM16, block RAMs, Fmax | Why not |
|---|---|---|---|
| the attenuation's terms in LUT RAM, written as they arrive, read by step | 1318 (+10), 10, 4, 81.9 MHz | 1701, 544, 727, 11, 4, 49.9 MHz | the terms come from three places: the write port needs the multiplexer the read side saved. Gowin: 10 logic more, 7 MHz less |
| the register RAM in LUT RAM (three stores of 64 and 32 words) | 1412 (+104), 12, 7, 78.8 MHz | 4132, 540, 3216, 12, 3, 52.7 MHz | Gowin EDA puts the byte lanes in 4 more block RAMs; Yosys builds them from flops |
| the register and state RAMs in one 512 x 32 block (not built) | 1 block RAM less | 1 block RAM less | 7 reads a slot on one port: 266 steps a sample at least. Part 10 has 288, part 7's chip bench 256 |
| the exponent's shift on a third DSP: x >> s as (x × 2<sup>k − s</sup>) >> k | 1239 (−15), 8, 4, 108.06 MHz | - | the table's block RAM feeds the DSP in one clock: 0.005 ns of slack. The feedback's shift is on a DSP: its input is a flop |

The modulation source and the step's address select stay multiplexers: their inputs come from different flops, so a LUT RAM would need the same multiplexer on its write port.

**Licenses:** derived from [gtaylormb/opl3_fpga](https://github.com/gtaylormb/opl3_fpga/tree/93f8bcb) at commit `93f8bcb` (Greg Taylor), by way of lab 19: LGPL-3.0-or-later ([`LICENSES/LGPL-3.0-or-later.txt`](../../../../LICENSES/LGPL-3.0-or-later.txt)). `opl3s_sdp.sv` and the tables are ours, BSD-3-Clause. Each file's SPDX header says which.

-----------
#### End-of-Document
