#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# CPU123 lab 2, the instruction decoder, in JanusHDL
# (Verilator the backup):
#   1. lint of the chip, cpu123_lab2 (Verilator -Wall)
#   2. the bench (tb_cpu123_lab2.sv): the ROM against the assembler, the
#      decoder and the immediates against the RISC-V spec, and the LEDs
#
# env:  SIMS       the simulators: janushdl (default; 4-state, --strict,
#                  --xprop merge), verilator (the backup), or both:
#                  "janushdl verilator"
#       SEED       default 1; Verilator starts the registers at random values
#                  from it (a missing reset shows), JanusHDL at X
#       WAVES      1: also 2.sim/tb_cpu123_lab2.fst (not in git), from
#                  Verilator (run for it if SIMS lacks it: JanusHDL 0.38
#                  dumps the struct instr_decode as one vector, the session
#                  shows its members), and its WaveCrux session,
#                  2.sim/tb_cpu123_lab2.wavecrux (in git: open it in WaveCrux)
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
TOP=cpu123_lab2
TB=tb_cpu123_lab2

SRC=$LAB/1.gowin/src
RTL=("$REPO/2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv"
     "$SRC/edubos5_pkg.sv" "$SRC/ROM.sv" "$SRC/$TOP.sv")
MODELS=$REPO/5.sim/0.models/gowin_prims.sv  # rPLL (its frequency from its parameters), lock after 1 us

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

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
w=$WAVES  # the FST from Verilator (header); wave.csv (PICS) from the first of SIMS
t=$PICS
[ "$WAVES" = 1 ] && SIMS="$SIMS verilator"
if has janushdl; then
  echo "== sim: $TB, JanusHDL --strict --xprop merge"
  "$JHDL" --top $TB --strict --xprop merge --timescale 1ns/1ps -gSEED="$SEED" -gTRACE="$t" \
    -gWAVES=0 "$MODELS" "${RTL[@]}" "$SIM/$TB.sv" \
    2>&1 | tee sim.jhdl.log
  grep -q '^PASS' sim.jhdl.log || rc=1
  t=0
fi
if has verilator; then
  echo "== sim: $TB, Verilator"
  "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module $TB \
    --x-assign unique --x-initial unique \
    $( [ "$w" = 1 ] && echo --trace-fst --trace-structs ) \
    -GSEED="$SEED" -GWAVES="$w" -GTRACE="$t" \
    --Mdir obj_dir -o Vtb "$MODELS" "${RTL[@]}" "$SIM/$TB.sv" \
    > build.log 2>&1 || { echo "build failed: $OUT/build.log"; exit 1; }
  obj_dir/Vtb +verilator+rand+reset+2 +verilator+seed+"$SEED" 2>&1 | tee sim.log
  grep -q '^PASS' sim.log || rc=1
fi

if [ "$WAVES" = 1 ] && [ $rc = 0 ]; then
  cp $TB.fst "$SIM/$TB.fst"  # beside its session, as the session names it
  python3 "$REPO/5.sim/5.wavecrux/wavecrux-session-lab.py" "$SIM/$TB.fst" "$SIM/$TB.wavecrux" \
    --from-us 2 --view-us 1 --riscv $TB.dut.clk,$TB.wave_insn,$TB.wave_valid,$TB.wave_pc \
    $TB.dut.clk:binary $TB.dut.step:binary $TB.wave_pc:hexadecimal \
    $TB.wave_insn:hexadecimal $TB.dut.instr_decode.ALUREG:binary \
    $TB.dut.instr_decode.ALUIMM:binary $TB.dut.instr_decode.LOAD:binary \
    $TB.dut.instr_decode.STORE:binary $TB.dut.instr_decode.SYSTEM:binary $TB.dut.imm_iload:hexadecimal \
    $TB.dut.imm_store:hexadecimal $TB.dut.imm_brnch:hexadecimal $TB.dut.imm_jump:hexadecimal \
    $TB.led_n:binary
fi

if [ "$PICS" = 1 ] && [ $rc = 0 ]; then
  python3 "$COMMON/draw-wave.py" wave.csv "$LAB/0.doc/lab2-wave.png" \
    --title "Lab 2 in the bench: fetch and decode, one instruction a step" --clocks 1:10 \
    --hex pc,instr,imm_iload,imm_store \
    --asm instr="000000b3:add x1,x0,x0;00108093:addi x1,x1,1;0000a103:lw x2,0(x1);0020a023:sw x2,0(x1);00100073:ebreak"
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
