#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, bonus 1: which instrument? On step 3's chip (lab_22_3, its bench
# tb_lab_22_3) the firmware 4.sw/examples/instrument.c (6.build: make app,
# when the RISC-V gcc is here) names every test note twice, by the
# correlator and by the network, each on the CPU and on the MAC array.
# The firmware checks the MAC against the CPU; this script checks the
# picks against correlator.py expect, and the table against correlator.py.
# Verilator.
#
# env:  N          the MAC's lanes (default 8)
#       WAVES      1: also the bench's .fst (open it in WaveCrux)
#       VERILATOR  default verilator
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
STEP3=$(cd ../../LAB_3---MacArray && pwd)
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

python3 "$LAB/correlator.py" table --check
if command -v riscv-none-elf-gcc > /dev/null; then
  make -s -C "$REPO/6.build" app APP=instrument > firmware.log 2>&1 || { cat firmware.log; exit 1; }
fi
cp "$REPO/6.build/sw_build/instrument/imem.hex" instrument.hex
python3 "$LAB/correlator.py" expect > picks.want.txt

mapfile -t RTLS < <(cd "$REPO" && top_rtl 2.rtl mac_lab22_3 | tr ' ' '\n' | grep . |
  sed "s|^|$REPO/|")
FILES=("$M/gowin_prims.sv" "${RTLS[@]}" "$M/sdram_model.sv" "$STEP3/2.sim/tb_lab_22_3.sv")
echo "== Verilator build: tb_lab_22_3, N = $N"
"$VERILATOR" --cc --exe --build -j 4 --prefix Vtb --timing --timescale 1ns/1ps -Wno-fatal \
  -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module tb_lab_22_3 --x-assign unique \
  --x-initial unique -I"$REPO/6.build/sw_build" -MAKEFLAGS OPT_FAST=-O3 \
  -CFLAGS "-O2 -march=native" $([ "$WAVES" = 1 ] && echo --trace-fst) -GWAVES="1'b$WAVES" \
  -GMAC_N="$N" --Mdir obj_dir.lab "${FILES[@]}" "$REPO/5.sim/1.core/vmain.cpp" \
  > build.lab.log 2>&1 ||
  { echo "build failed: $OUT/build.lab.log"; grep -m8 %Error build.lab.log; exit 1; }

log=sim.instrument.log
obj_dir.lab/Vtb +verilator+rand+reset+2 +verilator+seed+1 +IMEM=instrument.hex > $log 2>&1
grep -aq '^PASS' $log || { echo "ERROR: instrument: no PASS ($OUT/$log)"; rc=1; }
grep -aE "UART\| (corr|net): " $log | sed 's/.*UART| //; s/\r//' > picks.got.txt
if cmp -s picks.want.txt picks.got.txt; then
  echo "ok: instrument, N = $N: every pick as correlator.py's"
  grep -a "UART| instrument: " $log | grep -v done | sed 's/.*UART|/  /'
else
  echo "ERROR: instrument: the picks differ from correlator.py's"
  diff picks.want.txt picks.got.txt | head -4
  rc=1
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
