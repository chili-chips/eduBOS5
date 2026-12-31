#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# RV32M test of eduBOS5 (PLUS_HW_MUL=1, tb_muldiv.sv): all 8 M instructions on
# corner and random operands against a reference, and a fixed count of clocks
# per instruction (a clock that waits for a fetched word not counted: the
# 3-state core's IMEM answers late at random, IMEM_WAIT). Both cores, and
# the 3-state core with USE_BRAMRF, each
# with stores answered at once or held at random (STORE_WAIT 0 and 1) and
# with both multipliers (USE_MUL17 0 and 1): in JanusHDL (the primary;
# 4-state, --strict, --xprop merge) and in Verilator (the backup), which runs
# more random vectors (it is about 50 times faster here). Icarus (after sv2v)
# runs fewer vectors, with both multipliers.
#
# usage: [N_RAND=<n>] [IVL_RAND=<n>] [JHDL_RAND=<n>] [SIMS="<sims>"]
#        [SEED=<n>|off] [SIM_TIMEOUT=<s>]
#        bash run-muldiv.sh
#   N_RAND, IVL_RAND, JHDL_RAND  random vectors in Verilator (20000), Icarus
#                (500) and JanusHDL (200)
#   SEED         Verilator: the random start values of the registers (a missing
#                reset shows) and the random operands; JanusHDL: the operands
#                (default: a random seed, printed); off: the registers start at 0
#   SIMS         the simulators to run: janushdl, icarus, verilator (default
#                "janushdl icarus"; add verilator for the backup); one listed
#                but not on PATH fails the run, but Icarus is skipped, said so
#   SIM_TIMEOUT  seconds a simulation may take (1200)
# Exits 1 if any configuration does not build, crashes, hangs, reports a
# failure or does not end in its PASS line.
# Needs jhdl; iverilog/vvp with sv2v for the Icarus runs, verilator for the
# Verilator runs. main() of the Verilator runs is vmain.cpp: the assertions go
# on after the reset (tb_muldiv.sv).
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
C=$HERE/../../2.rtl/2.eduBOS5
SRC=("$C"/edubos5_pkg.sv "$C"/edubos5_rf.sv "$C"/edubos5_alu.sv "$C"/edubos5.sv "$HERE"/tb_muldiv.sv)
N_RAND=${N_RAND:-20000}
SIMS=${SIMS:-janushdl icarus}
JHDL=${JHDL:-jhdl}
. "$HERE/../jhdl-flags.sh"
SEED=${SEED:-$((RANDOM + 1))}
VSEED=(+verilator+rand+reset+2 "+verilator+seed+$SEED")
JSEED=(--seed "$SEED")
[ "$SEED" = off ] && VSEED=() && JSEED=(--seed 1)
echo "SEED=$SEED"
IVL_RAND=${IVL_RAND:-500}
JHDL_RAND=${JHDL_RAND:-200}
SIM_TIMEOUT=${SIM_TIMEOUT:-1200}
W=$(mktemp -d "${TMPDIR:-/tmp}/muldiv_edubos5.XXXX")
# the work folder goes when the run passes; when it fails or is stopped, it
# stays and its path is printed
PASSED=0
trap '[ $PASSED = 1 ] && rm -rf "$W" || echo "work folder kept: $W"' EXIT
trap 'echo; echo "run-muldiv: stopped"; exit 130' INT TERM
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

build_failed() {  # log
  echo "FAIL: the build, see $W/$1"
  fails=$((fails + 1))
}

sim() {  # log, command: a pass is exit 0, the bench's PASS line and no FAIL
  local out=$1 rc=0
  shift
  timeout "$SIM_TIMEOUT" "$@" > $out 2>&1 || rc=$?
  grep -E '^(funct3|reuse|PASS|FAIL)|error:' $out || true
  if [ $rc != 0 ] || ! grep -q -E '^PASS: .* 0 errors, ' $out || grep -q -E '^FAIL|%(Error|Fatal)' $out; then
    echo "FAIL: this configuration (exit $rc, 124 = timeout), see $W/$out"
    fails=$((fails + 1))
  fi
}

if use janushdl "$JHDL"; then
  for m17 in 0 1; do
    for cfg in 0:0 1:0 1:1; do  # PLUS_3STG:USE_BRAMRF
      en=${cfg%:*}
      rs=${cfg#*:}
      for sw in 0 1; do
        echo "== JanusHDL, PLUS_3STG=$en USE_BRAMRF=$rs STORE_WAIT=$sw USE_MUL17=$m17"
        t=jh_$en${rs}_${sw}_$m17
        sim $t.out "$JHDL" --top tb_muldiv --timescale 1ns/10ps "${JHDL_FLAGS[@]}" "${JSEED[@]}" \
          +define+RISCV_FORMAL -gPLUS_3STG=$en -gUSE_BRAMRF=$rs -gSTORE_WAIT=$sw \
          -gUSE_MUL17=$m17 -gN_RAND="$JHDL_RAND" "${SRC[@]}"
      done
    done
  done
fi

if use icarus iverilog vvp sv2v; then
  sv2v -DRISCV_FORMAL "${SRC[@]}" > all.v
  echo "+timescale+1ns/1ps" > timescale.cf
  for m17 in 0 1; do
    for cfg in 0:0 1:0 1:1; do  # PLUS_3STG:USE_BRAMRF
      en=${cfg%:*}
      rs=${cfg#*:}
      echo "== Icarus, PLUS_3STG=$en USE_BRAMRF=$rs USE_MUL17=$m17"
      t=ivl_$en${rs}_$m17
      if iverilog -g2012 -c timescale.cf -P tb_muldiv.PLUS_3STG=$en -P tb_muldiv.USE_BRAMRF=$rs \
        -P tb_muldiv.N_RAND="$IVL_RAND" -P tb_muldiv.USE_MUL17=$m17 \
        -s tb_muldiv -o $t.vvp all.v > $t.log 2>&1; then
        sim $t.out vvp -n $t.vvp
      else
        build_failed $t.log
      fi
    done
  done
fi

if use verilator verilator; then
  for m17 in 0 1; do
    for cfg in 0:0 1:0 1:1; do  # PLUS_3STG:USE_BRAMRF
      en=${cfg%:*}
      rs=${cfg#*:}
      for sw in 0 1; do
        echo "== Verilator, PLUS_3STG=$en USE_BRAMRF=$rs STORE_WAIT=$sw USE_MUL17=$m17"
        t=vl_$en${rs}_${sw}_$m17
        if verilator --cc --exe --build --prefix Vtb --timing --timescale 1ns/10ps -Wno-fatal \
          -Wno-lint -Wno-style -DRISCV_FORMAL -GPLUS_3STG=$en -GUSE_BRAMRF=$rs -GSTORE_WAIT=$sw -GUSE_MUL17=$m17 -GN_RAND="$N_RAND" \
          --top-module tb_muldiv -Mdir $t "${SRC[@]}" "$HERE"/vmain.cpp > $t.log 2>&1; then
          sim $t.out ./$t/Vtb "${VSEED[@]}"
        else
          build_failed $t.log
        fi
      done
    done
  done
fi
echo "run-muldiv: $fails configurations failed"
[ $fails = 0 ]
PASSED=1

# -----------------------------------------------------------------------------
# Project:     eduBOS5
# Description: RISC-V CPU for teaching and FPGA SoCs
# Version:     1.0
# Date:        Nov 23, 2026
# -----------------------------------------------------------------------------
