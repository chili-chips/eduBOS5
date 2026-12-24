#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, part 1: the network composer on eduSOC, against its twin in Python:
#   1. composer_table.h is what quant.py makes of composer.pt
#   2. the firmware, 4.sw/examples/composer.c (make app APP=composer in 6.build,
#      when riscv-none-elf-gcc is on PATH; else the image there)
#   3. eduSOC runs it (5.sim/2.soc-rtl): four tunes on the console
#   4. each tune is quant.py's for that seed, note for note
#
# env:  SIMS   verilator (default), janushdl, or both
#       CPU    rtl (default: eduBOS5), native or iss (VProc)
#       OUT    the output folder (default 2.sim/output)
# Exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
LAB=$(cd .. && pwd)
REPO=$(cd ../../../.. && pwd)
OUT=${OUT:-$LAB/2.sim/output}
rm -rf "$OUT"
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)

python3 "$LAB/quant.py" table --check
if command -v riscv-none-elf-gcc > /dev/null; then
  make -s -C "$REPO/6.build" app APP=composer > "$OUT/firmware.log" 2>&1 ||
    { cat "$OUT/firmware.log"; exit 1; }
fi
SIMS="${SIMS:-verilator}" APPS=composer WORK="$OUT" bash "$REPO/5.sim/2.soc-rtl/run-soc.sh" || true

rc=0
n=0
for log in "$OUT"/lcd.composer.*.log; do
  [ -f "$log" ] || continue
  for seed in 1 2 3 4; do
    want=$(python3 "$LAB/quant.py" tune $seed)
    got=$(grep -a "tune: " "$log" | sed 's/.*tune: //; s/\r//' | sed -n "${seed}p")
    if [ "$got" = "$want" ]; then
      echo "ok: seed $seed, $(echo "$want" | wc -w) notes as quant.py's;$(
        grep -a "seed $seed:" "$log" | sed 's/.*notes,//')"
      n=$((n + 1))
    else
      echo "ERROR: seed $seed: quant.py:  $want"
      echo "       the chip:      $got"
      rc=1
    fi
  done
  grep -aq '^PASS' "$log" || rc=1
done
[ $n -gt 0 ] && [ $rc = 0 ] && echo "ALL PASS" || { echo "FAILED"; exit 1; }
