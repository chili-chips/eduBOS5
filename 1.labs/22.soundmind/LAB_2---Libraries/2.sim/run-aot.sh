#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, part 2: TFLite Micro's model compiled ahead, on eduSOC itself.
#   1. the AOT nets are what aot.py makes of composer.tflite and voice.tflite,
#      and aot.py's NumPy twin matches LiteRT's interpreter, bit for bit
#   2. the firmware, 4.sw/examples/composer_aot.c and voice_aot.c, for
#      eduSOC's 32 KB of IMEM (TFLite Micro's tree from tflm/build.sh, once)
#   3. eduSOC runs both (5.sim/2.soc-rtl): a tune, and the bench's frames
#   4. each is what TFLite Micro's twin in Python gives (libs.py), note for
#      note and gain for gain; the voice's frame within its 4 ms
#
# Slow: the voice takes about 2 hours in Verilator, the composer 2 minutes.
#
# env:  SIMS   verilator (default), janushdl, or both
#       OUT    the output folder (default 2.sim/output-aot)
# Exit 0 only when all pass.

set -euo pipefail
cd "$(dirname "$0")"
LAB=$(cd .. && pwd)
REPO=$(cd ../../../.. && pwd)
OUT=${OUT:-$LAB/2.sim/output-aot}
FRAME=432000  # clocks in 4 ms at 108 MHz
rm -rf "$OUT"
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)

python3 "$LAB/aot/aot.py" c --check
python3 "$LAB/aot/aot.py" check
[ -f "$LAB/tflm/build/libtflm.a" ] || bash "$LAB/tflm/build.sh"
for app in composer_aot voice_aot; do
  make -s -C "$REPO/6.build" app APP=$app > "$OUT/$app.firmware.log" 2>&1 ||
    { cat "$OUT/$app.firmware.log"; exit 1; }
done
SIMS="${SIMS:-verilator}" APPS="composer_aot voice_aot" WORK="$OUT" \
  bash "$REPO/5.sim/2.soc-rtl/run-soc.sh" || true

python3 "$LAB/libs.py" tune tflm 1 | cut -d' ' -f1-16 > "$OUT/composer.want.txt"
python3 "$LAB/libs.py" frames tflm > "$OUT/voice.want.txt"
rc=0
n=0
for log in "$OUT"/lcd.composer_aot.*.log "$OUT"/lcd.voice_aot.*.log; do
  [ -f "$log" ] || continue
  case $log in
    *composer_aot*)
      what=composer
      grep -a "tune: " "$log" | sed 's/.*tune: //; s/\r//' > "$OUT/$what.got.txt" || true
      clocks=$(grep -ao "[0-9]* clocks a note" "$log" || true) ;;
    *)
      what=voice
      grep -ao "voice: [0-9]* -[0-9]*: [0-9 ]*" "$log" | sed 's/ *$//' \
        > "$OUT/$what.got.txt" || true
      clocks=$(grep -ao "[0-9]* clocks a frame" "$log" || true) ;;
  esac
  if [ -s "$OUT/$what.got.txt" ] && cmp -s "$OUT/$what.want.txt" "$OUT/$what.got.txt"; then
    echo "ok: ${what}_aot on eduSOC = libs.py's TFLite twin, $(wc -l < "$OUT/$what.want.txt")" \
      "line(s); $clocks"
    n=$((n + 1))
  else
    echo "ERROR: ${what}_aot: eduSOC and libs.py's TFLite twin differ"
    diff "$OUT/$what.want.txt" "$OUT/$what.got.txt" | head -6
    rc=1
  fi
  if [ $what = voice ] && [ "${clocks%% *}" -ge $FRAME ] 2>/dev/null; then
    echo "ERROR: voice_aot: $clocks, over the $FRAME of a 4 ms frame"
    rc=1
  fi
  grep -aq '^PASS' "$log" || rc=1
done
[ $n -gt 1 ] && [ $rc = 0 ] && echo "ALL PASS" || { echo "FAILED"; exit 1; }

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
