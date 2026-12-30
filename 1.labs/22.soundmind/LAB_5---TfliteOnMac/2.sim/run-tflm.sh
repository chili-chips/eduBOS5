#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, step 5: TFLite Micro with its FULLY_CONNECTED kernel on mac4.
#   1. TFLite Micro twice (LAB_2's tflm/build.sh): as it comes, and with
#      tflm/mac4/fully_connected.cc in place of the reference kernel
#   2. step 2's two programs (composer_tflm.c, voice_tflm.c) linked with each
#   3. each on the ISS, wyvernSemi's rv32 with eduBOS5's 3-state timing and
#      step 4's mac4 (LAB_2's iss/iss-clocks.cpp): its clocks
#   4. its tune or its gains against its twin in Python (libs.py): both
#      libraries must give the same, note for note and gain for gain
#   5. the same model compiled ahead (LAB_2's aot/aot.py), no interpreter,
#      its dot products on mac4 (AOT_KERNEL=mac4): the same again
#
# The programs need more than eduSOC's 32 KB of IMEM (step 2), so the ISS
# runs them, not the eduSOC bench.
#
# env:  IMEM_BYTES  IMEM for the builds (default 65536)
#       OUT         the output folder (default 2.sim/output)
# Exit 0 only when all pass.

set -euo pipefail
cd "$(dirname "$0")"
LAB=$(cd .. && pwd)
REPO=$(cd ../../../.. && pwd)
LIB22=$LAB/../LAB_2---Libraries
OUT=${OUT:-$LAB/2.sim/output}
IMEM_BYTES=${IMEM_BYTES:-65536}
rm -rf "$OUT"
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)

[ -f "$LIB22/tflm/build/libtflm.a" ] || bash "$LIB22/tflm/build.sh"
KERNELS="$LAB/tflm/mac4" bash "$LIB22/tflm/build.sh"

# the ISS, as step 2 builds it
WS=$REPO/5.sim/0.models/wyvernsemi
cp -r "$WS/rv32/src" "$OUT/iss-src"
patch -s -p0 -d "$OUT/iss-src" < "$WS/rv32-fixes.patch"
g++ -O2 -std=c++17 -w -I"$OUT/iss-src" -I"$REPO/5.sim/4.soc-vproc/iss" \
  -I"$REPO/6.build/csr_build/generated-files" -o "$OUT/iss-clocks" "$LIB22/iss/iss-clocks.cpp" \
  "$OUT"/iss-src/*.cpp

rc=0
for app in composer_tflm voice_tflm; do
  what=${app%%_*}
  if [ "$what" = composer ]; then
    want=$(python3 "$LIB22/libs.py" tune tflm 1 | cut -d' ' -f1-16)
  else
    want=$(python3 "$LIB22/libs.py" frames tflm)
  fi
  for lib in libtflm libtflm_mac4 aot_mac4; do
    prog=$app  # aot_mac4: the model compiled ahead, its dot products on mac4
    [ $lib = aot_mac4 ] && prog=${what}_aot
    make -s -C "$REPO/6.build" app APP=$prog TFLM_LIB=$lib AOT_KERNEL=mac4 \
      SW_BLD="$OUT/$lib" IMEM_BYTES="$IMEM_BYTES" > "$OUT/$app.$lib.log" 2>&1 ||
      { cat "$OUT/$app.$lib.log"; exit 1; }
    log=$OUT/$app.$lib.iss.log
    "$OUT/iss-clocks" "$OUT/$lib/$prog/$prog.bin" "$what: done" 2>&1 | tr -d '\r' > "$log" ||
      { echo "ERROR: $app ($lib) on the ISS:"; tail -5 "$log"; rc=1; continue; }
    if [ "$what" = composer ]; then
      got=$(grep -a "^tune: " "$log" | sed 's/^tune: //')
      clocks=$(grep -ao "[0-9]* clocks a note" "$log")
    else
      got=$(grep -ao "voice: [0-9]* -[0-9]*: [0-9 ]*" "$log" | sed 's/ *$//')
      clocks=$(grep -ao "[0-9]* clocks a frame" "$log")
    fi
    bytes=$(riscv-none-elf-size "$OUT/$lib/$prog/$prog.elf" | awk 'NR == 2 {print $1}')
    if [ -n "$got" ] && [ "$got" = "$want" ]; then
      echo "ok: $app, $lib: as libs.py, $(echo "$got" | wc -l) line(s); $clocks; $bytes bytes of code"
    else
      echo "ERROR: $app, $lib: the ISS and libs.py differ"
      diff <(echo "$want") <(echo "$got") | head -6
      rc=1
    fi
  done
done
[ $rc = 0 ] && echo "ALL PASS" || { echo "FAILED"; exit 1; }

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
