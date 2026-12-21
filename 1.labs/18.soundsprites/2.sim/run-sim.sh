#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 18, soundsprites, in JanusHDL (Verilator the backup):
#   1. lint of the chip, lab_18 (Verilator -Wall)
#   2. tb_wavetable: the wave table on lab 18's memories, every sample
#      against the model; three runs: block RAM with 8 voices, the SDRAM
#      with 4, the SDRAM with 8 (the budget: memory time, waits)
#   3. tb_lab_18: the chip; every sample against the model; the I2S
#      rules; the sound in lab18.wav
#   4. wav_partials.py: the spectrum: the loop's harmonics, the pitches,
#      the aliases
#
# env:  SIMS       the simulators: janushdl (default; 4-state, --strict,
#                  --xprop merge), verilator (the backup), or both:
#                  "janushdl verilator"
#       SEED       default 1: Verilator's random start values
#       WAVES      1: also tb_lab_18.fst, of the tune's first notes, and
#                  its WaveCrux session, 2.sim/tb_lab_18.wavecrux (the first
#                  simulator of SIMS; 1.labs/wavecrux-session.py; fst2vcd,
#                  fstminer on PATH)
#       FULL       1: the whole tb_lab_18 in JanusHDL too; by default
#                  JanusHDL plays the tune's first notes, Verilator all four
#                  scenes and both memories
#       JHDL       default jhdl (0.40 or later)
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
. "$REPO/5.sim/jhdl-flags.sh"

SRC=$LAB/1.gowin/src
SYN=$REPO/2.rtl/1.lib/synth
LIB=$REPO/2.rtl/1.lib
I2S=$REPO/1.labs/14.I2S_master
MEM=("$SYN/wavetable_pkg.sv" "$SRC/sounds_pkg.sv" "$LIB/sdram/sdram_pkg.sv" "$LIB/sdram/sdram_if.sv"
     "$LIB/0.vendor/GOWIN/fpga_iobuf.sv" "$LIB/sdram/sdram_ctrl.sv" "$SRC/wave_rom.sv"
     "$SRC/wave_mem.sv" "$SYN/synth_wavetable.sv")
RTL=("$SYN/synth_pkg.sv" "${MEM[@]}" "$I2S/1.gowin/src/lab_14_pkg.sv" "$I2S/1.gowin/src/i2s_master.sv"
     "$SRC/lab_18_pkg.sv" "$LIB/0.vendor/GOWIN/fpga_pll.sv" "$LIB/debounce.sv"
     "$REPO/1.labs/00.GPIO-LED-PushButton/LAB_3---PatternsAndButtons/1.gowin/src/button_press.sv"
     "$SRC/wave_player.sv" "$SRC/lab_18.sv")
M=$REPO/5.sim/0.models
MODELS=$M/gowin_prims.sv  # rPLL: 108 MHz, lock after 1 us; IOBUF
SDRAM=$M/sdram_model.sv
SPEAKER=("$M/i2s_rx.sv" "$M/i2s_wav.sv")

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

# 1. lint: an open output on purpose, .PIN (/*LINT:OK*/), waives its
# PINCONNECTEMPTY; lab 14's package lends its sample type, synth_pkg its
# note table, not all their numbers (their UNUSEDPARAM); any other finding
# fails
echo "== lint: lab_18"
printf '`verilator_config\nlint_off -file "%s"\nlint_off -rule UNUSEDPARAM -file "%s"\nlint_off -rule UNUSEDPARAM -file "%s"\n' \
  "$MODELS" "$I2S/1.gowin/src/lab_14_pkg.sv" "$SYN/synth_pkg.sv" > models.vlt
"$VERILATOR" --lint-only -Wall --timing --top-module lab_18 models.vlt "$MODELS" "${RTL[@]}" \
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
fst_sim=""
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
      $([ "$tb" = tb_lab_18 ] && [ "$w" = 1 ] && echo --trace-fst) "${p[@]}" \
      --Mdir "obj_$name" -o Vtb "$@" > "$name.build.log" 2>&1 ||
      { echo "build failed: $OUT/$name.build.log"; exit 1; }
    "obj_$name/Vtb" +verilator+rand+reset+2 +verilator+seed+"$SEED" 2>&1 | tee "$name.log"
    grep -q '^PASS' "$name.log" || rc=1
  fi
}
for s in janushdl verilator; do
  has $s || continue
  notes=0
  if [ "$s" = janushdl ] && [ "${FULL:-0}" != 1 ] || [ "$w" = 1 ]; then
    notes=4  # and the FST: a few notes, not seconds of 108 MHz
  fi
  for c in "0 8" "1 4" "1 8"; do
    set -- $c
    name=tb_wavetable_$([ "$1" = 1 ] && echo sdram || echo bram)$2
    run $s "$name" tb_wavetable -GSRC=$1 -GVOICES=$2 -GWAVES=0 -- "$MODELS" "$SDRAM" "${MEM[@]}" \
      "$SIM/wavetable_model.sv" "$SIM/tb_wavetable.sv"
    mv wavetable.txt "$name.txt"
    mv wavetable-partials.txt "$name-partials.txt"
    python3 "$M/wav_partials.py" "$name.txt" "$name-partials.txt" --wav "$name.wav" || rc=1
  done
  if [ -f "$SIM/tb_lab_18.sv" ]; then
    run $s tb_lab_18 tb_lab_18 -GNOTES=$notes -GWAVES="$w" \
      -- "$MODELS" "$SDRAM" "${SPEAKER[@]}" $([ "$s" = verilator ] && echo "$M/i2s_wav.cpp") "${RTL[@]}" \
      "$SIM/wavetable_model.sv" "$I2S/2.sim/i2s_check.sv" "$SIM/tb_lab_18.sv"
    python3 "$M/wav_partials.py" lab18.wav lab18-partials.txt || rc=1
    [ "$w" = 1 ] && fst_sim=$s
  fi
  w=0
done

if [ -n "$fst_sim" ] && [ $rc = 0 ]; then
  python3 "$REPO/1.labs/wavecrux-session.py" synth18 "$OUT/tb_lab_18.fst" \
    "$SIM/tb_lab_18.wavecrux" || echo "no WaveCrux session (see above)"
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
