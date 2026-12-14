#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The machine timer bench (tb_mtimer.sv): mtimer.sv (eduSOC PLUS_RTOS) through
# its CSR ports, every clock against mtime >= mtimecmp. JanusHDL (the primary;
# 4-state, --strict, --xprop merge), Icarus (after sv2v) and Verilator (the
# backup).
#
# usage: [SEED=<n>|off] [SIMS="janushdl icarus verilator"] bash run-mtimer.sh
#   SEED  the random rearms and ticks, and in Verilator the random start values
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
SRC=($(csr_pkg_rtl "$R/2.rtl") "$R/2.rtl/3.eduSOC/mtimer.sv" "$HERE/tb_mtimer.sv")
SIMS=${SIMS:-janushdl icarus}
SEED=${SEED:-$((RANDOM + 1))}
S=$SEED
VSEED=(+verilator+rand+reset+2 "+verilator+seed+$SEED")
[ "$SEED" = off ] && S=1 && VSEED=()
echo "SEED=$SEED"
W=$(mktemp -d "${TMPDIR:-/tmp}/mtimer_edusoc.XXXX")
# the work folder goes when the run passes; when it fails or is stopped, it
# stays and its path is printed
PASSED=0
trap '[ $PASSED = 1 ] && rm -rf "$W" || echo "work folder kept: $W"' EXIT
trap 'echo; echo "run-mtimer: stopped"; exit 130' INT TERM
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
  sim janushdl jhdl --top tb_mtimer --timescale 1ns/10ps "${JHDL_FLAGS[@]}" --seed "$S" \
    "+SEED=$S" "${SRC[@]}"
fi

if use icarus iverilog vvp sv2v; then
  if sv2v "${SRC[@]}" > all.v 2> sv2v.log &&
    echo "+timescale+1ns/10ps" > timescale.cf &&
    iverilog -g2012 -c timescale.cf -s tb_mtimer -o ivl.vvp all.v > ivl.log 2>&1; then
    sim icarus vvp -n ivl.vvp "+SEED=$S"
  else
    echo "FAIL: the Icarus build, see $W/sv2v.log, $W/ivl.log"; fails=$((fails + 1))
  fi
fi

if use verilator verilator; then
  if verilator --cc --exe --build --prefix Vtb --timing --timescale 1ns/10ps -Wno-fatal -Wno-lint \
    -Wno-style --top-module tb_mtimer -Mdir vl "${SRC[@]}" "$R/5.sim/1.core/vmain.cpp" > vl.log 2>&1; then
    sim verilator ./vl/Vtb "${VSEED[@]}" "+SEED=$S"
  else
    echo "FAIL: the Verilator build, see $W/vl.log"; fails=$((fails + 1))
  fi
fi

[ $ran -gt 0 ] || { echo "run-mtimer: no simulator in SIMS on PATH"; exit 1; }
echo "run-mtimer: $fails failed"
[ $fails = 0 ]
PASSED=1

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
