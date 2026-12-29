#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Build lab 19, part 8 with part 11's small OPL3 in the card, with Gowin
# EDA. Part 8's build, its sources with the chip swapped, in two steps:
#
#   bash run-gowin.sh prep    in Linux (WSL): the file list, the constraints,
#                             the firmware in IMEM (python3, the RISC-V gcc)
#   gw_sh run-gowin.tcl       then Gowin, in this folder (Windows: gw_sh.exe)
#
# or both at once where gw_sh and python3 are on one PATH: bash run-gowin.sh.
# Into build/: filelist.f (part 8's list, the chip swapped as in
# 2.sim/run-sb.sh), lab_19_8.cst, lab_19_8.sdc, imem.INIT.vh: as part 8's.

set -eu
cd "$(dirname "$0")"
REPO=$(cd ../../../.. && pwd)
B=$REPO/6.build
. "$B/hw_build.lint/sources.sh"
mkdir -p build

# part 8's list; part 7's chip out, the small chip in, after its package
S=../../../../1.labs/19.soundblaster/0.common/opl3-small
(cd "$REPO" && top_rtl 2.rtl sb_lab8) | tr ' ' '\n' | grep . | sed 's|^|../../../../|' |
  while IFS= read -r f; do
    case $f in
      */0.common/opl3/opl3_regs_pkg.sv)
        printf '%s\n' "$f" $S/opl3s_pkg.sv $S/opl3s_sdp.sv $S/opl3s_regs.sv $S/opl3s_op.sv \
          $S/opl3s_mix.sv ;;
      */0.common/opl3/opl3.sv) echo $S/opl3.sv ;;
      */0.common/opl3/opl3_strobes.sv | */0.common/opl3/opl3_phase.sv | \
        */0.common/opl3/opl3_wave.sv | */0.common/opl3/opl3_env.sv | \
        */0.common/opl3/opl3_rhythm.sv | */0.common/opl3/opl3_operator.sv | \
        */0.common/opl3/opl3_op_regs.sv | */0.common/opl3/opl3_mix.sv) ;;
      *) echo "$f" ;;
    esac
  done > build/filelist.f
cat "$B/eduSOC.cst" "$B/eduSOC.video_hdmi.cst" > build/lab_19_8.cst
(cd "$REPO" && cat $(top_sdc . lab_19_8)) > build/lab_19_8.sdc
make -s -C "$B" app APP=sb_player
python3 "$B/imem.INIT.py" "$B/sw_build/sb_player/sb_player.bin" build/imem.INIT.vh \
  "$(make -s -C "$B" --no-print-directory --eval 'print-imem: ; @echo $(IMEM_BYTES)' print-imem)"

[ "${1:-}" = prep ] && { echo "run-gowin.sh: build/ ready; now gw_sh run-gowin.tcl"; exit 0; }
${GW_SH:-gw_sh} run-gowin.tcl
