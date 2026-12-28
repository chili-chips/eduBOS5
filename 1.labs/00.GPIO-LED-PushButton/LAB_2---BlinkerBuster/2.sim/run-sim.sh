#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# GPIO lab 2, blinker buster, in JanusHDL (Verilator the backup):
#   1. lint of the chip, lab_2 (Verilator -Wall), as built: CLK_FROM_CNT 0
#      (1 is the crude way, on purpose: its reset is also asynchronous to
#      its clock, Verilator's SYNCASYNCNET)
#   2. the bench (tb_lab_2.sv): toggle, thermometer, S1 and S2, both ways
#
# env:  SIMS       the simulators: janushdl (default; 4-state, --strict,
#                  --xprop merge), verilator (the backup), or both:
#                  "janushdl verilator"
#       SEED       default 1; Verilator starts the registers at random values
#                  from it (a missing reset shows), JanusHDL at X
#       WAVES      1: also 2.sim/tb_lab_2.fst (not in git), from the first
#                  simulator of SIMS, and its WaveCrux session,
#                  2.sim/tb_lab_2.wavecrux (in git: open it in WaveCrux)
#       JHDL       default jhdl
#       VERILATOR  default verilator (also the lint)
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
REPO=$(cd ../../../.. && pwd)
SIMS=${SIMS:-janushdl}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
SEED=${SEED:-1}
WAVES=${WAVES:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
TOP=lab_2
TB=tb_lab_2

SRC=$LAB/1.gowin/src
RTL=("$SRC/$TOP.sv")

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

# 1. lint: an open output on purpose, .PIN (/*LINT:OK*/), waives its
# PINCONNECTEMPTY, and an NC_ (no-connect) signal its UNUSEDSIGNAL, as in
# run-lint-waivers.txt; any other finding fails
command -v "$VERILATOR" > /dev/null || { echo "LINT FAILED: $VERILATOR not found"; exit 1; }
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

# 2. the bench, both ways; WAVES: the FST of the clock enable (0)
rc=0
for c in 1 0; do
  w=$WAVES  # the FST from the first simulator of SIMS
  if has janushdl; then
    echo "== sim: $TB, JanusHDL --strict --xprop merge, CLK_FROM_CNT $c"
    "$JHDL" --top $TB --strict --xprop merge --timescale 1ns/1ps -gSEED="$SEED" -gCLK_FROM_CNT=$c \
      -gWAVES="$w" "${RTL[@]}" "$SIM/$TB.sv" 2>&1 | tee sim.jhdl.$c.log
    grep -q '^PASS' sim.jhdl.$c.log || rc=1
    w=0
  fi
  if has verilator; then
    echo "== sim: $TB, Verilator, CLK_FROM_CNT $c"
    "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module $TB \
      --x-assign unique --x-initial unique \
      $( [ "$w" = 1 ] && echo --trace-fst --trace-structs ) \
      -GSEED="$SEED" -GWAVES="$w" -GCLK_FROM_CNT=$c \
      --Mdir obj_dir.$c -o Vtb "${RTL[@]}" "$SIM/$TB.sv" \
      > build.$c.log 2>&1 || { echo "build failed: $OUT/build.$c.log"; exit 1; }
    obj_dir.$c/Vtb +verilator+rand+reset+2 +verilator+seed+"$SEED" 2>&1 | tee sim.$c.log
    grep -q '^PASS' sim.$c.log || rc=1
  fi

  if [ "$WAVES" = 1 ] && [ $c = 0 ] && [ $rc = 0 ]; then
    cp $TB.fst "$SIM/$TB.fst"  # beside its session, as the session names it
    python3 "$REPO/5.sim/5.wavecrux/wavecrux-session-lab.py" "$SIM/$TB.fst" "$SIM/$TB.wavecrux" --view-us 12 \
      $TB.clk_27:binary $TB.rst_btn:binary $TB.mode_btn:binary $TB.dut.srst_n:binary \
      $TB.dut.cnt:hexadecimal $TB.dut.g_enable.step:binary $TB.dut.leds:binary $TB.led_n:binary
  fi
done

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
