#!/bin/bash
#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# eduSOC (HDMI) with FemtoRV, the bonus core, with open-source tools only
# (Yosys, nextpnr, Apicula): bash run-apicula.sh. CPU=edubos5: with eduBOS5,
# to compare. The bitstream: build/<cpu>/eduSOC_top.fs, load it with
# openFPGALoader -b tangnano20k build/<cpu>/eduSOC_top.fs
#
# The files, pins and timing are 6.build's (make filelist CPU=...), as the
# Gowin EDA build takes them; run-apicula.sh reads them from a Gowin
# project, so this writes one: build/<cpu>/eduSOC.gprj
#==========================================================================
set -euo pipefail
cd "$(dirname "$0")"
REPO=$(git rev-parse --show-toplevel)
CPU=${CPU:-femtorv}
OUT=build/$CPU
GW=$REPO/6.build/top_build.GowinEDA/hw_build
make -s -C "$REPO/6.build" filelist CPU="$CPU"
mkdir -p "$OUT"

# the project: each path relative to its folder, as Gowin writes them
rel() { realpath -m --relative-to="$OUT" "$1"; }
{
  echo '<Project><FileList>'
  while read -r f; do
    [ -n "$f" ] && echo "<File path=\"$(rel "$REPO/6.build/$f")\" type=\"file.verilog\" enable=\"1\"/>"
  done < "$GW/filelist.f"
  echo "<File path=\"$(rel "$GW/eduSOC.cst")\" type=\"file.cst\" enable=\"1\"/>"
  echo "<File path=\"$(rel "$GW/eduSOC.sdc")\" type=\"file.sdc\" enable=\"1\"/>"
  echo '</FileList></Project>'
} > "$OUT/eduSOC.gprj"

# FemtoRV uses signals above their declarations (IEEE 1800-2023 6.5):
# slang takes it with --allow-use-before-declare, for FemtoRV's build only
[ "$CPU" = femtorv ] && export SLANG_OPTS="--allow-use-before-declare"
export INC="$REPO/6.build/sw_build"
exec bash "$REPO/6.build/top_build.Apicula/run-apicula.sh" "$OUT/eduSOC.gprj" eduSOC_top "$OUT"
