#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# eduBOS5 before reset acts, in 4-state and 2-state simulators: JanusHDL
# (the primary, --xprop merge), Icarus Verilog (after sv2v, as Icarus does
# not read `unique if`) and Verilator (the backup). Both cores, and the 3-state core with RF_SYNC_READ; `define
# RISCV_FORMAL (RVFI outputs on). Before the first clock the simulators
# differ (2.rtl/2.eduBOS5/README.md); after it, reset has acted in all: the
# last line of each run must show a known state and rvfi_valid=0.
#
# usage: [SEED=<n>|off] [SIMS="<sims>"] bash run-power-up.sh
#   SEED  Verilator: the random start values of the registers (default: a
#         random seed, printed); off: they start at 0. main() is vmain.cpp:
#         the assertions stay off, the run ends before the reset is
#         released.
#   SIMS  the simulators to run: janushdl, icarus, verilator (default
#         "janushdl icarus"; the backup: SIMS="janushdl icarus verilator" or
#         SIMS=verilator); one listed but not on PATH fails the run, but
#         Icarus is skipped, said so
# Exits 1 if a run fails to build or run, or its last line is not as above.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
C=$HERE/../../2.rtl/2.eduBOS5
SRC=("$C"/edubos5_pkg.sv "$C"/edubos5_rf.sv "$C"/edubos5_alu.sv "$C"/edubos5.sv "$HERE"/tb_power_up.sv)
SIMS=${SIMS:-janushdl icarus}
JHDL=${JHDL:-jhdl}
. "$HERE/../jhdl-flags.sh"
SEED=${SEED:-$((RANDOM + 1))}
VSEED=(+verilator+rand+reset+2 "+verilator+seed+$SEED")
[ "$SEED" = off ] && VSEED=()
echo "SEED=$SEED"
W=$(mktemp -d "${TMPDIR:-/tmp}/power_up_edubos5.XXXX")
# the work folder goes when the run passes; when it fails or is stopped, it
# stays and its path is printed
PASSED=0
trap '[ $PASSED = 1 ] && rm -rf "$W" || echo "work folder kept: $W"' EXIT
trap 'echo; echo "run-power-up: stopped"; exit 130' INT TERM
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

show() {  # output: its t= lines; the last one, after the first clock, is the verdict
  grep '^t=' $1 || true
  if ! grep '^t=' $1 | tail -1 | grep -q -E 'state=[01]+ rvfi_valid=0 '; then
    echo "FAIL: reset has not acted after the first clock, see $W/$1"
    fails=$((fails + 1))
  fi
}

if use janushdl "$JHDL"; then
  for cfg in 0:0 1:0 1:1; do
    en=${cfg%:*}
    rs=${cfg#*:}
    echo "== JanusHDL, EN_WAIT4REGS=$en RF_SYNC_READ=$rs"
    "$JHDL" --top tb_power_up --timescale 1ns/10ps "${JHDL_FLAGS[@]}" +define+RISCV_FORMAL \
      -gEN_WAIT4REGS=$en -gRF_SYNC_READ=$rs "${SRC[@]}" > jh_$en$rs.out 2>&1
    show jh_$en$rs.out
  done
fi

# no `timescale in the sources: the simulator command line gives it
if use icarus iverilog vvp sv2v; then
  sv2v -DRISCV_FORMAL "${SRC[@]}" > all.v
  echo "+timescale+1ns/10ps" > timescale.cf
  for cfg in 0:0 1:0 1:1; do  # EN_WAIT4REGS:RF_SYNC_READ
    en=${cfg%:*}
    rs=${cfg#*:}
    echo "== Icarus, EN_WAIT4REGS=$en RF_SYNC_READ=$rs"
    iverilog -g2012 -c timescale.cf -P tb_power_up.EN_WAIT4REGS=$en -P tb_power_up.RF_SYNC_READ=$rs \
      -o ivl_$en$rs.vvp all.v
    vvp -n ivl_$en$rs.vvp > ivl_$en$rs.out 2>&1
    show ivl_$en$rs.out
  done
fi

if use verilator verilator; then
  for cfg in 0:0 1:0 1:1; do
    en=${cfg%:*}
    rs=${cfg#*:}
    echo "== Verilator, EN_WAIT4REGS=$en RF_SYNC_READ=$rs"
    verilator --cc --exe --build --prefix Vtb --timing --timescale 1ns/10ps -Wno-fatal -Wno-lint \
      -Wno-style -DRISCV_FORMAL -GEN_WAIT4REGS=$en -GRF_SYNC_READ=$rs --top-module tb_power_up \
      -Mdir vl_$en$rs "${SRC[@]}" "$HERE"/vmain.cpp > vl_$en$rs.log 2>&1
    ./vl_$en$rs/Vtb "${VSEED[@]}" > vl_$en$rs.out 2>&1
    show vl_$en$rs.out
  done
fi
echo "run-power-up: $fails runs failed"
[ $fails = 0 ]
PASSED=1

# -----------------------------------------------------------------------------
# Project:     eduBOS5
# Description: RISC-V CPU for teaching and FPGA SoCs
# Version:     1.0
# Date:        Dec 4, 2026
# -----------------------------------------------------------------------------
