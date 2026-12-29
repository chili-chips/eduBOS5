#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, bonus 2: a spectrogram on the MAC. On step 6's chip (lab_22_6,
# its bench tb_lab_22_6) the firmware 4.sw/examples/spectrum.c (6.build:
# make app, when the RISC-V gcc is here) makes a spectrogram of a test
# note of each instrument twice: a DFT on the MAC, an FFT in C. Then
# bonus 1's two models name each note, on the MAC. The firmware checks
# the MAC's DFT against a DFT in C; this script checks both spectrograms
# and the picks against spectrogram.py expect, and the table against
# spectrogram.py. Verilator.
#
# env:  N          the MAC's lanes (default 8)
#       WAVES      1: also the bench's .fst (open it in WaveCrux)
#       VERILATOR  default verilator
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
STEP6=$(cd ../../LAB_6---MacRing && pwd)
REPO=$(cd ../../../.. && pwd)
N=${N:-8}
VERILATOR=${VERILATOR:-verilator}
WAVES=${WAVES:-0}
. "$REPO/6.build/hw_build.lint/sources.sh"

M=$REPO/5.sim/0.models
OUT=${OUT:-$SIM/output}
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"
rc=0

python3 "$LAB/spectrogram.py" table --check
if command -v riscv-none-elf-gcc > /dev/null; then
  make -s -C "$REPO/6.build" app APP=spectrum > firmware.log 2>&1 || { cat firmware.log; exit 1; }
fi
cp "$REPO/6.build/sw_build/spectrum/imem.hex" spectrum.hex
python3 "$LAB/spectrogram.py" expect > spectrum.want.txt

mapfile -t RTLS < <(cd "$REPO" && top_rtl 2.rtl mac_lab22_6 | tr ' ' '\n' | grep . |
  sed "s|^|$REPO/|")
FILES=("$M/gowin_prims.sv" "${RTLS[@]}" "$M/sdram_model.sv" "$STEP6/2.sim/tb_lab_22_6.sv")
echo "== Verilator build: tb_lab_22_6, N = $N"
"$VERILATOR" --cc --exe --build -j 4 --prefix Vtb --timing --timescale 1ns/1ps -Wno-fatal \
  -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module tb_lab_22_6 --x-assign unique \
  --x-initial unique -I"$REPO/6.build/sw_build" -MAKEFLAGS OPT_FAST=-O3 \
  -CFLAGS "-O2 -march=native" $([ "$WAVES" = 1 ] && echo --trace-fst) -GWAVES="1'b$WAVES" \
  -GMAC_N="$N" --Mdir obj_dir.lab "${FILES[@]}" "$REPO/5.sim/1.core/vmain.cpp" \
  > build.lab.log 2>&1 ||
  { echo "build failed: $OUT/build.lab.log"; grep -m8 %Error build.lab.log; exit 1; }

log=sim.spectrum.log
obj_dir.lab/Vtb +verilator+rand+reset+2 +verilator+seed+1 +IMEM=spectrum.hex > $log 2>&1
grep -aq '^PASS' $log || { echo "ERROR: spectrum: no PASS ($OUT/$log)"; rc=1; }
grep -aE "UART\| (mac|fft|picks): " $log | sed 's/.*UART| //; s/\r//' > spectrum.got.txt
if cmp -s spectrum.want.txt spectrum.got.txt; then
  echo "ok: spectrum, N = $N: both spectrograms and the picks as spectrogram.py's"
  grep -a "UART| spectrum: " $log | grep -v done | sed 's/.*UART|/  /'
else
  echo "ERROR: spectrum: the output differs from spectrogram.py's"
  diff spectrum.want.txt spectrum.got.txt | head -4
  rc=1
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
