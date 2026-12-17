#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 15, soundbeeps, in JanusHDL (Verilator the backup):
#   1. lint of the chip, lab_15 (Verilator -Wall)
#   2. tb_sine: the sine by CORDIC (pipelined, rolled, serial) and by table
#      (plain, with a line), every phase, against the true sine
#   3. tb_lab_15: the chip; every sample against the model; the I2S rules;
#      the sound in lab15.wav, its notes' pitch by wav_notes.py
#
# env:  SIMS       the simulators: janushdl (default; 4-state, --strict,
#                  --xprop merge), verilator (the backup), or both:
#                  "janushdl verilator"
#       SEED       default 1: Verilator's random start values
#       WAVES      1: also tb_lab_15.fst (the first simulator of SIMS)
#       TRACE      1: also sine.csv, notes.csv, samples.csv, for the drawings
#       FULL       1: the whole tb_lab_15 in JanusHDL too (hours); by
#                  default JanusHDL plays the tune's first 2 notes, Verilator
#                  the whole script (a second of sound, about a minute)
#       JHDL       default jhdl (0.38 or later)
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
TRACE=${TRACE:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
. "$REPO/5.sim/jhdl-flags.sh"

SRC=$LAB/1.gowin/src
SYN=$REPO/2.rtl/1.lib/synth
I2S=$REPO/1.labs/14.I2S_master
SINE=("$SYN/synth_pkg.sv" "$SYN/sine_rom.sv" "$SYN/cordic_sine.sv" "$SYN/cordic_sine_rolled.sv"
      "$SYN/cordic_sine_serial.sv" "$SYN/cordic_rotate.sv" "$SYN/sine_interp.sv")
RTL=("${SINE[@]}" "$SYN/synth_filter.sv" "$SYN/synth_voices.sv" "$I2S/1.gowin/src/lab_14_pkg.sv"
     "$I2S/1.gowin/src/i2s_master.sv" "$SRC/lab_15_pkg.sv"
     "$REPO/2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv" "$REPO/2.rtl/1.lib/debounce.sv"
     "$REPO/1.labs/00.GPIO-LED-PushButton/LAB_3---PatternsAndButtons/1.gowin/src/button_press.sv"
     "$SRC/tune_player.sv" "$SRC/lab_15.sv")
M=$REPO/5.sim/0.models
MODELS=$M/gowin_prims.sv  # rPLL: 108 MHz, lock after 1 us
SPEAKER=("$M/i2s_rx.sv" "$M/i2s_wav.sv")

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

# 1. lint: an open output on purpose, .PIN (/*LINT:OK*/), waives its
# PINCONNECTEMPTY; lab 14's package lends its sample type, not its numbers
# (their UNUSEDPARAM); any other finding fails
echo "== lint: lab_15"
printf '`verilator_config\nlint_off -file "%s"\nlint_off -rule UNUSEDPARAM -file "%s"\n' \
  "$MODELS" "$I2S/1.gowin/src/lab_14_pkg.sv" > models.vlt
"$VERILATOR" --lint-only -Wall --timing --top-module lab_15 models.vlt "$MODELS" "${RTL[@]}" \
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

# the speaker's C++ side (DPI-C): JanusHDL takes it as a library
if has janushdl; then
  g++ -shared -fPIC -O2 -o libmodels.so "$M/i2s_wav.cpp" > libmodels.log 2>&1 ||
    { cat libmodels.log; exit 1; }
fi

# 2, 3. the benches, in each simulator of SIMS
rc=0
w=$WAVES  # the FST from the first simulator of SIMS
t=$TRACE
run() {  # run <simulator> <name> <bench> <-G parameters...> -- <files...>
  local s=$1 name=$2 tb=$3 p=()
  shift 3
  while [ "$1" != -- ]; do p+=("$1"); shift; done
  shift
  if [ "$s" = janushdl ]; then
    echo "== sim: $tb ${p[*]}, JanusHDL ${JHDL_FLAGS[*]}"
    "$JHDL" --top "$tb" "${JHDL_FLAGS[@]}" --timescale 1ns/1ps --sv-lib ./libmodels.so \
      "${p[@]/#-G/-g}" "$@" 2>&1 | tee "$name.jhdl.log"
    grep -q '^PASS' "$name.jhdl.log" || rc=1
  else
    echo "== sim: $tb ${p[*]}, Verilator"
    "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module "$tb" \
      --x-assign unique --x-initial unique \
      $([ "$tb" = tb_lab_15 ] && [ "$w" = 1 ] && echo --trace-fst) "${p[@]}" \
      --Mdir "obj_$name" -o Vtb "$@" > "$name.build.log" 2>&1 ||
      { echo "build failed: $OUT/$name.build.log"; exit 1; }
    "obj_$name/Vtb" +verilator+rand+reset+2 +verilator+seed+"$SEED" 2>&1 | tee "$name.log"
    grep -q '^PASS' "$name.log" || rc=1
  fi
}
for s in janushdl verilator; do
  has $s || continue
  run $s tb_sine tb_sine -GTRACE="$t" -- "${SINE[@]}" "$SIM/tb_sine.sv"
  notes=0
  [ "$s" = janushdl ] && [ "${FULL:-0}" != 1 ] && notes=2
  run $s tb_lab_15 tb_lab_15 -GNOTES=$notes -GTRACE="$t" -GWAVES="$w" -- "$MODELS" "${SPEAKER[@]}" \
    $([ "$s" = verilator ] && echo "$M/i2s_wav.cpp") "${RTL[@]}" "$I2S/2.sim/i2s_check.sv" \
    "$SIM/tb_lab_15.sv"
  # the notes' pitch, from the speaker's file
  python3 "$M/wav_notes.py" lab15.wav lab15-tune.h --max-cents 2 || rc=1
  w=0
  t=0
done

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
