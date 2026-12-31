#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# halt / halted test of eduBOS5 (tb_halt.sv): random programs, the core halted
# at random, against a core that never is. Both cores, and the 3-state core
# with USE_BRAMRF, each with a bus that answers stores at once or holds
# them at random (STORE_WAIT 0 and 1), and USE_MUL17 0 and 1; the 3-state
# core's IMEM answers late at random (IMEM_WAIT), as a cache miss:
# in JanusHDL (the primary; 4-state, --strict, --xprop merge) and in
# Verilator (the backup), with more programs (it is about 50 times faster
# here); on the 3-state core, both with the SVA checks (EDUBOS5_CHECK). Not in
# Icarus: it has no queue
# of structs, and sv2v no queues at all.
#
# usage: [N_PROG=<n>] [JHDL_PROG=<n>] [SEED=<n>|off] [SIMS="<sims>"]
#        [SIM_TIMEOUT=<s>] bash run-halt.sh
#   N_PROG       programs per configuration in Verilator (400); fewer miss the
#                rarest fault the bench is known to catch (exec_q dropped)
#   JHDL_PROG    programs per configuration in JanusHDL (10)
#   SEED         1 to 2147483647, or off (default: a random one, printed): the
#                programs, and in Verilator the random start values of the
#                registers (a missing reset shows); the same seed, the same
#                run. off: the registers start at 0, the programs of seed 1
#   SIMS         the simulators to run: janushdl, verilator (default
#                janushdl; add verilator for the backup); one listed but not
#                on PATH fails the run
#   SIM_TIMEOUT  seconds a simulation may take (600)
# Exits 1 if any configuration does not build, crashes, hangs, reports a
# failure or does not end in its PASS line. main() of the Verilator runs is
# vmain.cpp: the assertions go on after the reset (tb_halt.sv).
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
C=$HERE/../../2.rtl/2.eduBOS5
SRC=("$C"/edubos5_pkg.sv "$C"/edubos5_rf.sv "$C"/edubos5_alu.sv "$C"/edubos5.sv "$HERE"/tb_halt.sv)
N_PROG=${N_PROG:-400}
JHDL_PROG=${JHDL_PROG:-10}
JHDL=${JHDL:-jhdl}
. "$HERE/../jhdl-flags.sh"
SIMS=${SIMS:-janushdl}
SEED=${SEED:-$((RANDOM + 1))}
VSEED=(+verilator+rand+reset+2 "+verilator+seed+$SEED")
JSEED=(--seed "$SEED")
[ "$SEED" = off ] && VSEED=(+verilator+seed+1) && JSEED=(--seed 1)
echo "SEED=$SEED"
SIM_TIMEOUT=${SIM_TIMEOUT:-600}
W=$(mktemp -d "${TMPDIR:-/tmp}/halt_edubos5.XXXX")
# the work folder goes when the run passes; when it fails or is stopped, it
# stays and its path is printed
PASSED=0
trap '[ $PASSED = 1 ] && rm -rf "$W" || echo "work folder kept: $W"' EXIT
trap 'echo; echo "run-halt: stopped"; exit 130' INT TERM
cd "$W"
fails=0
runs=0

use() {  # simulator, its command: listed in SIMS and on PATH (else a failure)
  case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac
  command -v "$2" > /dev/null && return 0
  echo "FAIL: $1: $2 not found"
  fails=$((fails + 1))
  return 1
}

check() {  # output, exit status: a pass is exit 0, the bench's last line, no failure
  grep -E '^(PASS|FAIL)|^\[[0-9]+\] %|^%|error:' $1 | head -20 || true
  if [ $2 != 0 ] || ! grep -q -E '^PASS: .* 0 errors$' $1 || grep -q -E '^FAIL|%(Error|Fatal)' $1; then
    echo "FAIL: this configuration (exit $2, 124 = timeout), see $W/$1"
    fails=$((fails + 1))
  fi
}

if use janushdl "$JHDL"; then
  for cfg in 0:0 1:0 1:1; do
    en=${cfg%:*}
    rs=${cfg#*:}
    for sw in 0 1; do
      for m17 in 0 1; do
        echo "== JanusHDL, PLUS_3STG=$en USE_BRAMRF=$rs STORE_WAIT=$sw USE_MUL17=$m17 SEED=$SEED"
        t=jh_$en$rs$sw$m17
        jsva=()
        [ "$en" = 1 ] && jsva=(+define+EDUBOS5_CHECK)
        runs=$((runs + 1))
        rc=0
        timeout "$SIM_TIMEOUT" "$JHDL" --top tb_halt --timescale 1ns/10ps "${JHDL_FLAGS[@]}" \
          "${JSEED[@]}" "${jsva[@]}" +define+RISCV_FORMAL -gPLUS_3STG=$en -gUSE_BRAMRF=$rs -gSTORE_WAIT=$sw \
          -gUSE_MUL17=$m17 -gN_PROG="$JHDL_PROG" "${SRC[@]}" > $t.out 2>&1 || rc=$?
        check $t.out $rc
      done
    done
  done
fi
if use verilator verilator; then
  for cfg in 0:0 1:0 1:1; do  # PLUS_3STG:USE_BRAMRF
    en=${cfg%:*}
    rs=${cfg#*:}
    sva=""
    [ "$en" = 1 ] && sva="--assert -DEDUBOS5_CHECK"
    for sw in 0 1; do
      for m17 in 0 1; do
        echo "== Verilator, PLUS_3STG=$en USE_BRAMRF=$rs STORE_WAIT=$sw USE_MUL17=$m17 SEED=$SEED"
        t=vl_$en$rs$sw$m17
        runs=$((runs + 1))
        if ! verilator --cc --exe --build --prefix Vtb --timing $sva --timescale 1ns/10ps \
          -Wno-fatal -Wno-lint -Wno-style -DRISCV_FORMAL -GPLUS_3STG=$en -GUSE_BRAMRF=$rs \
          -GSTORE_WAIT=$sw -GUSE_MUL17=$m17 -GN_PROG="$N_PROG" --top-module tb_halt -Mdir $t \
          "${SRC[@]}" "$HERE"/vmain.cpp > $t.log 2>&1; then
          echo "FAIL: the build, see $W/$t.log"
          fails=$((fails + 1))
          continue
        fi
        rc=0
        timeout "$SIM_TIMEOUT" ./$t/Vtb "${VSEED[@]}" > $t.out 2>&1 || rc=$?
        check $t.out $rc
      done
    done
  done
fi
echo "run-halt: $fails of $runs configurations failed"
[ $fails = 0 ]
PASSED=1

# -----------------------------------------------------------------------------
# Project:     eduBOS5
# Description: RISC-V CPU for teaching and FPGA SoCs
# Version:     1.0
# Date:        Dec 2, 2026
# -----------------------------------------------------------------------------
