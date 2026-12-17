#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# CPU123 lab 16, a context switch, in JanusHDL (Verilator the backup):
#   0. the program (1.gowin/sw: start.S, regtest.S, main.c), compiled, when
#      the RISC-V GCC is found (CROSS as in 1.gowin/sw/build.sh): the bench
#      runs this build. Else the one in git, 1.gowin/src/prog_pkg.sv
#   1. the bench (tb_cpu123_lab16.sv) on lab 15's chip, as it is (its lint:
#      lab 15's run-sim.sh): three tasks, round robin; every instruction
#      and interrupt against the reference; every task back with its
#      registers; the console
#
# env:  SIMS       the simulators: janushdl (default; 4-state, --strict,
#                  --xprop merge), verilator (the backup), or both:
#                  "janushdl verilator"
#       SEED       default 1
#       WAVES      1: also 2.sim/tb_cpu123_lab16.fst (not in git), from the
#                  first simulator of SIMS, and its WaveCrux session,
#                  2.sim/tb_cpu123_lab16.wavecrux (in git: open it in WaveCrux)
#       JHDL       default jhdl
#       VERILATOR  default verilator
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
COMMON=$(cd ../.. && pwd)/0.common
REPO=$(cd ../../../.. && pwd)
SIMS=${SIMS:-janushdl}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
SEED=${SEED:-1}
WAVES=${WAVES:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
CROSS=${CROSS:-riscv-none-elf-}
TB=tb_cpu123_lab16

SRC15=$(cd ../../LAB_15---*/1.gowin/src && pwd)  # lab 15's chip
PROG=$LAB/1.gowin/src/prog_pkg.sv  # the program: the one in git, or step 0's build
MODELS=$REPO/5.sim/0.models/gowin_prims.sv

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

# 0. the program
if command -v "${CROSS}gcc" > /dev/null; then
  echo "== prog_pkg.sv from 1.gowin/sw, ${CROSS}gcc"
  CROSS=$CROSS bash "$LAB/1.gowin/sw/build.sh" "$OUT/prog_pkg.sv" > /dev/null
  words() { grep -oE "^ +32'h[0-9a-f]{8}" "$1"; }
  if diff -q <(words prog_pkg.sv) <(words "$PROG") > /dev/null; then
    echo "the same as 1.gowin/src/prog_pkg.sv"
  else
    echo "not the same as 1.gowin/src/prog_pkg.sv: another compiler, or the program changed"
    echo "(to update it: bash 1.gowin/sw/build.sh); the bench runs this build"
  fi
  PROG=$OUT/prog_pkg.sv
else
  echo "== prog_pkg.sv: no ${CROSS}gcc, the one in git"
fi
RTL=("$REPO/2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv" "$COMMON/cpu123_uart_tx.sv"
     "$SRC15/edubos5_pkg.sv" "$PROG"
     "$SRC15/cpu123_core.sv" "$SRC15/cpu123_mem.sv" "$SRC15/cpu123_lab15.sv")

# 1. the bench, in each simulator of SIMS
rc=0
w=$WAVES  # the FST from the first simulator of SIMS
if has janushdl; then
  echo "== sim: $TB, JanusHDL --strict --xprop merge"
  "$JHDL" --top $TB --strict --xprop merge --timescale 1ns/1ps -gSEED="$SEED" -gWAVES="$w" \
    "$MODELS" "$COMMON/rv32i_ref_pkg.sv" "${RTL[@]}" "$SIM/$TB.sv" 2>&1 | tee sim.jhdl.log
  grep -q '^PASS' sim.jhdl.log || rc=1
  w=0
fi
if has verilator; then
  echo "== sim: $TB, Verilator"
  "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module $TB \
    --x-assign unique --x-initial unique \
    $( [ "$w" = 1 ] && echo --trace-fst --trace-structs ) \
    -GSEED="$SEED" -GWAVES="$w" \
    --Mdir obj_dir -o Vtb "$MODELS" "$COMMON/rv32i_ref_pkg.sv" "${RTL[@]}" "$SIM/$TB.sv" \
    > build.log 2>&1 || { echo "build failed: $OUT/build.log"; exit 1; }
  obj_dir/Vtb +verilator+rand+reset+2 +verilator+seed+"$SEED" 2>&1 | tee sim.log
  grep -q '^PASS' sim.log || rc=1
fi

if [ "$WAVES" = 1 ] && [ $rc = 0 ]; then
  cp $TB.fst "$SIM/$TB.fst"  # beside its session, as the session names it
  python3 "$REPO/5.sim/5.wavecrux/wavecrux-session-lab.py" "$SIM/$TB.fst" "$SIM/$TB.wavecrux" \
    --from-us 60 --view-us 4 --riscv $TB.dut.clk,$TB.wave_insn,$TB.wave_valid,$TB.wave_pc \
    $TB.dut.clk:binary $TB.dut.u_core.state:unsignedDecimal \
    $TB.wave_pc:hexadecimal $TB.wave_insn:hexadecimal $TB.dut.u_core.retire:binary \
    $TB.dut.u_core.trap:binary $TB.dut.u_core.intr:binary $TB.dut.mtip:binary \
    $TB.dut.u_core.mepc:hexadecimal $TB.dut.u_core.mcause:hexadecimal \
    $TB.dut.u_core.rf_we:binary $TB.dut.u_core.rf_wdat:hexadecimal \
    $TB.dut.u_core.dmem_addr:hexadecimal $TB.dut.dmem_we:binary $TB.dut.dmem_wdat:hexadecimal \
    $TB.dut.led:binary $TB.cur:unsignedDecimal
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
