#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The eduSOC bench (tb_soc.sv) in Verilator: the whole SoC runs the
# firmware image in 5.build/sw_build/imem.INIT.vh (make -C 5.build sw_all
# after a change to the firmware). The RTL file list is sources.sh's
# (eduSOC_top), the same as for the lint; the Gowin primitives and the SDRAM
# are the models in 4.sim/0.models.
#
# usage: [SEED=<n>|off] bash run-soc.sh
#   SEED  the random start values of the registers (default: a random seed,
#         printed); off: they start at 0
# Exits 1 if the build fails or the bench does not print PASS.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$HERE/../.." && pwd)
. "$R/5.build/hw_build.lint/sources.sh"
SRC=($(cd "$R" && top_rtl 2.rtl eduSOC_top) 4.sim/0.models/gowin_prims.sv 4.sim/0.models/sdram_model.sv
     4.sim/2.soc-rtl/tb_soc.sv)
SEED=${SEED:-$((RANDOM + 1))}
VSEED=(+verilator+rand+reset+2 "+verilator+seed+$SEED")
[ "$SEED" = off ] && VSEED=()
echo "SEED=$SEED"
command -v verilator > /dev/null || { echo "run-soc: verilator not found"; exit 1; }
W=$(mktemp -d /tmp/soc_edusoc.XXXX)

cd "$R"
echo "== Verilator build (log: $W/build.log)"
verilator --cc --exe --build --prefix Vtb --timing --timescale 1ns/10ps -Wno-fatal -Wno-lint \
  -Wno-style -Wno-MULTIDRIVEN -I5.build/sw_build --top-module tb_soc -Mdir "$W/obj" \
  "${SRC[@]}" 4.sim/1.core/vmain.cpp > "$W/build.log" 2>&1 || { tail -30 "$W/build.log"; exit 1; }
echo "== run (log: $W/run.log)"
"$W/obj/Vtb" "${VSEED[@]}" | tee "$W/run.log"
echo "work folder: $W"
grep -q '^PASS' "$W/run.log"

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
