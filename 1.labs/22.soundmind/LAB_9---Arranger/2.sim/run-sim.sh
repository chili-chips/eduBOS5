#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, step 9: the arranger on the whole chip (lab_22_9), Verilator:
#   1. the card: a short sample bank (bank2board.py --small), the songs
#      (downbeat.py data) and ARRANGE.TXT: learn from SONGS songs, one tune
#      (SEED, VERSION), its first BARS bars at TEMPO (us a quarter)
#   2. the firmware: arranger.c (6.build: make app APP=arranger)
#   3. tb_lab_22_9: the chip plays it; every order to the voices into
#      orders.txt
#   4. arranger.py bench: the board's weights are downbeat.py's, its meter
#      the model's, its notes those of arrange.h on the PC, each within 1 ms
#
# env:  SONGS 8 (165: all, about 4 minutes more), SEED 2, VERSION 6, BARS 4, TEMPO 104000 (8 times as fast
#       as the board plays), WAVES 1: also tb_lab_22_9.fst
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
REPO=$(cd ../../../.. && pwd)
VERILATOR=${VERILATOR:-verilator}
WAVES=${WAVES:-0}
. "$REPO/6.build/hw_build.lint/sources.sh"

M=$REPO/5.sim/0.models
mapfile -t RTLS < <(cd "$REPO" && top_rtl 2.rtl arranger_lab22_9 | tr ' ' '\n' | grep . | sed "s|^|$REPO/|")
FILES=("$M/gowin_prims.sv" "${RTLS[@]}" "$M/sdram_model.sv" "$M/sd_card_model.sv" "$SIM/tb_lab_22_9.sv")

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT/sd"
cd "$OUT"

# 1. the card: each file as hex, a byte a line (sd_card_model)
python3 -B "$LAB/bank2board.py" --small sd/BANK.BIN
python3 -B "$LAB/downbeat.py" data sd/SONGS.BIN
printf 'songs %s\nseed %s\nversion %s\nbars %s\ntempo %s\ntunes 1\n' "${SONGS:-8}" "${SEED:-2}" \
  "${VERSION:-6}" "${BARS:-4}" "${TEMPO:-104000}" > sd/ARRANGE.TXT
for f in BANK.BIN SONGS.BIN ARRANGE.TXT; do
  od -An -v -tx1 -w1 "sd/$f" | tr -d ' ' > "sd/$f.hex"
  echo "$f sd/$f.hex $(stat -c %s "sd/$f")"
done > sd/files.lst

# 2. the firmware
make -s -C "$REPO/6.build" app APP=arranger > firmware.log 2>&1 || { cat firmware.log; exit 1; }
cp "$REPO/6.build/sw_build/arranger/imem.hex" arranger.hex

# 3. the chip; vmain.cpp: the assertions off until the bench's reset is over
echo "== sim: tb_lab_22_9, Verilator"
"$VERILATOR" --cc --exe --build -j 4 --prefix Vtb --timing --timescale 1ns/1ps -Wno-fatal \
  -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module tb_lab_22_9 --x-assign unique \
  --x-initial unique -I"$REPO/6.build/sw_build" -MAKEFLAGS OPT_FAST=-O3 -CFLAGS "-O2 -march=native" \
  $([ "$WAVES" = 1 ] && echo --trace-fst) -GWAVES="1'b$WAVES" --Mdir obj "${FILES[@]}" \
  "$REPO/5.sim/1.core/vmain.cpp" > build.log 2>&1 ||
  { echo "build failed: $OUT/build.log"; grep -m8 %Error build.log; exit 1; }
obj/Vtb +verilator+rand+reset+2 +verilator+seed+1 2>&1 | tee tb_lab_22_9.log
rc=0
grep -q '^PASS' tb_lab_22_9.log || rc=1

# 4. its notes against the PC's
python3 -B "$LAB/arranger.py" bench "$OUT" || rc=1

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
