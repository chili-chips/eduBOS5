#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# CPU123 lab 8, loads and stores, in JanusHDL
# (Verilator the backup):
#   0. prog_pkg.sv, the memory's start-up contents, is the program of
#      prog.S (when the RISC-V binutils are found: 0.common/make-mem.sh;
#      CROSS as there)
#   1. lint of the chip, cpu123_lab8 (Verilator -Wall)
#   2. the bench (tb_cpu123_lab8.sv): every instruction against the RV32I
#      reference (with its memory), every store's bytes, and the LEDs
#
# env:  SIMS       the simulators: janushdl (default; 4-state, --strict,
#                  --xprop merge), verilator (the backup), or both:
#                  "janushdl verilator"
#       SEED       default 1; Verilator starts the registers at random values
#                  from it (a missing reset shows), JanusHDL at X
#       WAVES      1: also 2.sim/tb_cpu123_lab8.fst (not in git), from the first
#                  simulator of SIMS, and its WaveCrux session,
#                  2.sim/tb_cpu123_lab8.wavecrux (in git: open it in WaveCrux)
#       PICS       1: then draw the pictures of 0.doc from this run
#                  (0.common/draw-wave.py; Python 3 with matplotlib; its
#                  wave.csv from the first simulator of SIMS)
#       JHDL       default jhdl
#       VERILATOR  default verilator (also the lint)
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
PICS=${PICS:-0}
CROSS=${CROSS:-riscv-none-elf-}
TOP=cpu123_lab8
TB=tb_cpu123_lab8

SRC=$LAB/1.gowin/src
RTL=("$REPO/2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv"
     "$SRC/edubos5_pkg.sv" "$SRC/prog_pkg.sv" "$SRC/cpu123_core.sv" "$SRC/cpu123_mem.sv"
     "$SRC/$TOP.sv")
MODELS=$REPO/5.sim/0.models/gowin_prims.sv  # rPLL (its frequency from its parameters), lock after 1 us

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

# 0. the memory's contents are the program
if command -v "${CROSS}as" > /dev/null; then
  echo "== prog_pkg.sv from prog.S"
  bash "$COMMON/make-mem.sh" "CPU123 lab 8" "$SRC/prog.S" prog_pkg.sv > /dev/null
  # the words, not the comments: another binutils prints its disassembly
  # its own way
  words() { grep -oE "^ +32'h[0-9a-f]{8}" "$1"; }
  if ! diff -q <(words prog_pkg.sv) <(words "$SRC/prog_pkg.sv") > /dev/null; then
    echo "prog_pkg.sv is not prog.S: run 0.common/make-mem.sh (see prog.S)"
    exit 1
  fi
  echo "same"
else
  echo "== prog_pkg.sv from prog.S: skipped, no ${CROSS}as"
fi

# 1. lint: an open output on purpose, .PIN (/*LINT:OK*/), waives its
# PINCONNECTEMPTY, and an NC_ (no-connect) signal its UNUSEDSIGNAL, as in
# run-lint-waivers.txt; any other finding fails
echo "== lint: $TOP"
printf '`verilator_config\nlint_off -file "%s"\n' "$MODELS" > models.vlt
"$VERILATOR" --lint-only -Wall --timing --top-module $TOP models.vlt "$MODELS" "${RTL[@]}" \
  > lint.log 2>&1 || true
found=0
while IFS= read -r l; do
  loc=$(echo "$l" | grep -oE '[^ :]+\.sv:[0-9]+' | head -1 || true)
  if [ -n "$loc" ] && echo "$l" | grep -q 'PINCONNECTEMPTY' &&
     sed -n "${loc##*:}p" "${loc%:*}" | grep -q 'LINT:OK'; then
    continue
  fi
  if echo "$l" | grep -qE "^%Warning-UNUSEDSIGNAL: .*'NC_[A-Za-z0-9_]+'"; then
    continue
  fi
  echo "$l"
  found=$((found + 1))
done < <(grep -E '^%(Warning|Error)' lint.log | grep -v '^%Error: Exiting' || true)
if [ $found -ne 0 ]; then
  echo "LINT FAILED: $found finding(s), $OUT/lint.log"
  exit 1
fi
echo "clean"

# 2. the bench, in each simulator of SIMS
rc=0
w=$WAVES  # the FST and wave.csv (PICS) from the first simulator of SIMS
t=$PICS
if has janushdl; then
  echo "== sim: $TB, JanusHDL --strict --xprop merge"
  "$JHDL" --top $TB --strict --xprop merge --timescale 1ns/1ps -gSEED="$SEED" -gTRACE="$t" \
    -gWAVES="$w" "$MODELS" "$COMMON/rv32i_ref_pkg.sv" "${RTL[@]}" "$SIM/$TB.sv" \
    2>&1 | tee sim.jhdl.log
  grep -q '^PASS' sim.jhdl.log || rc=1
  w=0
  t=0
fi
if has verilator; then
  echo "== sim: $TB, Verilator"
  "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module $TB \
    --x-assign unique --x-initial unique \
    $( [ "$w" = 1 ] && echo --trace-fst --trace-structs ) \
    -GSEED="$SEED" -GWAVES="$w" -GTRACE="$t" \
    --Mdir obj_dir -o Vtb "$MODELS" "$COMMON/rv32i_ref_pkg.sv" "${RTL[@]}" "$SIM/$TB.sv" \
    > build.log 2>&1 || { echo "build failed: $OUT/build.log"; exit 1; }
  obj_dir/Vtb +verilator+rand+reset+2 +verilator+seed+"$SEED" 2>&1 | tee sim.log
  grep -q '^PASS' sim.log || rc=1
fi

if [ "$WAVES" = 1 ] && [ $rc = 0 ]; then
  cp $TB.fst "$SIM/$TB.fst"  # beside its session, as the session names it
  python3 "$REPO/5.sim/5.wavecrux/wavecrux-session-lab.py" "$SIM/$TB.fst" "$SIM/$TB.wavecrux" \
    --from-us 2 --view-us 1 --riscv $TB.dut.clk,$TB.wave_insn,$TB.wave_valid,$TB.wave_pc \
    $TB.dut.clk:binary $TB.dut.step:binary $TB.dut.u_core.state:unsignedDecimal \
    $TB.wave_pc:hexadecimal $TB.wave_insn:hexadecimal $TB.dut.u_core.ls_addr:hexadecimal \
    $TB.dut.dmem_addr:hexadecimal $TB.dut.dmem_we:binary $TB.dut.dmem_wdat:hexadecimal \
    $TB.dut.dmem_rdat:hexadecimal $TB.dut.u_core.retire:binary \
    $TB.dut.u_core.rf_we:binary $TB.dut.u_core.rf_wdat:hexadecimal $TB.led_n:binary
fi

if [ "$PICS" = 1 ] && [ $rc = 0 ]; then
  python3 "$COMMON/draw-wave.py" wave.csv "$LAB/0.doc/lab8-wave.png" \
    --title "Lab 8 in the bench: sw x1,9(x10), then lw x9,9(x10): two words each" \
    --clocks 54:62 --hex pc,instr,ls_addr,dmem_addr,dmem_wdat,dmem_rdat,rf_wdat --dec rd \
    --states state=FETCH_INSTR,FETCH_REGS,EXECUTE,MEM_HI,LOAD_WB --rom instr="$SRC/prog_pkg.sv"
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
