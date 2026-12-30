#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 19, part 12: the smallest OPL3, against Nuked-OPL3. Verilator by
# default (the whole music, 9.5 s of sound), JanusHDL for the first notes.
# No Icarus: both benches call Nuked-OPL3 through DPI-C, which it lacks:
#   1. the test music and the tables are up to date (make_vgm.py --check,
#      make_tables.py --check)
#   2. lint of the chip, lab_19_12 (Verilator -Wall): every file but
#      upstream's package, which our host bus still takes as it is
#   3. tb_opl3b_chip: part 7's chip bench with this chip's frame: random
#      writes on its bus, against a second Nuked-OPL3: A, B, C, D and the
#      36 operators, every sample
#   4. tb_lab_19_12: every sample against Nuked-OPL3, all four outputs,
#      section by section, as baseline.txt says; the I2S pins; the sound in
#      lab19_12.wav
#
# env:  SIMS       verilator (default), janushdl, or both
#       N          tb_opl3b_chip's samples: Verilator 100 000, the others 500
#       VSAMPLES   Verilator's samples of tb_lab_19_12 (default 0: all)
#       SAMPLES    JanusHDL's (default 1100: 22 ms, init and the
#                  first note)
#       BASELINE   default baseline.txt; "" to write a new one
#                  (output/lab19_12.baseline)
#       LAG_L, LAG_R  default 0, -1: Nuked's sample k + LAG is the RTL's k,
#                  left (A, C) and right (B, D); a sample later than part 11
#       TRACE      1: also lab19_12.csv, every sample of both
#       WAVES      1: also tb_lab_19_12.fst (the first simulator of SIMS)
#       RTL        changed copies of RTL files (a planted bug): each takes
#                  the place of the file with its name
#       CHIP_ONLY  1: tb_opl3b_chip only
#       JHDL       default jhdl (0.42 or later)
#       VERILATOR  default verilator (also the lint)
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
L19=$(cd ../.. && pwd)
REPO=$(cd ../../../.. && pwd)
SIMS=${SIMS:-verilator}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
SAMPLES=${SAMPLES:-1100}
VSAMPLES=${VSAMPLES:-0}
BASELINE=${BASELINE-$SIM/baseline.txt}
LAG_L=${LAG_L:-0}
LAG_R=${LAG_R:--1}
TRACE=${TRACE:-0}
WAVES=${WAVES:-0}
CHIP_ONLY=${CHIP_ONLY:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator"; exit 1; }
. "$REPO/5.sim/jhdl-flags.sh"

COM=$L19/0.common
CHILI=$REPO/2.rtl/1.lib/audio/opl3.CHILI
OPL=$COM/opl3
SER=$LAB/opl3-serial
I2S=$REPO/1.labs/14.I2S_master
# opl3_fpga's package (opl3.CHILI's copy), for the host bus's write type
UPSTREAM=("$CHILI/opl3_pkg.sv")
# the smallest chip: part 7's package, host bus, registers and timers; its
# own blocks and top. The chip bench takes these
CHIP=("$CHILI/opl3_regs_pkg.sv" "$SER/opl3b_pkg.sv" "$SER/opl3b_ram.sv" "$SER/opl3b_lutram.sv"
  "$CHILI/opl3_host_if.sv" "$CHILI/opl3_regs.sv" "$CHILI/opl3_timers.sv" "$SER/opl3b_log.sv"
  "$SER/opl3b_regs.sv" "$SER/opl3b_core.sv" "$SER/opl3.sv")
# the board around it
BOARD=("$I2S/1.gowin/src/lab_14_pkg.sv" "$I2S/1.gowin/src/i2s_master.sv"
  "$LAB/1.gowin/src/opl3_pll_108.sv" "$COM/vgm_player.sv" "$LAB/1.gowin/src/lab_19_12.sv")
# a planted bug: its changed copy takes the place of the file
swap() {
  local -n list=$1
  local f i
  for f in ${RTL:-}; do
    for i in "${!list[@]}"; do
      [ "$(basename "${list[$i]}")" = "$(basename "$f")" ] && list[$i]=$(realpath "$f")
    done
  done
  return 0
}
swap CHIP
swap BOARD
M=$REPO/5.sim/0.models
MODELS=$M/gowin_prims.sv  # rPLL: 27 x 4 = 108 MHz, lock after 1 us
SPEAKER=("$M/i2s_rx.sv" "$M/i2s_wav.sv")

# 1. the music and the tables
python3 "$COM/make_vgm.py" --check || { echo "run: python3 $COM/make_vgm.py"; exit 1; }
python3 "$COM/make_tables.py" --check || { echo "run: python3 $COM/make_tables.py"; exit 1; }

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"
cp "$COM/opl3-test.sections" .

# 2. lint: our files. An open output on purpose, .PIN (/*LINT:OK*/),
# waives its PINCONNECTEMPTY; lab 14's package lends its sample type,
# not its numbers; upstream's package and ours hold more than one part uses
echo "== lint: lab_19_12"
{
  printf '`verilator_config\n'
  for f in "$MODELS" "${UPSTREAM[@]}"; do printf 'lint_off -file "%s"\n' "$f"; done
  printf 'lint_off -rule UNUSEDPARAM -file "%s"\n' "$I2S/1.gowin/src/lab_14_pkg.sv"
  printf 'lint_off -rule UNUSEDPARAM -file "%s"\n' "$CHILI/opl3_regs_pkg.sv"
} > models.vlt
RTLS=("${UPSTREAM[@]}" "${CHIP[@]}" "${BOARD[@]}")
"$VERILATOR" --lint-only -Wall --timing --timescale 1ns/1ps --top-module lab_19_12 -I"$COM" -I"$CHILI" \
  models.vlt "$MODELS" "${RTLS[@]}" > lint.log 2>&1 || true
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

# the C++ side (DPI-C): the speaker and Nuked-OPL3
CPP=("$M/i2s_wav.cpp" "$COM/opl3_ref.cpp")
if has janushdl; then
  g++ -shared -fPIC -O2 -I"$COM" -o libmodels.so "${CPP[@]}" > libmodels.log 2>&1 ||
    { cat libmodels.log; exit 1; }
fi

# 3. the chip alone: Verilator 100 000 samples, the others 500. The
# expected output is a second Nuked-OPL3's (opl3_ref.cpp)
rc=0
UNIT=("${UPSTREAM[@]}" "${CHIP[@]}" "$SIM/tb_opl3b_chip.sv")
if has verilator; then
  echo "== sim: tb_opl3b_chip, Verilator"
  "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_opl3b_chip \
    --x-assign unique --x-initial unique -I"$COM" -I"$CHILI" -CFLAGS "-I$COM -O2" \
    $([ -n "${N:-}" ] && echo "-GN=$N") \
    --Mdir obj_tb_opl3b_chip -o Vtb "${UNIT[@]}" "$COM/opl3_ref.cpp" \
    > tb_opl3b_chip.build.log 2>&1 ||
    { echo "build failed: $OUT/tb_opl3b_chip.build.log"; exit 1; }
  obj_tb_opl3b_chip/Vtb +verilator+rand+reset+2 +verilator+seed+1 2>&1 | tee tb_opl3b_chip.log
  grep -q '^PASS' tb_opl3b_chip.log || rc=1
fi
if has janushdl; then
  echo "== sim: tb_opl3b_chip -gN=${N:-500}, JanusHDL ${JHDL_FLAGS[*]}"
  "$JHDL" --top tb_opl3b_chip "${JHDL_FLAGS[@]}" --timescale 1ns/1ps --sv-lib ./libmodels.so \
    +incdir+"$COM" +incdir+"$CHILI" -gN="${N:-500}" "${UNIT[@]}" 2>&1 | tee tb_opl3b_chip.jhdl.log
  grep -q '^PASS' tb_opl3b_chip.jhdl.log || rc=1
fi
if [ "$CHIP_ONLY" = 1 ]; then
  [ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
  exit $rc
fi

# 4. the bench, in each simulator of SIMS
w=$WAVES
t=$TRACE
FILES=("$MODELS" "${SPEAKER[@]}" "${RTLS[@]}" "$I2S/2.sim/i2s_check.sv" "$SIM/tb_lab_19_12.sv")
for s in verilator janushdl; do
  has $s || continue
  if [ "$s" = janushdl ]; then
    P=(-gSAMPLES="$SAMPLES" -gBASELINE="$BASELINE" -gLAG_L="$LAG_L" -gLAG_R="$LAG_R"
      -gTRACE="$t" -gWAVES="$w")
    echo "== sim: tb_lab_19_12 ${P[*]}, JanusHDL ${JHDL_FLAGS[*]}"
    "$JHDL" --top tb_lab_19_12 "${JHDL_FLAGS[@]}" --timescale 1ns/1ps --sv-lib ./libmodels.so \
      +incdir+"$COM" +incdir+"$CHILI" "${P[@]}" "${FILES[@]}" 2>&1 | tee tb_lab_19_12.jhdl.log
    grep -q '^PASS' tb_lab_19_12.jhdl.log || rc=1
  else
    P=(-GSAMPLES="$VSAMPLES" -GBASELINE="\"$BASELINE\"" -GLAG_L="$LAG_L" -GLAG_R="$LAG_R"
      -GTRACE="$t" -GWAVES="$w")
    echo "== sim: tb_lab_19_12 ${P[*]}, Verilator"
    "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_lab_19_12 \
      --x-assign unique --x-initial unique -I"$COM" -I"$CHILI" -CFLAGS "-I$COM -O2" \
      $([ "$w" = 1 ] && echo --trace-fst) "${P[@]}" \
      --Mdir obj_tb_lab_19_12 -o Vtb "${FILES[@]}" "${CPP[@]}" > tb_lab_19_12.build.log 2>&1 ||
      { echo "build failed: $OUT/tb_lab_19_12.build.log"; exit 1; }
    obj_tb_lab_19_12/Vtb +verilator+rand+reset+2 +verilator+seed+1 2>&1 | tee tb_lab_19_12.log
    grep -q '^PASS' tb_lab_19_12.log || rc=1
  fi
  w=0
  t=0
done

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
