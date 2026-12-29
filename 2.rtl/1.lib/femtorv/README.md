<!--
SPDX-FileCopyrightText: 2026 Chili.CHIPS

SPDX-License-Identifier: BSD-3-Clause
-->

# FemtoRV32 electron, vendored

The "electron" core of [FemtoRV](https://github.com/BrunoLevy/learn-fpga/tree/master/FemtoRV) (Bruno Levy, Matthias Koch), RV32IM, BSD-3-Clause ([`LICENSES/BSD-3-Clause.txt`](../../../LICENSES/BSD-3-Clause.txt); its copyright line is in [`REUSE.toml`](../../../REUSE.toml)).

- **Version:** [learn-fpga](https://github.com/BrunoLevy/learn-fpga) `master` at commit `f5ada24` (`f5ada24ae6cca67d99889daec2c4ee44a6e59417`), `FemtoRV/RTL/PROCESSOR/femtorv32_electron.v`. Unmodified.
- **Used by:** `eduSOC_top` with `CPU=femtorv`, its wrapper [`soc_cpu.FEMTORV.sv`](../../3.eduSOC/soc_cpu.FEMTORV.sv): [lab 8's bonus](../../../1.labs/08.TetriSaraj-Bare/README.md#bonus-femtorv). File list: `edusoc_femtorv` in [`sources.sh`](../../../6.build/hw_build.lint/sources.sh).
- **Simulation:** with `BENCH` defined, FemtoRV's own view: x0 and the cycle counter start at 0, as the FPGA's configuration starts them.
- **Use before declaration:** the core uses some signals above their declarations, which IEEE 1800-2023 6.5 forbids. Verilator takes it with `-Wno-USEBEFOREDECL`, slang with `--allow-use-before-declare`, Gowin EDA and Yosys as is; JanusHDL refuses it, so the bench runs FemtoRV on Verilator only.
- **Lint:** linted with eduSOC (`edusoc_femtorv:eduSOC_top`), not formatted; its findings are waived by file and signal in [`run-lint-waivers.txt`](../../../6.build/hw_build.lint/run-lint-waivers.txt).
- **Update:** copy the file from a newer commit, then run the lint and lab 8's bench with `CPU=femtorv`.

-----------
#### End-of-Document
