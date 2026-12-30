#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, part 2: the composer and the voice three ways, on eduBOS5's
# instruction set: our int8 C (step 1), emlearn, TFLite Micro, and TFLite
# Micro's model compiled ahead, with no interpreter (aot/aot.py).
#   1. the C headers are what libs.py makes of composer.pt and voice.pt, and
#      the AOT nets what aot.py makes of the .tflite files
#   2. TFLite Micro built for RV32IM (tflm/build.sh), once
#   3. each program linked for eduSOC's IMEM (soc_pkg.sv, 32 KB): does it fit?
#   4. and linked with IMEM_BYTES (default 64 KB), for the ISS: wyvernSemi's
#      rv32 with eduBOS5's 3-state timing (iss/iss-clocks.cpp)
#   5. its tune or its gains, against its twin in Python, note for note and
#      gain for gain; its clocks; its bytes (sizes.py)
#
# The eduSOC bench runs our own C (LAB_1's run-sim.sh and run-voice.sh)
# and the AOT programs (run-aot.sh). The ISS counts every program's clocks,
# ours too, to compare with the bench. emlearn's fit in 32 KB; TFLite
# Micro's do not; compiled ahead, they do.
#
# env:  IMEM_BYTES  IMEM for the ISS builds (default 65536)
#       OUT         the output folder (default 2.sim/output)
# Exit 0 only when all pass.

set -euo pipefail
cd "$(dirname "$0")"
LAB=$(cd .. && pwd)
REPO=$(cd ../../../.. && pwd)
OUT=${OUT:-$LAB/2.sim/output}
IMEM_BYTES=${IMEM_BYTES:-65536}
rm -rf "$OUT"
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)

python3 "$LAB/libs.py" c --check
python3 "$LAB/aot/aot.py" c --check
[ -f "$LAB/tflm/build/libtflm.a" ] || bash "$LAB/tflm/build.sh"

# the ISS, as LAB_11 of CPU123 builds it
WS=$REPO/5.sim/0.models/wyvernsemi
cp -r "$WS/rv32/src" "$OUT/iss-src"
patch -s -p0 -d "$OUT/iss-src" < "$WS/rv32-fixes.patch"
g++ -O2 -std=c++17 -w -I"$OUT/iss-src" -I"$REPO/5.sim/4.soc-vproc/iss" \
  -I"$REPO/6.build/csr_build/generated-files" -o "$OUT/iss-clocks" "$LAB/iss/iss-clocks.cpp" \
  "$OUT"/iss-src/*.cpp

rc=0
printf "%-14s %-26s %8s %8s %8s %8s %8s %8s %8s\n" program "eduSOC IMEM" weights library \
  float libm/c ours IMEM DMEM > "$OUT/sizes.txt"
for app in composer voice composer_eml voice_eml composer_tflm voice_tflm composer_aot voice_aot; do
  # eduSOC as it is
  if make -s -C "$REPO/6.build" app APP=$app SW_BLD="$OUT/soc" > "$OUT/$app.soc.log" 2>&1; then
    fit=fits
  else
    over=$(grep -o "overflowed by [0-9]* bytes" "$OUT/$app.soc.log" | head -1 | grep -o "[0-9]*") ||
      { cat "$OUT/$app.soc.log"; exit 1; }
    fit="$over bytes too many"
  fi
  # for the ISS
  make -s -C "$REPO/6.build" app APP=$app SW_BLD="$OUT/big" IMEM_BYTES="$IMEM_BYTES" \
    > "$OUT/$app.big.log" 2>&1 || { cat "$OUT/$app.big.log"; exit 1; }
  printf "%-14s %-26s %s\n" "$app" "$fit" "$(python3 "$LAB/sizes.py" "$OUT/big/$app/$app.map")" \
    >> "$OUT/sizes.txt"
  "$OUT/iss-clocks" "$OUT/big/$app/$app.bin" "${app%%_*}: done" 2>&1 |
    tr -d '\r' > "$OUT/$app.iss.log" ||
    { echo "ERROR: $app on the ISS:"; tail -5 "$OUT/$app.iss.log"; rc=1; continue; }

  lib=${app#*_}
  [ "$lib" = aot ] && lib=tflm  # compiled ahead: the same model, the same twin
  case $app in
    composer)
      want=$(python3 "$LAB/../LAB_1---Int8C/quant.py" tune 1)
      got=$(grep -a "^tune: " "$OUT/$app.iss.log" | head -1 | sed 's/^tune: //')
      clocks=$(grep -ao "seed 1: [0-9]* notes, [0-9]* clocks each" "$OUT/$app.iss.log" |
        grep -o "[0-9]* clocks") ;;
    composer_*)
      want=$(python3 "$LAB/libs.py" tune "$lib" 1 | cut -d' ' -f1-16)
      got=$(grep -a "^tune: " "$OUT/$app.iss.log" | sed 's/^tune: //')
      clocks=$(grep -ao "[0-9]* clocks a note" "$OUT/$app.iss.log" | grep -o "[0-9]* clocks") ;;
    voice*)
      if [ $app = voice ]; then python3 "$LAB/../LAB_1---Int8C/vquant.py" frames
      else python3 "$LAB/libs.py" frames "$lib"; fi > "$OUT/$app.want.txt"
      want=$(cat "$OUT/$app.want.txt")
      got=$(grep -ao "voice: [0-9]* -[0-9]*: [0-9 ]*" "$OUT/$app.iss.log" | sed 's/ *$//')
      clocks=$(grep -ao "[0-9]* clocks a frame" "$OUT/$app.iss.log" | grep -o "[0-9]* clocks") ;;
  esac
  arena=$(grep -ao ", arena [0-9]* bytes" "$OUT/$app.iss.log" || true)
  if [ -n "$got" ] && [ "$got" = "$want" ]; then
    echo "ok: $app on the ISS = its Python twin, $(echo "$got" | wc -l) line(s);" \
      "$clocks a ${app%%_*} step$arena; $fit in eduSOC"
  else
    echo "ERROR: $app: the ISS and its Python twin differ"
    diff <(echo "$want") <(echo "$got") | head -6
    rc=1
  fi
done
echo
cat "$OUT/sizes.txt"
[ $rc = 0 ] && echo "ALL PASS" || { echo "FAILED"; exit 1; }
