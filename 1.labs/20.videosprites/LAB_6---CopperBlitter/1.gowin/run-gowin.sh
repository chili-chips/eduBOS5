#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Build lab 20, part 6 (lab_20_6: part 4 with a Copper and a blitter) with Gowin
# EDA, in two steps:
#
#   bash run-gowin.sh prep    in Linux (WSL): the file list, the constraints,
#                             the firmware in IMEM (python3, the RISC-V gcc)
#   gw_sh run-gowin.tcl       then Gowin, in this folder (Windows: gw_sh.exe)
#
# or both at once where gw_sh and python3 are on one PATH: bash run-gowin.sh.
# Into build/: filelist.f (sources.sh's list, top_rtl sprite_lab20_6), lab_20_6.cst
# (eduSOC.cst and its HDMI pins), lab_20_6.sdc (top_sdc lab_20_6:
# eduSOC's), imem.INIT.vh (sprites_copper.c, the firmware IMEM
# starts with).

set -eu
cd "$(dirname "$0")"
REPO=$(cd ../../../.. && pwd)
B=$REPO/6.build
. "$B/hw_build.lint/sources.sh"
mkdir -p build

(cd "$REPO" && top_rtl 2.rtl sprite_lab20_6) | tr ' ' '\n' | grep . | sed 's|^|../../../../|' \
  > build/filelist.f
cat "$B/eduSOC.cst" "$B/eduSOC.video_hdmi.cst" > build/lab_20_6.cst
(cd "$REPO" && cat $(top_sdc . lab_20_6)) > build/lab_20_6.sdc
make -s -C "$B" app APP=sprites_copper
python3 "$B/imem.INIT.py" "$B/sw_build/sprites_copper/sprites_copper.bin" build/imem.INIT.vh \
  "$(make -s -C "$B" --no-print-directory --eval 'print-imem: ; @echo $(IMEM_BYTES)' print-imem)"

[ "${1:-}" = prep ] && { echo "run-gowin.sh: build/ ready; now gw_sh run-gowin.tcl"; exit 0; }
${GW_SH:-gw_sh} run-gowin.tcl
