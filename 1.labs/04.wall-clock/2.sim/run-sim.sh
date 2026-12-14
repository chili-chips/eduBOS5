#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 4, wall clock, in JanusHDL (Verilator the backup):
#   1. lint of the chip, top (Verilator -Wall)
#   2. the HDMI bench of 02.HDMI123 (tb_hdmi.sv) on this top: the HDMI
#      signal at the pins, 2 frames
#   3. the clock bench (tb_clock.sv), twice:
#        noon      the RTC from 12:34:55.9: 12:34:55, 12:34:56, then S1
#                  (+ 1 hour) 13:34:56, S2 (+ 1 minute) 13:35:56;
#                  frame.ppm shows 12:34:56
#        midnight  the RTC from day 50000, 23:59:59.9 (more than 2**32 s):
#                  23:59:59, 00:00:00, 01:00:00, 01:01:00
#
# env:  SIMS       the simulators: janushdl (default; 4-state, --strict,
#                  --xprop merge), verilator (the backup), or both:
#                  "janushdl verilator"
#       SEED       default 1: the presses' timing, the phase between the two
#                  clocks; Verilator also starts the registers and RAMs at
#                  random values from it (a missing reset shows)
#       WAVES      1: also tb_clock.fst of each run, and the WaveCrux session
#                  2.sim/tb_clock.wavecrux on the noon run (the FSTs, frame.ppm
#                  and the CSV files: from the first simulator of SIMS)
#                  (1.labs/wavecrux-session.py; fst2vcd, fstminer on PATH)
#       PICS       1: then draw the pictures of 0.doc from this run
#                  (draw-sim.py, make-pieces.py; Python 3 with matplotlib)
#       JHDL       default jhdl (0.31 or later)
#       VERILATOR  default verilator (also the lint)
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
REPO=$(cd ../../.. && pwd)
SIMS=${SIMS:-janushdl}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
SEED=${SEED:-1}
WAVES=${WAVES:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
PICS=${PICS:-0}

CORE=$REPO/1.labs/02.HDMI123/0.hdmi-core
FFB=$REPO/1.labs/03.fake-frame-buffer/0.ffb-core
SRC=$LAB/1.gowin/src
PKGS=("$CORE/hdmi_pkg.sv" "$REPO/2.rtl/3.eduSOC/soc_pkg.sv"
      "$REPO/6.build/csr_build/generated-files/csr_pkg.sv" "$FFB/ffb_pkg.sv" "$SRC/clock_pkg.sv")
CLOCK=("$REPO/2.rtl/1.lib/rtc.sv" "$FFB/fake_frame_buffer.sv" "$SRC/clock_reader.sv"
       "$SRC/sec_to_hms.sv" "$SRC/hms_sync.sv" "$SRC/clock_painter.sv")
CHIP=("$CORE/GOWIN/fpga_hdmi_pll.sv" "$CORE/GOWIN/fpga_oser10.sv" "$CORE/GOWIN/fpga_olvds.sv"
      "$CORE/hdmi_tmds_enc.sv" "$CORE/hdmi_backend.sv" "$REPO/2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv"
      "$REPO/2.rtl/1.lib/debounce.sv"
      "$REPO/1.labs/00.GPIO-LED-PushButton/LAB_3---PatternsAndButtons/1.gowin/src/button_press.sv")
MODELS=$CORE/sim/gowin_hdmi_models.sv  # rPLL, CLKDIV, OSER10, TLVDS_OBUF

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

# Verilator config. The models and the HDMI bench are not linted. rtc.sv
# takes the whole CSR struct and reads its own fields; the packages of
# eduSOC (soc_pkg, csr_pkg) have parameters this lab does not use
cat > lint.vlt <<EOF
\`verilator_config
lint_off -file "$MODELS"
lint_off -file "$CORE/sim/tb_hdmi.sv"
lint_off -rule UNUSEDSIGNAL -file "$REPO/2.rtl/1.lib/rtc.sv" -match "*'from_csr'*"
lint_off -rule UNUSEDPARAM -file "$REPO/2.rtl/3.eduSOC/soc_pkg.sv"
lint_off -rule UNUSEDPARAM -file "$REPO/6.build/csr_build/generated-files/csr_pkg.sv"
EOF

# 1. lint: an open output on purpose, .PIN (/*LINT:OK*/), waives its
# PINCONNECTEMPTY; any other finding fails
echo "== lint: top"
"$VERILATOR" --lint-only -Wall --timing --top-module top -I"$SRC" lint.vlt "$MODELS" \
  "${PKGS[@]}" "${CHIP[@]}" "${CLOCK[@]}" "$SRC/top.sv" > lint.log 2>&1 || true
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

# 2. the HDMI signal at the pins
rc=0
mkdir -p hdmi
if has janushdl; then
  echo "== sim: tb_hdmi (02.HDMI123), JanusHDL --strict --xprop merge"
  (cd hdmi && "$JHDL" --top tb_hdmi --strict --xprop merge --timescale 1ns/1ps +incdir+"$SRC" \
    -gMODE_SEL=1 -gFRAMES=2 "$MODELS" "${PKGS[@]}" "${CHIP[@]}" "${CLOCK[@]}" "$SRC/top.sv" \
    "$CORE/sim/tb_hdmi.sv" 2>&1 | tee sim.jhdl.log | grep -E '^(PASS|FAIL|ERROR)')
  grep -q '^PASS' hdmi/sim.jhdl.log || rc=1
fi
if has verilator; then
  echo "== sim: tb_hdmi (02.HDMI123), Verilator"
  "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_hdmi \
    -I"$SRC" -GMODE_SEL=1 -GFRAMES=2 --Mdir hdmi/obj_dir -o Vtb lint.vlt "$MODELS" "${PKGS[@]}" \
    "${CHIP[@]}" "${CLOCK[@]}" "$SRC/top.sv" "$CORE/sim/tb_hdmi.sv" > hdmi/build.log 2>&1 ||
    { echo "build failed: $OUT/hdmi/build.log"; exit 1; }
  (cd hdmi && obj_dir/Vtb 2>&1 | tee sim.log | grep -E '^(PASS|FAIL|ERROR)')
  grep -q '^PASS' hdmi/sim.log || rc=1
fi

# 3. the clock bench: noon and midnight
RTL=("${PKGS[@]}" "${CLOCK[@]}" "$SIM/tb_clock.sv")
w=$WAVES  # the FSTs, frame.ppm and the CSV files from the first simulator of SIMS
dump=1
mkdir -p noon midnight
if has janushdl; then
  jrun() {  # dir, parameters
    local d=$1
    shift
    (cd "$d" && "$JHDL" --top tb_clock --strict --xprop merge --timescale 1ns/1ps +incdir+"$SRC" \
      -gSEED="$SEED" -gWAVES="$w" -gDUMP=$dump "$@" "${RTL[@]}" > sim.jhdl.log 2>&1 || true)
  }
  echo "== sim: tb_clock, noon and midnight side by side, JanusHDL --strict --xprop merge"
  jrun noon -gSTART_SEC=45295 -gSTART_NSEC=900000000 &
  j1=$!
  jrun midnight -gSTART_SEC=4320086399 -gSTART_NSEC=900000000 &
  j2=$!
  wait $j1 $j2
  for d in noon midnight; do
    echo "-- $d"
    cat "$d/sim.jhdl.log"
    grep -q '^PASS' "$d/sim.jhdl.log" || rc=1
  done
  w=0
  dump=0
fi
if has verilator; then
  echo "== build: tb_clock, Verilator"
  build() {  # dir, parameters
    local d=$1
    shift
    "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_clock \
      --x-assign unique --x-initial unique -I"$SRC" \
      $( [ "$w" = 1 ] && echo --trace-fst ) -GSEED="$SEED" -GWAVES="$w" -GDUMP=$dump "$@" \
      --Mdir "$d/obj_dir" -o Vtb "${RTL[@]}" > "$d/build.log" 2>&1 ||
      { echo "build failed: $OUT/$d/build.log"; return 1; }
  }
  build noon -GSTART_SEC=64\'d45295 -GSTART_NSEC=30\'d900000000 &
  b1=$!
  build midnight -GSTART_SEC=64\'d4320086399 -GSTART_NSEC=30\'d900000000 &
  b2=$!
  wait $b1 || exit 1
  wait $b2 || exit 1
  for d in noon midnight; do
    echo "== sim: tb_clock, $d, Verilator"
    (cd "$d" && obj_dir/Vtb +verilator+rand+reset+2 +verilator+seed+"$SEED" 2>&1 | tee sim.log)
    grep -q '^PASS' "$d/sim.log" || rc=1
  done
fi
[ -f noon/frame.ppm ] && echo "picture: $OUT/noon/frame.ppm"
if [ "$WAVES" = 1 ] && [ $rc = 0 ]; then
  python3 "$REPO/1.labs/wavecrux-session.py" clock "$OUT/noon/tb_clock.fst" \
    "$SIM/tb_clock.wavecrux" || echo "no WaveCrux session (see above)"
fi

if [ "$PICS" = 1 ] && [ $rc = 0 ]; then
  python3 "$SIM/draw-sim.py" "$OUT" "$LAB/0.doc"
  python3 "$LAB/1.gowin/make-pieces.py" --pics "$LAB/0.doc"
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
