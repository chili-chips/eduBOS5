#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, part 1: the voice network on eduSOC, against its twin in Python:
#   1. voice_table.h is what vquant.py makes of voice.pt
#   2. the firmware, 4.sw/examples/voice.c (make app APP=voice in 6.build,
#      when riscv-none-elf-gcc is on PATH; else the image there)
#   3. eduSOC runs it (5.sim/2.soc-rtl): the gains of the bench's frames
#   4. each frame's 32 gains are vquant.py's
#
# env:  SIMS   verilator (default), janushdl, or both
#       CPU    rtl (default: eduBOS5), native or iss (VProc)
#       OUT    the output folder (default 2.sim/output-voice)
# Exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
LAB=$(cd .. && pwd)
REPO=$(cd ../../../.. && pwd)
OUT=${OUT:-$LAB/2.sim/output-voice}
rm -rf "$OUT"
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)

python3 "$LAB/vquant.py" table --check
if command -v riscv-none-elf-gcc > /dev/null; then
  make -s -C "$REPO/6.build" app APP=voice > "$OUT/firmware.log" 2>&1 ||
    { cat "$OUT/firmware.log"; exit 1; }
fi
SIMS="${SIMS:-verilator}" APPS=voice WORK="$OUT" bash "$REPO/5.sim/2.soc-rtl/run-soc.sh" || true

python3 "$LAB/vquant.py" frames > "$OUT/want.txt"
rc=0
n=0
for log in "$OUT"/lcd.voice.*.log; do
  [ -f "$log" ] || continue
  grep -ao "voice: [0-9]* -[0-9]*: [0-9 ]*" "$log" | sed 's/ *$//' > "$OUT/got.txt" || true
  if cmp -s "$OUT/want.txt" "$OUT/got.txt"; then
    echo "ok: $(wc -l < "$OUT/want.txt") frames as vquant.py's;$(
      grep -ao "voice: [0-9]* clocks a frame" "$log" | sed 's/voice://')"
    n=$((n + 1))
  else
    echo "ERROR: the gains differ from vquant.py's:"
    diff "$OUT/want.txt" "$OUT/got.txt" | head -6
    rc=1
  fi
  grep -aq '^PASS' "$log" || rc=1
done
[ $n -gt 0 ] && [ $rc = 0 ] && echo "ALL PASS" || { echo "FAILED"; exit 1; }
