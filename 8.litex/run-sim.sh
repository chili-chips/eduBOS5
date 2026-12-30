#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The LiteX BIOS on eduBOS5 in litex_sim (Verilator).
#
#   bash 8.litex/run-sim.sh [variant] [litex_sim options]
#
# variant: standard (default), minimal, lite, bram. Output in
# 8.litex/build/<variant> (OUT overrides it). Ctrl-C ends the simulation.

set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
variant=${1:-standard}
[ $# -gt 0 ] && shift
out=${OUT:-$here/build/$variant}

# litex_sim collects CPUs from its working directory: litex/edubos5
cd "$here/litex"
exec litex_sim --cpu-type edubos5 --cpu-variant "$variant" \
    --output-dir "$out" "$@"
