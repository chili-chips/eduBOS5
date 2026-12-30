<!--
SPDX-FileCopyrightText: 2026 Chili.CHIPS

SPDX-License-Identifier: BSD-3-Clause
-->

[Back to **audio**](../README.md)

# opl3.CHILI: the small OPL3

A YMF262 (OPL3) FM synthesizer, the same samples as Nuked-OPL3, bit for bit. It is [lab 19 part 11](../../../../1.labs/19.soundblaster/LAB_11---SmallChip/README.md)'s chip: one datapath for 36 operators, 4 steps a slot. On the GW2AR-18, with part 11's player and I2S: 1308 logic, 4 block RAMs (3 the chip's), half a DSP. The lab builds it step by step; this is its final version.

| File | What |
|---|---|
| [`opl3.sv`](opl3.sv) | the chip: the host bus, the timers, the slot sweep after each sample strobe |
| [`opl3_host_if.sv`](opl3_host_if.sv), [`opl3_regs.sv`](opl3_regs.sv), [`opl3_timers.sv`](opl3_timers.sv), [`opl3_regs_pkg.sv`](opl3_regs_pkg.sv) | the host bus, the chip-wide registers, the timers and their types ([lab 19 part 2](../../../../1.labs/19.soundblaster/LAB_2---HostRegsTimers/README.md); part 7's full chip uses them too) |
| [`opl3s_regs.sv`](opl3s_regs.sv) | the registers by slot, in one block RAM |
| [`opl3s_op.sv`](opl3s_op.sv) | the operator: one datapath, its state in one block RAM |
| [`opl3s_mix.sv`](opl3s_mix.sv) | the mix: a ring of 4 sums past one adder |
| [`opl3s_pkg.sv`](opl3s_pkg.sv), [`opl3s_sdp.sv`](opl3s_sdp.sv) | the steps and types; the block RAM |
| [`opl3_pkg.sv`](opl3_pkg.sv) | a copy of opl3_fpga's package (the host bus's write type), with lab 19's clock |
| [`opl3-tables.INIT.vh`](opl3-tables.INIT.vh) | the log-sine and exponent ROM, written by lab 19's [`make_tables.py`](../../../../1.labs/19.soundblaster/0.common/make_tables.py): do not edit |

**Bench:** part 11's [`run-sim.sh`](../../../../1.labs/19.soundblaster/LAB_11---SmallChip/2.sim/run-sim.sh) (the chip against Nuked-OPL3, 0 samples differ) and [`run-sb.sh`](../../../../1.labs/19.soundblaster/LAB_11---SmallChip/2.sim/run-sb.sh) (in the Sound Blaster card). File list: `opl3_chili_own_rtl` in [`sources.sh`](../../../../6.build/hw_build.lint/sources.sh); include this folder for the tables.

**Why "CHILI":** the chip as lab 19 left it. The next step restructures it into our house style: our packages, types and structs, in fewer files. The byte-serial chip of [part 12](../../../../1.labs/19.soundblaster/LAB_12---SmallestChip/README.md) is to follow as `opl3.CHILIs8`.

**Licenses:** derived from [gtaylormb/opl3_fpga](https://github.com/gtaylormb/opl3_fpga/tree/93f8bcb) at commit `93f8bcb` (Greg Taylor), by way of lab 19: LGPL-3.0-or-later ([`LICENSES/LGPL-3.0-or-later.txt`](../../../../LICENSES/LGPL-3.0-or-later.txt)). `opl3s_pkg.sv`, `opl3s_sdp.sv` and the tables are ours, BSD-3-Clause. Each file's SPDX header says which.

-----------
#### End-of-Document
