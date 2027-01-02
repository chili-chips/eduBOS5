#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The illegal store bench (tb_illegal_store.sv): eduSOC's CPU on its fabric;
# a store with an illegal funct3 makes no bus cycle, so the next store is
# written and the next load gets its own word. JanusHDL (the primary;
# 4-state, --strict, --xprop merge), Icarus (after sv2v) and Verilator (the
# backup).
#
# usage: [SEED=<n>|off] [SIMS="janushdl icarus verilator"] bash run-illegal-store.sh
#   SEED  the memory's random answer times (default: a random seed,
#         printed); off: seed 1
#   SIMS  the simulators (default "janushdl icarus"); one listed but not on
#         PATH fails the run, but Icarus is skipped, said so
# Exits 1 if a simulator that runs does not end in the PASS line, or if none runs.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$HERE/../.." && pwd)
. "$HERE/../jhdl-flags.sh"
C=$R/2.rtl/2.eduBOS5
E=$R/2.rtl/3.eduSOC
SRC=("$E/soc_pkg.sv" "$E/soc_if.sv" "$C/edubos5_pkg.sv" "$C/imem.sv" "$E/icache.sv"
     "$C/edubos5_rf.sv" "$C/edubos5_alu.sv" "$C/edubos5.sv" "$E/soc_cpu.EDUBOS5.sv"
     "$E/soc_fabric.sv" "$HERE/tb_illegal_store.sv")
SIMS=${SIMS:-janushdl icarus}
SEED=${SEED:-$((RANDOM + 1))}
S=$SEED
[ "$SEED" = off ] && S=1
echo "SEED=$SEED"
W=$(mktemp -d "${TMPDIR:-/tmp}/illegal_store_edusoc.XXXX")
# the work folder goes when the run passes; when it fails or is stopped, it
# stays and its path is printed
PASSED=0
trap '[ $PASSED = 1 ] && rm -rf "$W" || echo "work folder kept: $W"' EXIT
trap 'echo; echo "run-illegal-store: stopped"; exit 130' INT TERM
cd "$W"
# IMEM's initial value: none, the bench writes the program (imem.sv includes it)
echo "// tb_illegal_store: IMEM starts empty" > imem.INIT.vh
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
  grep -aE '^(PASS|FAIL|ERROR)' $n.out | head -25 || true
  if [ $rc != 0 ] || ! grep -aq '^PASS: ' $n.out || grep -aqE '%(Error|Fatal)' $n.out; then
    echo "FAIL: $n (exit $rc), see $W/$n.out"
    fails=$((fails + 1))
  fi
}

if use janushdl jhdl; then
  sim janushdl jhdl --top tb_illegal_store --timescale 1ns/10ps "${JHDL_FLAGS[@]}" --seed "$S" \
    "+incdir+$W" "${SRC[@]}"
fi

if use icarus iverilog vvp sv2v; then
  if sv2v "-I$W" "${SRC[@]}" > all.v 2> sv2v.log &&
    echo "+timescale+1ns/10ps" > timescale.cf &&
    iverilog -g2012 -c timescale.cf -s tb_illegal_store -o ivl.vvp all.v > ivl.log 2>&1; then
    sim icarus vvp -n ivl.vvp "+seed=$S"
  else
    echo "FAIL: the Icarus build, see $W/sv2v.log, $W/ivl.log"; fails=$((fails + 1))
  fi
fi

if use verilator verilator; then
  if verilator --binary --timing --timescale 1ns/10ps -Wno-fatal -Wno-lint -Wno-style \
    "-I$W" --top-module tb_illegal_store -Mdir vl "${SRC[@]}" > vl.log 2>&1; then
    sim verilator ./vl/Vtb_illegal_store "+verilator+seed+$S"
  else
    echo "FAIL: the Verilator build, see $W/vl.log"; fails=$((fails + 1))
  fi
fi

[ $ran -gt 0 ] || { echo "run-illegal-store: no simulator in SIMS on PATH"; exit 1; }
echo "run-illegal-store: $fails failed"
[ $fails = 0 ]
PASSED=1

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
