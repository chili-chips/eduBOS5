#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 4, wall clock, in JanusHDL (Verilator the backup):
#   1. lint of the chip, top (Verilator -Wall), for each part
#   2. the HDMI bench of 02.HDMI123 (tb_hdmi.sv) on this top: the HDMI
#      signal at the pins, 2 frames
#   3. the clock bench (tb_clock.sv), twice for each part:
#        noon      the RTC from 12:34:55.9: 12:34:55, 12:34:56, then S1
#                  (+ 1 hour) 13:34:56, S2 (+ 1 minute) 13:35:56;
#                  frame.ppm shows 12:34:56
#        midnight  the RTC from day 50000, 23:59:59.9 (more than 2**32 s):
#                  23:59:59, 00:00:00, 01:00:00, 01:01:00
#      the presses land at exact clocks after an RTC read, and each must
#      cost the clock 4 clocks (the README's part 2)
#
# env:  PARTS      default "1 2": the lab's part 1 (clock_reader PIPE_CHECK=0)
#                  and part 2 (PIPE_CHECK=1, a pipeline stage)
#       BUGS       1: also part 2 with each planted bug (SHIFT_BUG=1, 2;
#                  noon only): each must FAIL, "caught"
#       SIMS       the simulators: janushdl (default; 4-state, --strict,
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
PARTS=${PARTS:-1 2}
BUGS=${BUGS:-0}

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
command -v "$VERILATOR" > /dev/null || { echo "LINT FAILED: $VERILATOR not found"; exit 1; }
for p in $PARTS; do
  echo "== lint: top, part $p"
  "$VERILATOR" --lint-only -Wall --timing --top-module top -I"$SRC" -GPIPE_CHECK=$((p - 1)) lint.vlt \
    "$MODELS" "${PKGS[@]}" "${CHIP[@]}" "${CLOCK[@]}" "$SRC/top.sv" > lint.log 2>&1 || true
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
done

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

# 3. the clock bench: noon and midnight, for each part of PARTS (part 1
# in noon, midnight; part 2 in part2/noon, part2/midnight); BUGS=1 also
# part 2 with each planted bug (bug1, bug2: noon), which must FAIL
RTL=("${PKGS[@]}" "${CLOCK[@]}" "$SIM/tb_clock.sv")
runs=()  # dir part bug start_sec
for p in $PARTS; do
  d=$([ "$p" = 1 ] || echo "part$p/")
  runs+=("${d}noon $p 0 45295" "${d}midnight $p 0 4320086399")
done
[ "$BUGS" = 1 ] && runs+=("bug1 2 1 45295" "bug2 2 2 45295")
for r in "${runs[@]}"; do mkdir -p "${r%% *}"; done
# a run's result: PASS; with a planted bug, FAIL with the error that bug
# must cause ("caught"): 1 a press that costs too much, 2 a lost press
verdict() {  # dir bug log
  local want
  if [ "$2" = 0 ]; then
    grep -q '^PASS' "$1/$3" || rc=1
    return
  fi
  want=$([ "$2" = 1 ] && echo "a press lost" || echo "never shown")
  if grep -q '^FAIL' "$1/$3" && grep -q "$want" "$1/$3"; then
    echo "-- $1: SHIFT_BUG=$2 caught: $(grep -m1 "$want" "$1/$3")"
  else
    echo "-- $1: SHIFT_BUG=$2 NOT caught"
    rc=1
  fi
}
w=$WAVES  # the FSTs, frame.ppm and the CSV files: part 1 noon, the first simulator of SIMS
dump=1
first() { [ "$1" = noon ] && echo "$2" || echo 0; }  # dir, value
if has janushdl; then
  echo "== sim: tb_clock, $(echo "${runs[@]%% *}" | wc -w) runs side by side, JanusHDL --strict --xprop merge"
  jobs_=()
  for r in "${runs[@]}"; do
    read -r d p b s <<< "$r"
    (cd "$d" && "$JHDL" --top tb_clock --strict --xprop merge --timescale 1ns/1ps +incdir+"$SRC" \
      -gSEED="$SEED" -gWAVES="$(first "$d" "$w")" -gDUMP="$(first "$d" $dump)" \
      -gPIPE_CHECK=$((p - 1)) -gSHIFT_BUG="$b" -gSTART_SEC="$s" -gSTART_NSEC=900000000 \
      "${RTL[@]}" > sim.jhdl.log 2>&1 || true) &
    jobs_+=($!)
  done
  wait "${jobs_[@]}"
  for r in "${runs[@]}"; do
    read -r d p b s <<< "$r"
    echo "-- $d (part $p)"
    cat "$d/sim.jhdl.log"
    verdict "$d" "$b" sim.jhdl.log
  done
  w=0
  dump=0
fi
if has verilator; then
  echo "== build: tb_clock, Verilator"
  build() {  # dir part bug start_sec
    "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_clock \
      --x-assign unique --x-initial unique -I"$SRC" \
      $( [ "$(first "$1" "$w")" = 1 ] && echo --trace-fst ) -GSEED="$SEED" \
      -GWAVES="$(first "$1" "$w")" -GDUMP="$(first "$1" $dump)" -GPIPE_CHECK=$(($2 - 1)) \
      -GSHIFT_BUG="$3" -GSTART_SEC=64\'d"$4" -GSTART_NSEC=30\'d900000000 \
      --Mdir "$1/obj_dir" -o Vtb "${RTL[@]}" > "$1/build.log" 2>&1 ||
      { echo "build failed: $OUT/$1/build.log"; return 1; }
  }
  jobs_=()
  for r in "${runs[@]}"; do
    # shellcheck disable=SC2086  # r: four words
    build $r &
    jobs_+=($!)
  done
  for j in "${jobs_[@]}"; do wait "$j" || exit 1; done
  for r in "${runs[@]}"; do
    read -r d p b s <<< "$r"
    echo "== sim: tb_clock, $d (part $p), Verilator"
    (cd "$d" && obj_dir/Vtb +verilator+rand+reset+2 +verilator+seed+"$SEED" 2>&1 | tee sim.log)
    verdict "$d" "$b" sim.log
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
