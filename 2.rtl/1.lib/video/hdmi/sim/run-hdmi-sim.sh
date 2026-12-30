#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lint (Verilator) and simulate (JanusHDL; Verilator the backup) one HDMI
# lab: each lab's 2.sim/run-sim.sh calls this script.
#   1. lint: verilator --lint-only -Wall of the lab's top and the HDMI core
#      (the Gowin primitives from gowin_hdmi_models.sv, not linted)
#   2. sim: tb_hdmi.sv runs the top in each mode of MODES and checks the
#      HDMI signal at its pins (tb_hdmi.sv says what)
#
# usage:  run-hdmi-sim.sh <lab dir> <lab top .sv> [.sv ...]
#         (more sources: in the HDMI core, or absolute paths)
# env:    SIMS           the simulators: janushdl (default; 4-state, --strict,
#                        --xprop merge), verilator (the backup), or both:
#                        "janushdl verilator"
#         MODES          hdmi_pkg mode numbers, default "1" (MODE_1280X720_RB2)
#         FRAMES         whole frames to check, default 2
#         CHECK_PATTERN  1: check the test pattern too, default 0
#         PRESS_S2       hold S2 from this frame on, for 5 frames; default -1
#         WAVES          1: tb_hdmi.fst of the first mode, from the first
#                        simulator of SIMS, for WaveCrux
#         SESSION        with WAVES=1: a view of 1.labs/wavecrux-session.py (hdmi,
#                        hdmi-game): <lab dir>/2.sim/tb_hdmi.wavecrux on that
#                        FST (fst2vcd, fstminer on PATH); default none
#         PICS           1: then the frame bench (tb_frames.sv, in Verilator:
#                        a few minutes) and the pictures of <lab dir>/0.doc from
#                        it (draw-frames.py); with WAVES=1 also the wave
#                        pictures from tb_hdmi.fst (draw-waves.py). Python 3
#                        with Pillow, numpy, matplotlib; fst2vcd on PATH
#         JHDL           default jhdl
#         VERILATOR      default verilator (also the lint)
#
# Output in <lab dir>/2.sim/output; exit 0 only when the lint is clean and
# every mode passes.

set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
CORE=$(cd "$HERE/.." && pwd)
LAB=$(cd "$1" && pwd)
TOP_SV=$LAB/$2
shift 2
EXTRA=()
for f in "$@"; do
  case $f in /*) EXTRA+=("$f") ;; *) EXTRA+=("$CORE/$f") ;; esac
done

MODES=${MODES:-1}
FRAMES=${FRAMES:-2}
CHECK_PATTERN=${CHECK_PATTERN:-0}
PRESS_S2=${PRESS_S2:--1}
WAVES=${WAVES:-0}
SESSION=${SESSION:-}
PICS=${PICS:-0}
SIMS=${SIMS:-janushdl}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }

RTL=("$CORE/hdmi_pkg.sv" "$CORE/GOWIN/fpga_hdmi_pll.sv" "$CORE/GOWIN/fpga_oser10.sv"
     "$CORE/GOWIN/fpga_olvds.sv" "$CORE/hdmi_tmds_enc.sv" "$CORE/hdmi_backend.sv"
     "${EXTRA[@]}" "$TOP_SV")
MODELS=$HERE/gowin_hdmi_models.sv

OUT=$LAB/2.sim/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

# Verilator config: no lint of the models and the bench
cat > models.vlt <<EOF
\`verilator_config
lint_off -file "$MODELS"
lint_off -file "$HERE/tb_hdmi.sv"
lint_off -file "$HERE/tb_frames.sv"
EOF

# An open output on purpose, .PIN (/*LINT:OK*/), waives its PINCONNECTEMPTY
# finding; any other finding fails, and so does Verilator ending with no
# finding reported (it did not run).
echo "== lint: $(basename "$LAB")"
lrc=0
"$VERILATOR" --lint-only -Wall --timing --top-module top models.vlt "$MODELS" \
  "${RTL[@]}" > lint.log 2>&1 || lrc=$?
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
if [ $lrc -ne 0 ] && ! grep -qE '^%Warning' lint.log; then
  echo "LINT FAILED: $VERILATOR exit $lrc, $OUT/lint.log"
  exit 1
fi
echo "lint: 0 findings"

rc=0
for m in $MODES; do
  w=$WAVES
  [ "$m" = "$(echo $MODES | cut -d' ' -f1)" ] || w=0
  if has janushdl; then
    echo "== sim: $(basename "$LAB"), mode $m, JanusHDL --strict --xprop merge"
    "$JHDL" --top tb_hdmi --strict --xprop merge --timescale 1ns/1ps \
      -gMODE_SEL="$m" -gFRAMES="$FRAMES" -gCHECK_PATTERN="$CHECK_PATTERN" \
      -gPRESS_S2="$PRESS_S2" -gWAVES="$w" \
      "$MODELS" "${RTL[@]}" "$HERE/tb_hdmi.sv" 2>&1 | tee "sim.jhdl.$m.log"
    grep -q '^PASS' "sim.jhdl.$m.log" || rc=1
    w=0
  fi
  if has verilator; then
    echo "== sim: $(basename "$LAB"), mode $m, Verilator"
    "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_hdmi \
      $( [ "$w" = 1 ] && echo --trace-fst ) \
      -GMODE_SEL="$m" -GFRAMES="$FRAMES" -GCHECK_PATTERN="$CHECK_PATTERN" \
      -GPRESS_S2="$PRESS_S2" -GWAVES="$w" \
      --Mdir "obj_dir.$m" -o Vtb models.vlt "$MODELS" "${RTL[@]}" "$HERE/tb_hdmi.sv" \
      > "build.$m.log" 2>&1 || { echo "build failed: $OUT/build.$m.log"; rc=1; continue; }
    "obj_dir.$m/Vtb" 2>&1 | tee "sim.$m.log"
    grep -q '^PASS' "sim.$m.log" || rc=1
  fi
done

[ "$WAVES" = 1 ] && [ -f tb_hdmi.fst ] && echo "waves: $OUT/tb_hdmi.fst (open it in WaveCrux)"
if [ "$WAVES" = 1 ] && [ -n "$SESSION" ] && [ $rc = 0 ]; then
  python3 "$CORE/../../../../1.labs/wavecrux-session.py" "$SESSION" tb_hdmi.fst "$LAB/2.sim/tb_hdmi.wavecrux" ||
    echo "no WaveCrux session (see above)"
fi

# the pictures: the frame bench in each mode draw-frames.py asks for (lab 1:
# all five; the others: the default), then the lab's 0.doc
if [ "$PICS" = 1 ] && [ $rc = 0 ]; then
  n=$(basename "$LAB" | sed -E 's/^LAB_([0-9]+)-.*/\1/')
  mkdir -p pics
  mapfile -t runs < <(python3 "$HERE/draw-frames.py" args "$n")
  for r in "${runs[@]}"; do
    read -r m opts <<< "$r"
    out=frame
    [ "$n" = 1 ] && out=frame.m$m
    echo "== pictures: $(basename "$LAB"), mode $m, frame bench (Verilator)"
    # shellcheck disable=SC2086  # opts: one -G option per word
    "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_frames \
      -GMODE_SEL="$m" $opts -GOUT="\"$out\"" --Mdir "pics/obj.$m" -o Vf models.vlt "$MODELS" \
      "${RTL[@]}" "$HERE/tb_frames.sv" > "pics/build.$m.log" 2>&1 ||
      { echo "build failed: $OUT/pics/build.$m.log"; rc=1; break; }
    (cd pics && "obj.$m/Vf") 2>&1 | grep -E '^(PASS|FAIL|ERROR)' | tee "pics/sim.$m.log"
    grep -q '^PASS' "pics/sim.$m.log" || { rc=1; break; }
  done
  if [ $rc = 0 ]; then
    python3 "$HERE/draw-frames.py" draw "$n" pics "$LAB/0.doc" || rc=1
    if [ "$WAVES" = 1 ] && [ $rc = 0 ]; then
      python3 "$HERE/draw-waves.py" "$n" tb_hdmi.fst "$LAB/0.doc" || rc=1
    fi
  fi
  rm -f pics/*.ppm
fi
[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
