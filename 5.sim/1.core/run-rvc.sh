#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# eduBOS5 with PLUS_RVC (tb_rvc.sv): 16-bit and 32-bit instructions at any
# halfword, jumps, a trap and mret at 2-mod-4 addresses, and the clocks
# they take (a late IMEM word at random, IMEM_WAIT: one clock more per
# clock it waits), in JanusHDL (the primary, --xprop merge), Icarus Verilog (after
# sv2v) and Verilator (the backup). The 3-state core: PLUS_RVC needs it.
#
# usage: [SIMS="<sims>"] bash run-rvc.sh
#   SIMS  the simulators to run: janushdl, icarus, verilator (default all
#         three); one listed but not on PATH fails the run, but Icarus is
#         skipped, said so
# Exits 1 if a run fails to build or run, or does not print PASS.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
C=$HERE/../../2.rtl/2.eduBOS5
SRC=("$C"/edubos5_pkg.sv "$C"/edubos5_rf.sv "$C"/edubos5_alu.sv "$C"/edubos5.sv "$HERE"/tb_rvc.sv)
SIMS=${SIMS:-janushdl icarus verilator}
JHDL=${JHDL:-jhdl}
. "$HERE/../jhdl-flags.sh"
W=$(mktemp -d "${TMPDIR:-/tmp}/rvc_edubos5.XXXX")
# the work folder goes when the run passes; when it fails or is stopped, it
# stays and its path is printed
PASSED=0
trap '[ $PASSED = 1 ] && rm -rf "$W" || echo "work folder kept: $W"' EXIT
trap 'echo; echo "run-rvc: stopped"; exit 130' INT TERM
cd "$W"
fails=0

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
}

show() {  # output: its PASS or FAIL lines; no PASS is a fail
  grep -E '^(PASS|FAIL)' $1 || true
  if ! grep -q '^PASS' $1; then
    echo "FAIL: see $W/$1"
    fails=$((fails + 1))
  fi
}

# RVFI on: the bench times the instructions by their retirement
if use janushdl "$JHDL"; then
  echo "== JanusHDL"
  "$JHDL" --top tb_rvc --timescale 1ns/10ps "${JHDL_FLAGS[@]}" +define+RISCV_FORMAL \
    "${SRC[@]}" > jh.out 2>&1 || true
  show jh.out
fi

# no `timescale in the sources: the simulator command line gives it
if use icarus iverilog vvp sv2v; then
  echo "== Icarus"
  sv2v -DRISCV_FORMAL "${SRC[@]}" > all.v
  echo "+timescale+1ns/10ps" > timescale.cf
  iverilog -g2012 -c timescale.cf -o ivl.vvp all.v
  vvp -n ivl.vvp > ivl.out 2>&1 || true
  show ivl.out
fi

if use verilator verilator; then
  echo "== Verilator"
  verilator --binary --timing --timescale 1ns/10ps -Wno-fatal -Wno-lint -Wno-style \
    -DRISCV_FORMAL --top-module tb_rvc -Mdir vl "${SRC[@]}" > vl.log 2>&1
  ./vl/Vtb_rvc > vl.out 2>&1 || true
  show vl.out
fi
echo "run-rvc: $fails runs failed"
[ $fails = 0 ]
PASSED=1

# -----------------------------------------------------------------------------
# Project:     eduBOS5
# Description: RISC-V CPU for teaching and FPGA SoCs
# Version:     1.0
# Date:        Dec 29, 2026
# -----------------------------------------------------------------------------
