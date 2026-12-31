#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# CPU123 lab 18: the cache sweep. Which size, line and ways pay?
#   1. TetriSaraj from the SDRAM on the eduSOC bench (Verilator, PLUS_ICACHE,
#      soc_pkg's size and line): its checks, its fetch addresses
#      (+ICACHE_TRACE), and what a miss costs, measured: the clocks a fill
#      waits for each word, and the clocks around it
#   2. lab 22's composer (our int8 C) and the TFLite Micro programs
#      (composer_tflm, voice_tflm: the interpreter, 52 KB and more) on the ISS
#   3. every fetch of each through 24 caches (icache-sweep.cpp): 1 to 8 KB,
#      8- to 32-byte lines, direct-mapped and 2-way
#   4. the table: the hit rate, and the clocks a miss adds to each
#      instruction (the measured cost, scaled to the line); for the ISS
#      programs also the clocks per instruction, from the ISS's 3-state
#      clocks
# Out: $OUT/sweep.txt (default 2.sim/output).
#
# usage: [OUT=<dir>] [PROGS="tetris composer composer_tflm voice_tflm"] bash run-sweep.sh
# Needs the firmware toolchain (riscv-none-elf-gcc), g++, Verilator, and
# lab 22's TFLite Micro build (LAB_2---Libraries/tflm/build.sh).
set -euo pipefail
cd "$(dirname "$0")"
LAB=$(cd .. && pwd)
REPO=$(cd ../../../.. && pwd)
OUT=${OUT:-$LAB/2.sim/output}
PROGS=${PROGS:-tetris composer composer_tflm voice_tflm}
rm -rf "$OUT"
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)

# the sweep on the ISS, as lab 22 builds its ISS
WS=$REPO/5.sim/0.models/wyvernsemi
cp -r "$WS/rv32/src" "$OUT/iss-src"
patch -s -p0 -d "$OUT/iss-src" < "$WS/rv32-fixes.patch"
g++ -O2 -std=c++17 -w -I"$OUT/iss-src" -I"$REPO/5.sim/4.soc-vproc/iss" \
  -I"$REPO/6.build/csr_build/generated-files" -o "$OUT/icache-sweep" "$LAB/2.sim/icache-sweep.cpp" \
  "$OUT"/iss-src/*.cpp

# 1. TetriSaraj from the SDRAM: the bench, its trace, the cost of a miss
# the build's line, in words: a fill reads that many
line_words=$(($(sed -nE 's/.*ICACHE_LINE_BUILD *= *([0-9]+);.*/\1/p' "$REPO/2.rtl/3.eduSOC/soc_pkg.sv") / 4))
fill_word=0 fill_more=0
for p in $PROGS; do
  [ "$p" = tetris ] || continue
  make -s -C "$REPO/6.build" app APP=tetris SDRAM_CODE=1 SW_BLD="$OUT/sdram" > "$OUT/tetris.build.log" 2>&1 ||
    { cat "$OUT/tetris.build.log"; exit 1; }
  SW="$OUT/sdram" TB_PARAMS=-GPLUS_ICACHE=1 ICACHE_TRACE="$OUT/tetris.trace" SIMS=verilator \
    APPS=tetris BUILDS=lcd WORK="$OUT/soc" bash "$REPO/5.sim/2.soc-rtl/run-soc.sh" > "$OUT/tetris.soc.log" 2>&1 ||
    { tail -20 "$OUT/tetris.soc.log"; echo "ERROR: tetris from the SDRAM failed"; exit 1; }
  # "icache: F fetches, S from the SDRAM, M line fills (C clocks), W clocks waited"
  read -r m c w < <(grep -ah "^icache: " "$OUT"/soc/lcd.tetris.verilator.log |
    sed -E 's/.* ([0-9]+) line fills \(([0-9]+) clocks\), ([0-9]+) clocks waited.*/\1 \2 \3/')
  fill_word=$(awk -v m="$m" -v c="$c" -v n="$line_words" 'BEGIN { printf "%.2f", c / m / n }')
  fill_more=$(awk -v m="$m" -v c="$c" -v w="$w" 'BEGIN { printf "%.2f", (w - c) / m }')
  echo "tetris: $(grep -ah '^icache: ' "$OUT"/soc/lcd.tetris.verilator.log)"
  echo "a miss: $fill_more clocks + $fill_word a word of the line"
  "$OUT/icache-sweep" --trace "$OUT/tetris.trace" | grep '^sweep ' | sed 's/^/tetris /' > "$OUT/tetris.sweep"
done
if [ "$fill_word" = 0 ]; then  # no bench run: the cost as measured for the README
  fill_word=${FILL_WORD:?no tetris run: give FILL_WORD and FILL_MORE}
  fill_more=${FILL_MORE:?}
fi

# 2. the ISS programs
for p in $PROGS; do
  [ "$p" != tetris ] || continue
  make -s -C "$REPO/6.build" app APP="$p" SW_BLD="$OUT/big" IMEM_BYTES=65536 \
    > "$OUT/$p.build.log" 2>&1 || { cat "$OUT/$p.build.log"; exit 1; }
  "$OUT/icache-sweep" --iss "$OUT/big/$p/$p.bin" "${p%%_*}: done" 2> "$OUT/$p.iss.err" |
    tr -d '\r' > "$OUT/$p.iss.log" || { tail -5 "$OUT/$p.iss.err"; exit 1; }
  grep '^sweep ' "$OUT/$p.iss.log" | sed "s/^/$p /" > "$OUT/$p.sweep"
done

# 3. the table
{
  echo "a miss: $fill_more clocks + $fill_word a word"
  printf "%-14s %3s %5s %4s %8s %10s %7s\n" program KB line ways "hit %" "+clk/inst" CPI
  cat "$OUT"/*.sweep | awk -v fw="$fill_word" -v fm="$fill_more" '{
    prog = $1; kb = $3; ln = $4; ways = $5; n = $6; miss = $7; clk = $8
    pen  = fm + fw * ln / 4
    add  = miss * pen / n
    cpi  = (clk > 0) ? sprintf("%.3f", (clk + miss * pen) / n) : "-"
    printf "%-14s %3d %5d %4d %8.2f %10.3f %7s\n", prog, kb, ln, ways, 100 * (n - miss) / n, add, cpi
  }'
} | tee "$OUT/sweep.txt"

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
