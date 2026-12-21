#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Build lab 19, part 10 (lab_19_10: the Sound Blaster on its own clock) with
# Gowin EDA, in two steps:
#
#   bash run-gowin.sh prep    in Linux (WSL): the file list, the constraints,
#                             the firmware in IMEM (python3, the RISC-V gcc)
#   gw_sh run-gowin.tcl       then Gowin, in this folder (Windows: gw_sh.exe)
#
# or both at once where gw_sh and python3 are on one PATH: bash run-gowin.sh.
# Into build/: filelist.f (sources.sh's list, top_rtl sb_lab10), lab_19_10.cst
# (eduSOC.cst, its HDMI pins, clk_opl's), lab_19_10.sdc (top_sdc lab_19_10: eduSOC's,
# clk_opl), imem.INIT.vh (sb_player.c, the firmware IMEM
# starts with).

set -eu
cd "$(dirname "$0")"
REPO=$(cd ../../../.. && pwd)
B=$REPO/6.build
. "$B/hw_build.lint/sources.sh"
mkdir -p build

(cd "$REPO" && top_rtl 2.rtl sb_lab10) | tr ' ' '\n' | grep . | sed 's|^|../../../../|' \
  > build/filelist.f
cat "$B/eduSOC.cst" "$B/eduSOC.video_hdmi.cst" constraints/clk_opl.cst > build/lab_19_10.cst
(cd "$REPO" && cat $(top_sdc . lab_19_10)) > build/lab_19_10.sdc
make -s -C "$B" app APP=sb_player
python3 "$B/imem.INIT.py" "$B/sw_build/sb_player/sb_player.bin" build/imem.INIT.vh \
  "$(make -s -C "$B" --no-print-directory --eval 'print-imem: ; @echo $(IMEM_BYTES)' print-imem)"

[ "${1:-}" = prep ] && { echo "run-gowin.sh: build/ ready; now gw_sh run-gowin.tcl"; exit 0; }
${GW_SH:-gw_sh} run-gowin.tcl
