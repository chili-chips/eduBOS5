#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# CPU123 lab 1, memory with preloaded patterns, in JanusHDL
# (Verilator the backup):
#   1. lint of the chip, cpu123_lab1 (Verilator -Wall)
#   2. the bench (tb_cpu123_lab1.sv): the clocks, the 32 patterns in order
#      on the LEDs, and S1
#
# env:  SIMS       the simulators: janushdl (default; 4-state, --strict,
#                  --xprop merge), verilator (the backup), or both:
#                  "janushdl verilator"
#       SEED       default 1; Verilator starts the registers at random values
#                  from it (a missing reset shows), JanusHDL at X
#       WAVES      1: also 2.sim/tb_cpu123_lab1.fst (not in git), from the first
#                  simulator of SIMS, and its WaveCrux session,
#                  2.sim/tb_cpu123_lab1.wavecrux (in git: open it in WaveCrux)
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
TOP=cpu123_lab1
TB=tb_cpu123_lab1

SRC=$LAB/1.gowin/src
RTL=("$SRC/ROM.sv" "$SRC/$TOP.sv")
# the Gowin IP: models of what its settings say (bfm/), Gowin's are not open
MODELS=("$SIM/bfm/Gowin_rPLL.sv" "$SIM/bfm/Gowin_CLKDIV.sv")

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

# 1. lint: an open output on purpose, .PIN (/*LINT:OK*/), waives its
# PINCONNECTEMPTY, and an NC_ (no-connect) signal its UNUSEDSIGNAL, as in
# run-lint-waivers.txt; any other finding fails
echo "== lint: $TOP"
printf '`verilator_config\nlint_off -file "%s"\n' "${MODELS[@]}" > models.vlt
"$VERILATOR" --lint-only -Wall --timing --top-module $TOP models.vlt "${MODELS[@]}" "${RTL[@]}" \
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
    -gWAVES="$w" "${MODELS[@]}" "${RTL[@]}" "$SIM/$TB.sv" \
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
    --Mdir obj_dir -o Vtb "${MODELS[@]}" "${RTL[@]}" "$SIM/$TB.sv" \
    > build.log 2>&1 || { echo "build failed: $OUT/build.log"; exit 1; }
  obj_dir/Vtb +verilator+rand+reset+2 +verilator+seed+"$SEED" 2>&1 | tee sim.log
  grep -q '^PASS' sim.log || rc=1
fi

if [ "$WAVES" = 1 ] && [ $rc = 0 ]; then
  cp $TB.fst "$SIM/$TB.fst"  # beside its session, as the session names it
  python3 "$REPO/5.sim/5.wavecrux/wavecrux-session-lab.py" "$SIM/$TB.fst" "$SIM/$TB.wavecrux" --view-us 20000 \
    $TB.clk_27:binary $TB.dut.clk_pll:binary $TB.dut.clk:binary $TB.dut.srst_n:binary \
    $TB.dut.cnt:hexadecimal $TB.dut.rom_addr:unsignedDecimal $TB.dut.pattern:binary \
    $TB.led_n:binary
fi

if [ "$PICS" = 1 ] && [ $rc = 0 ]; then
  python3 "$COMMON/draw-wave.py" wave.csv "$LAB/0.doc/lab1-wave.png" \
    --title "Lab 1 in the bench: the counter walks the ROM, a pattern every 2 clocks" \
    --clocks 3:18 --hex cnt --dec rom_addr,pattern
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
