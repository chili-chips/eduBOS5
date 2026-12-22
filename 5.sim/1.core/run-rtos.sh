#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# eduBOS5 with PLUS_RTOS (tb_rtos.sv): Zicsr, ecall, mret, wfi and the two
# interrupts, raised at random, in JanusHDL (the primary, --xprop merge),
# Icarus Verilog (after sv2v) and Verilator (the backup). Both pipelines, the
# 3-stage also with RF_SYNC_READ, and each with a bus that holds stores.
#
# usage: [SEED=<n>|off] [SIMS="<sims>"] bash run-rtos.sh
#   SEED  the random interrupt times (default: a random seed, printed);
#         off: seed 1
#   SIMS  the simulators to run: janushdl, icarus, verilator (default
#         "janushdl verilator"); one listed but not on PATH fails the run,
#         but Icarus is skipped, said so
# Exits 1 if a run fails to build or run, or does not print PASS.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
C=$HERE/../../2.rtl/2.eduBOS5
SRC=("$C"/edubos5_pkg.sv "$C"/edubos5_rf.sv "$C"/edubos5_alu.sv "$C"/edubos5.sv "$HERE"/tb_rtos.sv)
SIMS=${SIMS:-janushdl verilator}
JHDL=${JHDL:-jhdl}
. "$HERE/../jhdl-flags.sh"
SEED=${SEED:-$((RANDOM + 1))}
# off: the registers start at 0 here anyway; the seed only times the interrupts
[ "$SEED" = off ] && SEED=1
echo "SEED=$SEED"
W=$(mktemp -d "${TMPDIR:-/tmp}/rtos_edubos5.XXXX")
# the work folder goes when the run passes; when it fails or is stopped, it
# stays and its path is printed
PASSED=0
trap '[ $PASSED = 1 ] && rm -rf "$W" || echo "work folder kept: $W"' EXIT
trap 'echo; echo "run-rtos: stopped"; exit 130' INT TERM
cd "$W"
fails=0

# EN_WAIT4REGS:RF_SYNC_READ:STORE_WAIT
CFGS="0:0:0 1:0:0 1:1:0 0:0:1 1:0:1"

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

if use janushdl "$JHDL"; then
  for cfg in $CFGS; do
    IFS=: read -r en rs sw <<< "$cfg"
    echo "== JanusHDL, EN_WAIT4REGS=$en RF_SYNC_READ=$rs STORE_WAIT=$sw"
    "$JHDL" --top tb_rtos --timescale 1ns/10ps "${JHDL_FLAGS[@]}" --seed "$SEED" \
      -gEN_WAIT4REGS=$en -gRF_SYNC_READ=$rs -gSTORE_WAIT=$sw "${SRC[@]}" > jh_$en$rs$sw.out 2>&1 || true
    show jh_$en$rs$sw.out
  done
fi

# no `timescale in the sources: the simulator command line gives it
if use icarus iverilog vvp sv2v; then
  sv2v "${SRC[@]}" > all.v
  echo "+timescale+1ns/10ps" > timescale.cf
  for cfg in $CFGS; do
    IFS=: read -r en rs sw <<< "$cfg"
    echo "== Icarus, EN_WAIT4REGS=$en RF_SYNC_READ=$rs STORE_WAIT=$sw"
    iverilog -g2012 -c timescale.cf -P tb_rtos.EN_WAIT4REGS=$en -P tb_rtos.RF_SYNC_READ=$rs \
      -P tb_rtos.STORE_WAIT=$sw -o ivl_$en$rs$sw.vvp all.v
    vvp -n ivl_$en$rs$sw.vvp +seed=$SEED > ivl_$en$rs$sw.out 2>&1 || true
    show ivl_$en$rs$sw.out
  done
fi

if use verilator verilator; then
  for cfg in $CFGS; do
    IFS=: read -r en rs sw <<< "$cfg"
    echo "== Verilator, EN_WAIT4REGS=$en RF_SYNC_READ=$rs STORE_WAIT=$sw"
    verilator --binary --timing --timescale 1ns/10ps -Wno-fatal -Wno-lint -Wno-style \
      -GEN_WAIT4REGS=$en -GRF_SYNC_READ=$rs -GSTORE_WAIT=$sw --top-module tb_rtos \
      -Mdir vl_$en$rs$sw "${SRC[@]}" > vl_$en$rs$sw.log 2>&1
    ./vl_$en$rs$sw/Vtb_rtos "+verilator+seed+$SEED" > vl_$en$rs$sw.out 2>&1 || true
    show vl_$en$rs$sw.out
  done
fi
echo "run-rtos: $fails runs failed"
[ $fails = 0 ]
PASSED=1

# -----------------------------------------------------------------------------
# Project:     eduBOS5
# Description: RISC-V CPU for teaching and FPGA SoCs
# Version:     1.0
# Date:        Dec 14, 2026
# -----------------------------------------------------------------------------
