#!/bin/bash
#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 20, part 4, with open-source tools only (Yosys, nextpnr, Apicula):
# bash run-apicula.sh. The bitstream: build/lab_20_4.fs, load it with
# openFPGALoader -b tangnano20k build/lab_20_4.fs
#
# The files, pins, timing and firmware are the Gowin build's: run-gowin.sh
# prep writes them, this turns them into a Gowin project for
# run-apicula.sh, build/<top>.gprj. Parts 5 and 6 call it with their own
# folders: run-apicula.sh <gowin_dir> <top> <out_dir>.
#==========================================================================
set -euo pipefail
cd "$(dirname "$0")"
REPO=$(git rev-parse --show-toplevel)
G=$(realpath "${1:-../1.gowin}"); TOP=${2:-lab_20_4}; OUT=$(realpath -m "${3:-build}")
bash "$G/run-gowin.sh" prep
mkdir -p "$OUT"

# the project: each path relative to its folder, as Gowin writes them
rel() { realpath -m --relative-to="$OUT" "$1"; }
{
  echo '<Project><FileList>'
  while read -r f; do
    [ -n "$f" ] && echo "<File path=\"$(rel "$G/$f")\" type=\"file.verilog\" enable=\"1\"/>"
  done < "$G/build/filelist.f"
  echo "<File path=\"$(rel "$G/build/$TOP.cst")\" type=\"file.cst\" enable=\"1\"/>"
  echo "<File path=\"$(rel "$G/build/$TOP.sdc")\" type=\"file.sdc\" enable=\"1\"/>"
  echo '</FileList></Project>'
} > "$OUT/$TOP.gprj"

# build/ first, for its imem.INIT.vh; the font from sw_build
export INC="$G/build $REPO/6.build/sw_build"
exec bash "$REPO/6.build/top_build.Apicula/run-apicula.sh" "$OUT/$TOP.gprj" "$TOP" "$OUT"
