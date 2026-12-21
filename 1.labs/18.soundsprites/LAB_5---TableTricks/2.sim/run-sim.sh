#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 18, part 5: table tricks. JanusHDL (4-state) by default:
#   1. tb_tricks: each sine over a grid of phases (Verilator 2^20 of them,
#      JanusHDL 2^14)
#   2. tricks_check.py: every value against its formula; the spectrum
#   3. tb_lab_18_5: the chip, through the four sines and their errors
#
# env:  SIMS       default janushdl; verilator, or both
#       RTL        a changed copy of a file, in its place (a planted bug)
#       JHDL, VERILATOR   default jhdl, verilator
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
REPO=$(cd ../../../.. && pwd)
SIMS=${SIMS:-janushdl}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
. "$REPO/5.sim/jhdl-flags.sh"

G=$REPO/1.labs/18.soundsprites/LAB_5---TableTricks/1.gowin
M=$REPO/5.sim/0.models
I2S=$REPO/1.labs/14.I2S_master
# the chip's files: the Gowin project's list
mapfile -t RTLS < <(grep -o 'path="[^"]*\.sv"' "$G/lab_18_5.gprj" | cut -d'"' -f2 | sed "s|^|$G/|")
for f in ${RTL:-}; do
  for i in "${!RTLS[@]}"; do
    [ "$(basename "${RTLS[$i]}")" = "$(basename "$f")" ] && RTLS[$i]=$(realpath "$f")
  done
done
SINES=()
for f in "${RTLS[@]}"; do
  case $f in */tables_pkg.sv | */sine_*.sv) SINES+=("$f") ;; esac
done

OUT=${OUT:-$SIM/output}
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

run() {  # run <simulator> <bench> <files...>
  local s=$1 tb=$2
  shift 2
  if [ "$s" = janushdl ]; then
    echo "== sim: $tb, JanusHDL ${JHDL_FLAGS[*]}"
    "$JHDL" --top "$tb" "${JHDL_FLAGS[@]}" --timescale 1ns/1ps --sv-lib ./libmodels.so $([ "$tb" = tb_tricks ] && echo "-gLOG2_NS=14 -gKBIN=1021") "$@" \
      > "$tb.$s.log" 2>&1 || true
  else
    echo "== sim: $tb, Verilator"
    "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal -Wno-lint -Wno-style --top-module "$tb" \
      --x-assign unique --x-initial unique --Mdir "obj_$tb" -o Vtb "$@" "$M/i2s_wav.cpp" \
      > "$tb.build.log" 2>&1 || { echo "build failed: $OUT/$tb.build.log"; exit 1; }
    "obj_$tb/Vtb" +verilator+rand+reset+2 +verilator+seed+1 > "$tb.$s.log" 2>&1 || true
  fi
  grep -E '^(tb_|PASS|FAIL|ERROR|error)|rror:' "$tb.$s.log" | head -20 || true
  grep -q '^PASS' "$tb.$s.log" || rc=1
}

rc=0
g++ -shared -fPIC -O2 -o libmodels.so "$M/i2s_wav.cpp"
for s in $SIMS; do
  run "$s" tb_tricks "${SINES[@]}" "$M/i2s_wav.sv" "$SIM/tb_tricks.sv"
  python3 -B "$SIM/tricks_check.py" tricks.txt || rc=1
  run "$s" tb_lab_18_5 "$M/gowin_prims.sv" "${RTLS[@]}" "$M/i2s_rx.sv" "$M/i2s_wav.sv" "$I2S/2.sim/i2s_check.sv" \
    "$SIM/tb_lab_18_5.sv"
done

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
