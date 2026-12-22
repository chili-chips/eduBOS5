#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 20, part 5: multiplexing and flicker. Part 4's hardware runs a new
# program, 4.sw/examples/sprites_multiplex.c (6.build: make app
# APP=sprites_multiplex, when the RISC-V gcc is here). One bench,
# tb_lab_20_5: the whole chip, Verilator (eduSOC is large; part 4's
# tb_spr_soc covers the hardware on JanusHDL too).
#
# env:  SIMS       runs when it names verilator (default); CI's JanusHDL leg skips it
#       WAVES      1: also tb_lab_20_5.fst (open it in WaveCrux)
#       VERILATOR  default verilator
# Output in 2.sim/output; exit 0 only when it passes.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
REPO=$(cd ../../../.. && pwd)
VERILATOR=${VERILATOR:-verilator}
WAVES=${WAVES:-0}
case " ${SIMS:-verilator} " in
  *" verilator "*) ;;
  *) echo "tb_lab_20_5: a Verilator bench; SIMS=$SIMS has none: skipped"; exit 0 ;;
esac
. "$REPO/6.build/hw_build.lint/sources.sh"

M=$REPO/5.sim/0.models
OUT=${OUT:-$SIM/output}
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

if command -v riscv-none-elf-gcc > /dev/null; then
  make -s -C "$REPO/6.build" app APP=sprites_multiplex > firmware.log 2>&1 ||
    { cat firmware.log; exit 1; }
fi
cp "$REPO/6.build/sw_build/sprites_multiplex/imem.hex" sprites_multiplex.hex
mapfile -t RTLS < <(cd "$REPO" && top_rtl 2.rtl sprite_lab20_4 | tr ' ' '\n' | grep . |
  grep -v '/fpga_hdmi_pll\.sv$' | sed "s|^|$REPO/|")
FILES=("$M/gowin_prims.sv" "${RTLS[@]}" "$REPO/1.labs/21.TetriSaraj-Full/2.sim/hdmi_fast.sv"
       "$M/sdram_model.sv" "$M/video_png.sv" "$SIM/tb_lab_20_5.sv")
echo "== sim: tb_lab_20_5, Verilator"
"$VERILATOR" --cc --exe --build -j 4 --prefix Vtb --timing --timescale 1ns/1ps -Wno-fatal \
  -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module tb_lab_20_5 --x-assign unique \
  --x-initial unique -I"$REPO/6.build/sw_build" -MAKEFLAGS OPT_FAST=-O3 -CFLAGS "-O2 -march=native" \
  $([ "$WAVES" = 1 ] && echo --trace-fst) -GWAVES="1'b$WAVES" -LDFLAGS -lz --Mdir obj_dir \
  "${FILES[@]}" "$M/video_png.cpp" "$REPO/5.sim/1.core/vmain.cpp" > build.log 2>&1 ||
  { echo "build failed: $OUT/build.log"; grep -m8 %Error build.log; exit 1; }
obj_dir/Vtb +verilator+rand+reset+2 +verilator+seed+1 2>&1 | tee sim.log
if grep -q '^PASS' sim.log; then
  echo "ALL PASS"
else
  echo "FAILED"
  exit 1
fi
