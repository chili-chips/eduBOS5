#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The RTC bench (tb_rtc.sv): rtc.sv through its CSR ports, every clock against
# the exact time. JanusHDL (the primary; 4-state, --strict, --xprop merge),
# Icarus (after sv2v) and Verilator (the backup).
#
# usage: [SEED=<n>|off] [SIMS="janushdl icarus verilator"] bash run-rtc.sh
#   SEED  the random loads and reads, and in Verilator the random start values
#         of the registers (default: a random seed, printed); off: seed 1,
#         registers at 0
#   SIMS  the simulators (default "janushdl icarus"); one listed but not on
#         PATH fails the run, but Icarus is skipped, said so
# Exits 1 if a simulator that runs does not end in the PASS line, or if none runs.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$HERE/../.." && pwd)
. "$R/6.build/hw_build.lint/sources.sh"
. "$HERE/../jhdl-flags.sh"
SRC=($(edusoc_pkg_rtl "$R/2.rtl") $(csr_pkg_rtl "$R/2.rtl") "$R/2.rtl/1.lib/rtc.sv" "$HERE/tb_rtc.sv")
SIMS=${SIMS:-janushdl icarus}
SEED=${SEED:-$((RANDOM + 1))}
S=$SEED
VSEED=(+verilator+rand+reset+2 "+verilator+seed+$SEED")
[ "$SEED" = off ] && S=1 && VSEED=()
echo "SEED=$SEED"
W=$(mktemp -d "${TMPDIR:-/tmp}/rtc_edusoc.XXXX")
# the work folder goes when the run passes; when it fails or is stopped, it
# stays and its path is printed
PASSED=0
trap '[ $PASSED = 1 ] && rm -rf "$W" || echo "work folder kept: $W"' EXIT
trap 'echo; echo "run-rtc: stopped"; exit 130' INT TERM
cd "$W"
fails=0
ran=0

use() {  # simulator, its commands: listed in SIMS and all on PATH
  local s=$1 t
  case " $SIMS " in *" $s "*) ;; *) return 1 ;; esac
  shift
  for t; do
    command -v "$t" > /dev/null && continue
    if [ $s = icarus ]; then echo "== $s: skipped, $t not found"; else
      echo "FAIL: $s: $t not found"; fails=$((fails + 1)); fi
    return 1
  done
  ran=$((ran + 1))
}

sim() {  # name, command: a pass is the PASS line and no error
  local n=$1 rc=0
  shift
  echo "== $n"
  timeout 600 "$@" > $n.out 2>&1 || rc=$?
  grep -aE '^(PASS|FAIL)|error' $n.out | head -25 || true
  if [ $rc != 0 ] || ! grep -aq '^PASS: ' $n.out || grep -aqE '%(Error|Fatal)' $n.out; then
    echo "FAIL: $n (exit $rc), see $W/$n.out"
    fails=$((fails + 1))
  fi
}

if use janushdl jhdl; then
  sim janushdl jhdl --top tb_rtc --timescale 1ns/10ps "${JHDL_FLAGS[@]}" --seed "$S" \
    "+SEED=$S" "${SRC[@]}"
fi

if use icarus iverilog vvp sv2v; then
  if sv2v "${SRC[@]}" > all.v 2> sv2v.log &&
    echo "+timescale+1ns/10ps" > timescale.cf &&
    iverilog -g2012 -c timescale.cf -s tb_rtc -o ivl.vvp all.v > ivl.log 2>&1; then
    sim icarus vvp -n ivl.vvp "+SEED=$S"
  else
    echo "FAIL: the Icarus build, see $W/sv2v.log, $W/ivl.log"; fails=$((fails + 1))
  fi
fi

if use verilator verilator; then
  if verilator --cc --exe --build --prefix Vtb --timing --timescale 1ns/10ps -Wno-fatal -Wno-lint \
    -Wno-style --top-module tb_rtc -Mdir vl "${SRC[@]}" "$R/5.sim/1.core/vmain.cpp" > vl.log 2>&1; then
    sim verilator ./vl/Vtb "${VSEED[@]}" "+SEED=$S"
  else
    echo "FAIL: the Verilator build, see $W/vl.log"; fails=$((fails + 1))
  fi
fi

[ $ran -gt 0 ] || { echo "run-rtc: no simulator in SIMS on PATH"; exit 1; }
echo "run-rtc: $fails failed"
[ $fails = 0 ]
PASSED=1

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
