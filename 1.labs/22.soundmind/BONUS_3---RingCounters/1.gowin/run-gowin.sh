#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Build lab 22, bonus 3 (lab_22_b3: step 6's chip, its results in a queue)
# with Gowin EDA, in two steps:
#
#   bash run-gowin.sh prep    in Linux (WSL): the file list, the constraints,
#                             the firmware in IMEM (python3, the RISC-V gcc)
#   gw_sh run-gowin.tcl       then Gowin, in this folder (Windows: gw_sh.exe)
#
# or both at once where gw_sh and python3 are on one PATH: bash run-gowin.sh.
# Into build/: filelist.f (sources.sh's list, top_rtl mac_lab22_b3), lab_22_b3.cst
# (eduSOC.cst and its HDMI pins), lab_22_b3.sdc (top_sdc lab_22_b3:
# eduSOC's), imem.INIT.vh (fir_queue.c, the firmware IMEM
# starts with).

set -eu
cd "$(dirname "$0")"
REPO=$(cd ../../../.. && pwd)
B=$REPO/6.build
. "$B/hw_build.lint/sources.sh"
mkdir -p build

(cd "$REPO" && top_rtl 2.rtl mac_lab22_b3) | tr ' ' '\n' | grep . | sed 's|^|../../../../|' \
  > build/filelist.f
cat "$B/eduSOC.cst" "$B/eduSOC.video_hdmi.cst" > build/lab_22_b3.cst
(cd "$REPO" && cat $(top_sdc . lab_22_b3)) > build/lab_22_b3.sdc
make -s -C "$B" app APP=fir_queue
python3 "$B/imem.INIT.py" "$B/sw_build/fir_queue/fir_queue.bin" build/imem.INIT.vh \
  "$(make -s -C "$B" --no-print-directory --eval 'print-imem: ; @echo $(IMEM_BYTES)' print-imem)"

[ "${1:-}" = prep ] && { echo "run-gowin.sh: build/ ready; now gw_sh run-gowin.tcl"; exit 0; }
${GW_SH:-gw_sh} run-gowin.tcl
