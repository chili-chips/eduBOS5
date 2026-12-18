#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 16, soundmath-minus, in JanusHDL (Verilator the backup):
#   1. lint of the chip, lab_16 (Verilator -Wall)
#   2. tb_noise: the LFSR, its sequence and its period
#   3. tb_filter: the filter against its model and its analytic response;
#      the resonance, the limits, saturation
#   4. tb_lab_16: the chip; every sample against the model; the I2S rules;
#      the sound in lab16.wav, its notes' pitch by wav_notes.py (30 cents)
#
# env:  SIMS       the simulators: janushdl (default; 4-state, --strict,
#                  --xprop merge), verilator (the backup), or both:
#                  "janushdl verilator"
#       SEED       default 1: Verilator's random start values
#       WAVES      1: also tb_lab_16.fst (the first simulator of SIMS)
#       TRACE      1: also noise.csv, response.csv, ring.csv, voices.csv,
#                  notes.csv, for the drawings
#       FULL       1: the whole tb_lab_16 and tb_noise's whole period in
#                  JanusHDL too (hours); by default JanusHDL plays the
#                  tune's first 2 notes and steps the LFSR 100 000 times,
#                  Verilator runs it all (two loops of the script, about
#                  two minutes)
#       ENV_PIPE   1: tb_lab_16 on the bonus chip, the envelope pipelined
#                  (synth_voices ENV_PIPE; README, the bonus)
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
ENV_PIPE=${ENV_PIPE:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
. "$REPO/5.sim/jhdl-flags.sh"

SRC=$LAB/1.gowin/src
SYN=$REPO/2.rtl/1.lib/synth
I2S=$REPO/1.labs/14.I2S_master
FILT=("$SYN/synth_pkg.sv" "$SYN/synth_filter.sv")
RTL=("$SYN/synth_pkg.sv" "$SYN/sine_rom.sv" "$SYN/cordic_sine.sv" "$SYN/cordic_sine_rolled.sv"
     "$SYN/cordic_sine_serial.sv" "$SYN/cordic_rotate.sv" "$SYN/synth_filter.sv"
     "$SYN/synth_voices.sv" "$I2S/1.gowin/src/lab_14_pkg.sv"
     "$I2S/1.gowin/src/i2s_master.sv" "$SRC/lab_16_pkg.sv"
     "$REPO/2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv" "$REPO/2.rtl/1.lib/debounce.sv"
     "$REPO/1.labs/00.GPIO-LED-PushButton/LAB_3---PatternsAndButtons/1.gowin/src/button_press.sv"
     "$SRC/sid_player.sv" "$SRC/lab_16.sv")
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
echo "== lint: lab_16"
printf '`verilator_config\nlint_off -file "%s"\nlint_off -rule UNUSEDPARAM -file "%s"\n' \
  "$MODELS" "$I2S/1.gowin/src/lab_14_pkg.sv" > models.vlt
"$VERILATOR" --lint-only -Wall --timing --top-module lab_16 models.vlt "$MODELS" "${RTL[@]}" \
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

# 2 to 4. the benches, in each simulator of SIMS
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
      $([ "$tb" = tb_lab_16 ] && [ "$w" = 1 ] && echo --trace-fst) "${p[@]}" \
      --Mdir "obj_$name" -o Vtb "$@" > "$name.build.log" 2>&1 ||
      { echo "build failed: $OUT/$name.build.log"; exit 1; }
    "obj_$name/Vtb" +verilator+rand+reset+2 +verilator+seed+"$SEED" 2>&1 | tee "$name.log"
    grep -q '^PASS' "$name.log" || rc=1
  fi
}
for s in janushdl verilator; do
  has $s || continue
  notes=0
  full=1
  if [ "$s" = janushdl ] && [ "${FULL:-0}" != 1 ]; then
    notes=2
    full=0
  fi
  run $s tb_noise tb_noise -GTRACE="$t" -GFULL=$full -- "$SYN/synth_pkg.sv" "$SIM/tb_noise.sv"
  run $s tb_filter tb_filter -GTRACE="$t" -- "${FILT[@]}" "$SIM/tb_filter.sv"
  run $s tb_lab_16 tb_lab_16 -GNOTES=$notes -GTRACE="$t" -GWAVES="$w" -GENV_PIPE="$ENV_PIPE" \
    -- "$MODELS" "${SPEAKER[@]}" $([ "$s" = verilator ] && echo "$M/i2s_wav.cpp") "${RTL[@]}" \
    "$I2S/2.sim/i2s_check.sv" "$SIM/tb_lab_16.sv"
  # the notes' pitch, from the speaker's file: within 30 cents, as the
  # cutoff sweeping across a note bends the pitch heard (its phase moves:
  # up to 23 cents); a wrong note is 100 cents off. The voices' own pitch
  # is exact: tb_lab_16 checks each phase against the model
  python3 "$M/wav_notes.py" lab16.wav lab16-tune.h --max-cents 30 || rc=1
  w=0
  t=0
done

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
