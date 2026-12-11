#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 7, UART, with Verilator:
#   1. lint of the chip, lab_7 (Verilator -Wall)
#   2. the bench (tb_lab_7.sv): a bit-accurate UART at 115200 baud, and
#      faster or slower by up to 4 %, into uart_rx; every bit of uart_tx
#      checked to the clock; framing errors, a glitch, the FIFO full and empty
#
# env:  SEED       default 1: the bytes, their timing and baud error;
#                  Verilator also starts the registers at random values from
#                  it (a missing reset shows)
#       WAVES      1: also tb_lab_7.fst, and its WaveCrux session
#                  2.sim/tb_lab_7.wavecrux (1.labs/wavecrux-session.py;
#                  fst2vcd, fstminer on PATH)
#       JHDL       1: also the bench in JanusHDL (jhdl 0.31 or later),
#                  4-state, --strict and --xprop merge
#       PICS       1: then draw the pictures of 0.doc from this run
#                  (draw-sim.py; Python 3 with matplotlib)
#       VERILATOR  default verilator
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
REPO=$(cd ../../.. && pwd)
VERILATOR=${VERILATOR:-verilator}
SEED=${SEED:-1}
WAVES=${WAVES:-0}
JHDL=${JHDL:-0}
PICS=${PICS:-0}

SRC=$LAB/1.gowin/src
RTL=("$SRC/lab_7_pkg.sv" "$REPO/2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv"
     "$REPO/2.rtl/1.lib/debounce.sv"
     "$REPO/1.labs/00.GPIO-LED-PushButton/LAB_3---PatternsAndButtons/1.gowin/src/button_press.sv"
     "$SRC/uart_rx.sv" "$SRC/uart_fifo.sv" "$SRC/uart_tx.sv" "$SRC/lab_7.sv")
MODELS=$REPO/5.sim/0.models/gowin_prims.sv  # rPLL: 108 MHz, lock after 1 us

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

# 1. lint: an open output on purpose, .PIN (/*LINT:OK*/), waives its
# PINCONNECTEMPTY; any other finding fails
echo "== lint: lab_7"
printf '`verilator_config\nlint_off -file "%s"\n' "$MODELS" > models.vlt
"$VERILATOR" --lint-only -Wall --timing --top-module lab_7 models.vlt "$MODELS" "${RTL[@]}" \
  > lint.log 2>&1 || true
found=0
while IFS= read -r l; do
  loc=$(echo "$l" | grep -oE '[^ :]+\.sv:[0-9]+' | head -1 || true)
  if [ -n "$loc" ] && echo "$l" | grep -q 'PINCONNECTEMPTY' &&
     sed -n "${loc##*:}p" "${loc%:*}" | grep -q 'LINT:OK'; then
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
echo "== sim: tb_lab_7, Verilator"
"$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_lab_7 \
  --x-assign unique --x-initial unique \
  $( [ "$WAVES" = 1 ] && echo --trace-fst ) -GSEED="$SEED" -GWAVES="$WAVES" \
  --Mdir obj_dir -o Vtb "$MODELS" "${RTL[@]}" "$SIM/tb_lab_7.sv" > build.log 2>&1 ||
  { echo "build failed: $OUT/build.log"; exit 1; }
obj_dir/Vtb +verilator+rand+reset+2 +verilator+seed+"$SEED" 2>&1 | tee sim.log
grep -q '^PASS' sim.log || rc=1

if [ "$JHDL" = 1 ]; then
  echo "== sim: tb_lab_7, JanusHDL --strict --xprop merge"
  mkdir -p jhdl
  (cd jhdl && jhdl --top tb_lab_7 --strict --xprop merge --timescale 1ns/1ps -gSEED="$SEED" \
    -gTRACE=0 -gWAVES=0 "$MODELS" "${RTL[@]}" "$SIM/tb_lab_7.sv" > sim.log 2>&1 || true)
  grep -E '^(BIT_CLKS|  |\+7|PASS|FAIL|ERROR)' jhdl/sim.log || tail -5 jhdl/sim.log
  grep -q '^PASS' jhdl/sim.log || rc=1
fi

if [ "$WAVES" = 1 ] && [ $rc = 0 ]; then
  python3 "$REPO/1.labs/wavecrux-session.py" uart "$OUT/tb_lab_7.fst" \
    "$SIM/tb_lab_7.wavecrux" || echo "no WaveCrux session (see above)"
fi

if [ "$PICS" = 1 ] && [ $rc = 0 ]; then
  python3 "$SIM/draw-sim.py" "$OUT" "$LAB/0.doc"
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
