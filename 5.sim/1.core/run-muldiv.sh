#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# RV32M test of eduBOS5 (USE_HW_MUL=1, tb_muldiv.sv): all 8 M instructions on
# corner and random operands against a reference, and a fixed count of clocks
# per instruction. Both cores, and the 3-state core with RF_SYNC_READ, each
# with STORE_WAITS_RDY 0 and 1 and with both multipliers (MUL_33X33 0 and 1),
# in RTL (USE_DSP48E1=0): in JanusHDL (the primary; 4-state, --strict,
# --xprop merge) and in Verilator (the backup), which runs more random
# vectors (it is about 50 times faster here). Icarus (after sv2v) runs fewer
# vectors, with both RTL multipliers and, given AMD's simulation model, with
# the DSP48E1 primitive (USE_DSP48E1=1).
#
# usage: [N_RAND=<n>] [IVL_RAND=<n>] [JHDL_RAND=<n>] [SIMS="<sims>"]
#        [UNISIMS=<Vivado>/data/verilog/src] [SEED=<n>|off] [SIM_TIMEOUT=<s>]
#        bash run-muldiv.sh
#   N_RAND, IVL_RAND, JHDL_RAND  random vectors in Verilator (20000), Icarus
#                (500) and JanusHDL (200)
#   SEED         Verilator: the random start values of the registers (a missing
#                reset shows) and the random operands; JanusHDL: the operands
#                (default: a random seed, printed); off: the registers start at 0
#   SIMS         the simulators to run: janushdl, icarus, verilator (default
#                "janushdl icarus"; add verilator for the backup); one listed
#                but not on PATH fails the run, but Icarus is skipped, said so
#   UNISIMS      holds unisims/DSP48E1.v and glbl.v; default: from XILINX_VIVADO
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
UNISIMS=${UNISIMS:-${XILINX_VIVADO:+$XILINX_VIVADO/data/verilog/src}}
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
  for m33 in 0 1; do
    for cfg in 0:0 1:0 1:1; do  # EN_WAIT4REGS:RF_SYNC_READ
      en=${cfg%:*}
      rs=${cfg#*:}
      for sw in 0 1; do
        echo "== JanusHDL, EN_WAIT4REGS=$en RF_SYNC_READ=$rs STORE_WAIT=$sw MUL_33X33=$m33"
        t=jh_$en${rs}_${sw}_$m33
        sim $t.out "$JHDL" --top tb_muldiv --timescale 1ns/10ps "${JHDL_FLAGS[@]}" "${JSEED[@]}" \
          +define+RISCV_FORMAL -gEN_WAIT4REGS=$en -gRF_SYNC_READ=$rs -gSTORE_WAIT=$sw \
          -gMUL_33X33=$m33 -gN_RAND="$JHDL_RAND" "${SRC[@]}"
      done
    done
  done
fi

if use icarus iverilog vvp sv2v; then
  sv2v -DRISCV_FORMAL "${SRC[@]}" > all.v
  echo "+timescale+1ns/1ps" > timescale.cf
  MULS="0:0 0:1"  # USE_DSP48E1:MUL_33X33
  [ -n "$UNISIMS" ] && [ -f "$UNISIMS/unisims/DSP48E1.v" ] && MULS="$MULS 1:0"
  for mul in $MULS; do
    dsp=${mul%:*}
    m33=${mul#*:}
    for cfg in 0:0 1:0 1:1; do  # EN_WAIT4REGS:RF_SYNC_READ
      en=${cfg%:*}
      rs=${cfg#*:}
      echo "== Icarus, EN_WAIT4REGS=$en RF_SYNC_READ=$rs USE_DSP48E1=$dsp MUL_33X33=$m33"
      t=ivl_$en${rs}_$dsp$m33
      lib=()
      [ "$dsp" = 1 ] && lib=(-s glbl "$UNISIMS/unisims/DSP48E1.v" "$UNISIMS/glbl.v")
      if iverilog -g2012 -c timescale.cf -P tb_muldiv.EN_WAIT4REGS=$en -P tb_muldiv.RF_SYNC_READ=$rs \
        -P tb_muldiv.N_RAND="$IVL_RAND" -P tb_muldiv.USE_DSP48E1=$dsp -P tb_muldiv.MUL_33X33=$m33 \
        -s tb_muldiv -o $t.vvp all.v "${lib[@]}" > $t.log 2>&1; then
        sim $t.out vvp -n $t.vvp
      else
        build_failed $t.log
      fi
    done
  done
fi

if use verilator verilator; then
  for m33 in 0 1; do
    for cfg in 0:0 1:0 1:1; do  # EN_WAIT4REGS:RF_SYNC_READ
      en=${cfg%:*}
      rs=${cfg#*:}
      for sw in 0 1; do
        echo "== Verilator, EN_WAIT4REGS=$en RF_SYNC_READ=$rs STORE_WAIT=$sw MUL_33X33=$m33"
        t=vl_$en${rs}_${sw}_$m33
        if verilator --cc --exe --build --prefix Vtb --timing --timescale 1ns/10ps -Wno-fatal \
          -Wno-lint -Wno-style -DRISCV_FORMAL -GEN_WAIT4REGS=$en -GRF_SYNC_READ=$rs -GSTORE_WAIT=$sw -GMUL_33X33=$m33 -GN_RAND="$N_RAND" \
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
