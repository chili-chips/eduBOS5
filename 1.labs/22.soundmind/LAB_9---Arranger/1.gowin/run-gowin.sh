#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Build lab 22, step 9 (lab_22_9: step 7 with 32 wave-table voices)
# with Gowin EDA, in two steps:
#
#   bash run-gowin.sh prep    in Linux (WSL): the file list, the constraints,
#                             the firmware in IMEM (python3, the RISC-V gcc)
#   gw_sh run-gowin.tcl       then Gowin, in this folder (Windows: gw_sh.exe)
#
# or both at once where gw_sh and python3 are on one PATH: bash run-gowin.sh.
# Into build/: filelist.f (sources.sh's list, top_rtl arranger_lab22_9), lab_22_9.cst
# (eduSOC.cst and its HDMI pins), lab_22_9.sdc (top_sdc lab_22_9:
# eduSOC's), imem.INIT.vh (arranger.c, the firmware IMEM
# starts with; APP=<name> for another 4.sw/examples program).

set -eu
cd "$(dirname "$0")"
REPO=$(cd ../../../.. && pwd)
B=$REPO/6.build
. "$B/hw_build.lint/sources.sh"
mkdir -p build

(cd "$REPO" && top_rtl 2.rtl arranger_lab22_9) | tr ' ' '\n' | grep . | sed 's|^|../../../../|' \
  > build/filelist.f
cat "$B/eduSOC.cst" "$B/eduSOC.video_hdmi.cst" > build/lab_22_9.cst
(cd "$REPO" && cat $(top_sdc . lab_22_9)) > build/lab_22_9.sdc
make -s -C "$B" app APP=${APP:-arranger}
python3 "$B/imem.INIT.py" "$B/sw_build/${APP:-arranger}/${APP:-arranger}.bin" build/imem.INIT.vh \
  "$(make -s -C "$B" --no-print-directory --eval 'print-imem: ; @echo $(IMEM_BYTES)' print-imem)"

[ "${1:-}" = prep ] && { echo "run-gowin.sh: build/ ready; now gw_sh run-gowin.tcl"; exit 0; }
${GW_SH:-gw_sh} run-gowin.tcl
