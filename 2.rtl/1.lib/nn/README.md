<!--
SPDX-FileCopyrightText: 2026 Chili.CHIPS

SPDX-License-Identifier: BSD-3-Clause
-->

[Back to **RTL**](../../README.md)

# NN: int8 neural-network blocks

The final versions of [lab 22](../../../1.labs/22.soundmind/README.md)'s hardware. Nothing here is audio: a dense layer of int8 weights and inputs with int32 sums, for any small network. Lab 22 builds them step by step. Its bus wrappers (`mac_soc`, `mac6_soc`, `mac7_soc`, `macq_soc`) and their registers (PeakRDL) stay in the lab steps.

| Block | What | Bench | Licence |
|---|---|---|---|
| [`mac_pkg`](mac_pkg.sv) | the sizes, types and bus map of the MAC page (W, P, X, R); `mac-map.sh` reads it for the registers and the firmware's header | all below | BSD-3-Clause |
| [`mac_dot`](mac_dot.sv) | N multiply-accumulate lanes: N products, then their sum, in two clocks; the operand widths by parameter | `tb_mac`, `tb_mac_cfu` | BSD-3-Clause |
| [`mac_array`](mac_array.sv) | a dense layer, a chunk of N weights a clock: the sequencer, the memories, the output stage (mul, bias, round, clamp); `RING` makes X a sliding window | [`tb_mac`](../../../1.labs/22.soundmind/LAB_3---MacArray/2.sim/tb_mac.sv) (step 3), [`tb_ring`](../../../1.labs/22.soundmind/LAB_6---MacRing/2.sim/tb_ring.sv) (step 6) | BSD-3-Clause |
| [`mac_cfu`](mac_cfu.sv) | the MAC as eduBOS5's custom-0 instruction (`PLUS_CFU`): `mac4` and `mac4z`, 4 int8 products a step | [`tb_mac_cfu`](../../../1.labs/22.soundmind/LAB_4---MacInstruction/2.sim/tb_mac_cfu.sv) (step 4) | BSD-3-Clause |
| [`mac_draw`](mac_draw.sv) | the Gumbel-max draw in the array's output stage: xorshift32, the noise ROM, the argmax | [`tb_draw`](../../../1.labs/22.soundmind/LAB_7---GumbelDraw/2.sim/tb_draw.sv) (step 7) | BSD-3-Clause |
| [`gumbel_pkg`](gumbel_pkg.sv) | the noise table, 832 entries; made by [`gumbel.py table`](../../../1.labs/22.soundmind/LAB_7---GumbelDraw/gumbel.py): do not edit | `tb_draw` | BSD-3-Clause |
| [`mac_queue`](mac_queue.sv) | a queue of the array's results, its counters in hardware: pop, counts, free, a sticky overflow | [`tb_queue`](../../../1.labs/22.soundmind/BONUS_3---RingCounters/2.sim/tb_queue.sv) (bonus 3) | BSD-3-Clause |

The file lists are `nn_mac_rtl` and `nn_rtl` in [`sources.sh`](../../../6.build/hw_build.lint/sources.sh). Each bench runs from its step's `2.sim/run-sim.sh`.

-----------
#### End-of-Document
