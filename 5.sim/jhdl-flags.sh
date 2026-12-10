# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# JanusHDL options of the benches in 5.sim, sourced by their run-*.sh:
#   --strict       code IEEE 1800 forbids is an error, also where its meaning
#                  is clear (without it: a warning, simulated as written);
#                  jhdl 0.31 or later
#   --xprop merge  an if or case on X takes both ways and merges them (X where
#                  they differ); the run ends with a list of those conditions
JHDL_FLAGS=(--strict --xprop merge)

# -----------------------------------------------------------------------------
# Project:     eduBOS5
# Description: RISC-V CPU for teaching and FPGA SoCs
# -----------------------------------------------------------------------------
