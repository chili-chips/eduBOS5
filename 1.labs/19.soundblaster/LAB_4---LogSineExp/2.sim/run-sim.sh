#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 19, part 4: our host bus, register file, timers, phase generator and
# tables, the rest opl3_fpga's, against Nuked-OPL3. Verilator by default (the
# whole music, 9.5 s of sound), JanusHDL for the first notes:
#   1. the test music and the tables are up to date (make_vgm.py --check,
#      make_tables.py --check)
#   2. lint of the chip, lab_19_4 (Verilator -Wall): our files; upstream's
#      as it is, and its four changed copies, are not linted
#      here (run-lint.sh lints the copies)
#   3. tb_opl3_wave: the tables and waveforms alone, every input, against
#      Nuked-OPL3's own functions (part 3's bench: LAB_3)
#   4. tb_lab_19_4: every sample against Nuked-OPL3, section by section,
#      as baseline.txt says; the I2S pins; the sound in lab19_4.wav
#
# env:  SIMS       verilator (default), janushdl, or both
#       VSAMPLES   Verilator's samples (default 0: all)
#       SAMPLES    JanusHDL's samples (default 1100: 22 ms, init and the first note);
#                  Verilator runs it all
#       BASELINE   default baseline.txt; "" to write a new one
#                  (output/lab19_4.baseline)
#       LAG_L, LAG_R  default 1, 0: Nuked's sample k + LAG is the RTL's k,
#                  left and right. Parts 1, 2: 0, -1, a phase one step short
#       TRACE      1: also lab19_4.csv, every sample of both
#       WAVES      1: also tb_lab_19_4.fst (the first simulator of SIMS)
#       RTL        changed copies of RTL files (a planted bug): each takes
#                  the place of the file with its name
#       JHDL       default jhdl (0.39 or later)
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
LAG_L=${LAG_L:-1}
LAG_R=${LAG_R:-0}
TRACE=${TRACE:-0}
WAVES=${WAVES:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
. "$REPO/5.sim/jhdl-flags.sh"

COM=$L19/0.common
CHILI=$REPO/2.rtl/1.lib/audio/opl3.CHILI
OPL=$COM/opl3
UP=$L19/opl3_fpga
I2S=$REPO/1.labs/14.I2S_master
# opl3_fpga: what part 4 keeps of it, the package first
UPSTREAM=("$UP/top_level/pkg/opl3_pkg.sv"
  "$UP/misc/src/pipeline_sr.sv" "$UP/misc/src/mem_simple_dual_port.sv"
  "$UP/misc/src/mem_simple_dual_port_async_read.sv" "$UP/misc/src/mem_multi_bank.sv"
  "$UP/misc/src/mem_multi_bank_reset.sv" "$UP/misc/src/mem_byte_write.sv"
  "$UP/operator/src/ksl_add_rom.sv" "$UP/operator/src/calc_rhythm_phase.sv"
  "$UP/operator/src/tremolo.sv" "$UP/operator/src/calc_envelope_shift.sv"
  "$UP/operator/src/envelope_generator.sv" "$UP/channels/src/dac_prep.sv")
# upstream's, changed: they take their registers from opl3_regs
CHANGED=("$OPL/phase_generator.sv" "$LAB/1.gowin/src/operator.sv"
  "$OPL/control_operators.sv" "$OPL/channels.sv")
# our blocks, the chip's top, and the board around it
OURS=("$CHILI/opl3_regs_pkg.sv" "$OPL/opl3_phase.sv" "$OPL/opl3_wave.sv" "$OPL/opl3_strobes.sv"
  "$CHILI/opl3_host_if.sv" "$CHILI/opl3_regs.sv" "$CHILI/opl3_timers.sv" "$LAB/1.gowin/src/opl3.sv"
  "$I2S/1.gowin/src/lab_14_pkg.sv" "$I2S/1.gowin/src/i2s_master.sv"
  "$COM/opl3_pll.sv" "$COM/vgm_player.sv"
  "$LAB/1.gowin/src/lab_19_4.sv")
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
swap UPSTREAM
swap CHANGED
swap OURS
M=$REPO/5.sim/0.models
MODELS=$M/gowin_prims.sv  # rPLL: 27 x 35 / 9 = 105 MHz, lock after 1 us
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
# not its numbers; opl3_regs_pkg holds the later parts' constants too
echo "== lint: lab_19_4"
{
  printf '`verilator_config\n'
  for f in "$MODELS" "${UPSTREAM[@]}" "${CHANGED[@]}"; do printf 'lint_off -file "%s"\n' "$f"; done
  printf 'lint_off -rule UNUSEDPARAM -file "%s"\n' "$I2S/1.gowin/src/lab_14_pkg.sv"
  printf 'lint_off -rule UNUSEDPARAM -file "%s"\n' "$CHILI/opl3_regs_pkg.sv"
} > models.vlt
"$VERILATOR" --lint-only -Wall --timing --timescale 1ns/1ps --top-module lab_19_4 -I"$COM" -I"$CHILI" \
  models.vlt "$MODELS" "${UPSTREAM[@]}" "${OURS[@]:0:1}" "${CHANGED[@]}" "${OURS[@]:1}" \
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

# all RTL in compile order: the packages before the blocks that use them
RTLS=("${UPSTREAM[@]}" "${OURS[@]:0:1}" "${CHANGED[@]}" "${OURS[@]:1}")

# the C++ side (DPI-C): the speaker and Nuked-OPL3
CPP=("$M/i2s_wav.cpp" "$COM/opl3_ref.cpp")
if has janushdl; then
  g++ -shared -fPIC -O2 -I"$COM" -o libmodels.so "${CPP[@]}" > libmodels.log 2>&1 ||
    { cat libmodels.log; exit 1; }
fi

# 3. the tables and waveforms alone: Verilator every input, JanusHDL 65 536
# random ones. The expected output is Nuked-OPL3's own (opl3_ref.cpp)
rc=0
WAVE=("${OURS[0]}" "${OURS[2]}" "$SIM/tb_opl3_wave.sv")
if has verilator; then
  echo "== sim: tb_opl3_wave, Verilator"
  "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_opl3_wave \
    --x-assign unique --x-initial unique -I"$COM" -I"$CHILI" -CFLAGS "-I$COM -O2" \
    --Mdir obj_tb_opl3_wave -o Vtb "${WAVE[@]}" "$COM/opl3_ref.cpp" \
    > tb_opl3_wave.build.log 2>&1 ||
    { echo "build failed: $OUT/tb_opl3_wave.build.log"; exit 1; }
  obj_tb_opl3_wave/Vtb +verilator+rand+reset+2 +verilator+seed+1 2>&1 | tee tb_opl3_wave.log
  grep -q '^PASS' tb_opl3_wave.log || rc=1
fi
if has janushdl; then
  echo "== sim: tb_opl3_wave -gN=65536, JanusHDL ${JHDL_FLAGS[*]}"
  "$JHDL" --top tb_opl3_wave "${JHDL_FLAGS[@]}" --timescale 1ns/1ps --sv-lib ./libmodels.so \
    +incdir+"$COM" +incdir+"$CHILI" -gN=65536 "${WAVE[@]}" 2>&1 | tee tb_opl3_wave.jhdl.log
  grep -q '^PASS' tb_opl3_wave.jhdl.log || rc=1
fi

# 4. the bench, in each simulator of SIMS
w=$WAVES
t=$TRACE
FILES=("$MODELS" "${SPEAKER[@]}" "${RTLS[@]}" "$I2S/2.sim/i2s_check.sv" "$SIM/tb_lab_19_4.sv")
for s in verilator janushdl; do
  has $s || continue
  if [ "$s" = janushdl ]; then
    P=(-gSAMPLES="$SAMPLES" -gBASELINE="$BASELINE" -gLAG_L="$LAG_L" -gLAG_R="$LAG_R"
      -gTRACE="$t" -gWAVES="$w")
    echo "== sim: tb_lab_19_4 ${P[*]}, JanusHDL ${JHDL_FLAGS[*]}"
    "$JHDL" --top tb_lab_19_4 "${JHDL_FLAGS[@]}" --timescale 1ns/1ps --sv-lib ./libmodels.so \
      +incdir+"$COM" +incdir+"$CHILI" "${P[@]}" "${FILES[@]}" 2>&1 | tee tb_lab_19_4.jhdl.log
    grep -q '^PASS' tb_lab_19_4.jhdl.log || rc=1
  else
    P=(-GSAMPLES="$VSAMPLES" -GBASELINE="\"$BASELINE\"" -GLAG_L="$LAG_L" -GLAG_R="$LAG_R"
      -GTRACE="$t" -GWAVES="$w")
    echo "== sim: tb_lab_19_4 ${P[*]}, Verilator"
    "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_lab_19_4 \
      --x-assign unique --x-initial unique -I"$COM" -I"$CHILI" -CFLAGS "-I$COM -O2" \
      $([ "$w" = 1 ] && echo --trace-fst) "${P[@]}" \
      --Mdir obj_tb_lab_19_4 -o Vtb "${FILES[@]}" "${CPP[@]}" > tb_lab_19_4.build.log 2>&1 ||
      { echo "build failed: $OUT/tb_lab_19_4.build.log"; exit 1; }
    obj_tb_lab_19_4/Vtb +verilator+rand+reset+2 +verilator+seed+1 2>&1 | tee tb_lab_19_4.log
    grep -q '^PASS' tb_lab_19_4.log || rc=1
  fi
  w=0
  t=0
done

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
