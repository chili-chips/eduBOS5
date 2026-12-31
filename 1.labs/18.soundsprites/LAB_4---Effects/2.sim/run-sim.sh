#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 18, part 4: the effects. JanusHDL (4-state) by default:
#   1. tb_effects: each effect alone, every sample against effects_model
#   2. effects_check.py: the echoes, the pitch, the room's decay, measured
#   3. tb_lab_18_4: the chip, through all four effects
#
# env:  SIMS       default janushdl; verilator, or both
#       FULL       1: the full run (hours in JanusHDL); 0: the short run,
#                  8500 samples of tb_effects, no effects_check.py, and the
#                  tune at 50 samples a unit. By default JanusHDL runs
#                  short, Verilator full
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

G=$REPO/1.labs/18.soundsprites/LAB_4---Effects/1.gowin
M=$REPO/5.sim/0.models
I2S=$REPO/1.labs/14.I2S_master
# the chip's files: the Gowin project's list
mapfile -t RTLS < <(grep -o 'path="[^"]*\.sv"' "$G/lab_18_4.gprj" | cut -d'"' -f2 | sed "s|^|$G/|")
for f in ${RTL:-}; do
  for i in "${!RTLS[@]}"; do
    [ "$(basename "${RTLS[$i]}")" = "$(basename "$f")" ] && RTLS[$i]=$(realpath "$f")
  done
done
EFFECTS=()
for f in "${RTLS[@]}"; do
  case $f in */delay_line.sv | */effect*.sv) EFFECTS+=("$f") ;; esac  # the .gprj's order: effects_pkg first
done

OUT=${OUT:-$SIM/output}
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

run() {  # run <simulator> <bench> <-G parameters...> -- <files...>
  local s=$1 tb=$2 p=()
  shift 2
  while [ "$1" != -- ]; do
    p+=("$1")
    shift
  done
  shift
  if [ "$s" = janushdl ]; then
    echo "== sim: $tb ${p[*]}, JanusHDL ${JHDL_FLAGS[*]}"
    "$JHDL" --top "$tb" "${JHDL_FLAGS[@]}" --timescale 1ns/1ps --sv-lib ./libmodels.so "${p[@]/#-G/-g}" "$@" \
      > "$tb.$s.log" 2>&1 || true
  else
    echo "== sim: $tb ${p[*]}, Verilator"
    "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal -Wno-lint -Wno-style --top-module "$tb" \
      --x-assign unique --x-initial unique --Mdir "obj_$tb" -o Vtb "${p[@]}" "$@" "$M/i2s_wav.cpp" \
      > "$tb.build.log" 2>&1 || { echo "build failed: $OUT/$tb.build.log"; exit 1; }
    "obj_$tb/Vtb" +verilator+rand+reset+2 +verilator+seed+1 > "$tb.$s.log" 2>&1 || true
  fi
  grep -E '^(tb_|PASS|FAIL|ERROR|error)|rror:' "$tb.$s.log" | head -20 || true
  grep -q '^PASS' "$tb.$s.log" || rc=1
}

rc=0
g++ -shared -fPIC -O2 -o libmodels.so "$M/i2s_wav.cpp"
for s in $SIMS; do
  full=${FULL:-}
  [ -n "$full" ] || { [ "$s" = janushdl ] && full=0 || full=1; }
  if [ "$full" = 1 ]; then
    knobs=()
    unit=800  # samples a unit of the tune; the board's is 3929
  else
    # the noise meets the tone's echo, so it still clips
    knobs=(-GCLICK=500 -GTONE=7500 -GNOISE=500 -GSILENCE=0)
    unit=50
  fi
  run "$s" tb_effects "${knobs[@]}" -- "${EFFECTS[@]}" "$SIM/effects_model.sv" "$M/i2s_wav.sv" "$SIM/tb_effects.sv"
  if [ "$full" = 1 ]; then
    python3 -B "$SIM/effects_check.py" effects.txt || rc=1
  fi
  run "$s" tb_lab_18_4 -GUNIT_SAMPLES=$unit -- "$M/gowin_prims.sv" "${RTLS[@]}" "$M/i2s_rx.sv" "$M/i2s_wav.sv" \
    "$I2S/2.sim/i2s_check.sv" "$SIM/effects_model.sv" "$SIM/tb_lab_18_4.sv"
done

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
