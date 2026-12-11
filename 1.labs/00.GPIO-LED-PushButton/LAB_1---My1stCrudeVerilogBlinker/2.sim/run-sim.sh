#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# GPIO lab 1, the blinker, with Verilator:
#   1. lint of the chip, lab_1 (Verilator -Wall)
#   2. the bench (tb_lab_1.sv): toggle, thermometer, S1 and S2
#
# env:  SEED       Verilator starts the registers at random values from it
#                  (a missing reset shows); default 1
#       WAVES      1: also 2.sim/tb_lab_1.fst (not in git) and its WaveCrux session,
#                  2.sim/tb_lab_1.wavecrux (in git: open it in WaveCrux)
#       JHDL       1: also the bench in JanusHDL (jhdl), 4-state, --xprop merge
#       VERILATOR  default verilator
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
REPO=$(cd ../../../.. && pwd)
VERILATOR=${VERILATOR:-verilator}
SEED=${SEED:-1}
WAVES=${WAVES:-0}
JHDL=${JHDL:-0}
TOP=lab_1
TB=tb_lab_1

SRC=$LAB/1.gowin/src
RTL=("$SRC/$TOP.sv")

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

# 1. lint: an open output on purpose, .PIN (/*LINT:OK*/), waives its
# PINCONNECTEMPTY, and an NC_ (no-connect) signal its UNUSEDSIGNAL, as in
# run-lint-waivers.txt; any other finding fails
echo "== lint: $TOP"
"$VERILATOR" --lint-only -Wall --timing --top-module $TOP "${RTL[@]}" \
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

# 2. the bench
rc=0
echo "== sim: $TB, Verilator"
"$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module $TB \
  --x-assign unique --x-initial unique \
  $( [ "$WAVES" = 1 ] && echo --trace-fst --trace-structs ) \
  -GSEED="$SEED" -GWAVES="$WAVES" \
  --Mdir obj_dir -o Vtb "${RTL[@]}" "$SIM/$TB.sv" \
  > build.log 2>&1 || { echo "build failed: $OUT/build.log"; exit 1; }
obj_dir/Vtb +verilator+rand+reset+2 +verilator+seed+"$SEED" 2>&1 | tee sim.log
grep -q '^PASS' sim.log || rc=1

if [ "$WAVES" = 1 ] && [ $rc = 0 ]; then
  cp $TB.fst "$SIM/$TB.fst"  # beside its session, as the session names it
  python3 "$REPO/5.sim/5.wavecrux/wavecrux-session-lab.py" "$SIM/$TB.fst" "$SIM/$TB.wavecrux" --view-us 12 \
    $TB.clk_27:binary $TB.rst_btn:binary $TB.mode_btn:binary $TB.dut.srst:binary \
    $TB.dut.cnt:hexadecimal $TB.dut.strobe:binary $TB.dut.leds:binary $TB.led_n:binary
fi

if [ "$JHDL" = 1 ]; then
  echo "== sim: $TB, JanusHDL --strict --xprop merge"
  jhdl --top $TB --strict --xprop merge --timescale 1ns/1ps -gSEED="$SEED" \
    -gWAVES=0 "${RTL[@]}" "$SIM/$TB.sv" \
    > sim.jhdl.log 2>&1 || true
  grep -E '^(lab|PASS|FAIL|ERROR)' sim.jhdl.log || tail -4 sim.jhdl.log
  grep -q '^PASS' sim.jhdl.log || rc=1
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
