#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 20, part 6: the Copper and the blitter. Two benches:
#   1. tb_copper_blit: the sprites' side from the CPU's bus (spr_bridge,
#      spr_soc: part 4's engine, the Copper, the blitter). The Copper's
#      writes against its list, line by line; the blitter's glyphs against
#      a model. JanusHDL and Verilator
#   2. tb_lab_20_6: the whole chip (lab_20_6) running its firmware,
#      4.sw/examples/sprites_copper.c (6.build: make app APP=sprites_copper,
#      when the RISC-V gcc is here): the Copper's bands with the CPU idle,
#      then the bobs, soft and blitted, beside a sprite. Verilator (eduSOC
#      is large)
#
# env:  SIMS         janushdl, verilator, or both (default)
#       TESTS        copper_blit lab_20_6 (default: both)
#       WAVES        1: also the benches' .fst (open them in WaveCrux)
#       JHDL         default jhdl;  VERILATOR  default verilator
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
REPO=$(cd ../../../.. && pwd)
SIMS=${SIMS:-janushdl verilator}
TESTS=${TESTS:-copper_blit lab_20_6}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
WAVES=${WAVES:-0}
has() { case " $1 " in *" $2 "*) ;; *) return 1 ;; esac; }
has "$SIMS" janushdl || has "$SIMS" verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
. "$REPO/5.sim/jhdl-flags.sh"
. "$REPO/6.build/hw_build.lint/sources.sh"

S=$LAB/1.gowin/src
P4=$(cd "$LAB/../LAB_4---eduSOC/1.gowin/src" && pwd)
M=$REPO/5.sim/0.models
OUT=${OUT:-$SIM/output}
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"
rc=0

# 1. the sprites' side: the Copper and the blitter
if has "$TESTS" copper_blit; then
  RTL=("$REPO/1.labs/02.HDMI123/0.hdmi-core/hdmi_pkg.sv" "$REPO/2.rtl/3.eduSOC/soc_pkg.sv"
       "$REPO/2.rtl/1.lib/video/video_pkg.sv" "$REPO/2.rtl/3.eduSOC/soc_if.sv"
       "$S/generated/spr6_csr_pkg.sv" "$S/generated/spr6_csr.sv" "$P4/spr_pkg.sv"
       "$S/cb_pkg.sv" "$P4/line_buffer.sv" "$P4/sprite_engine.sv" "$S/copper.sv"
       "$S/blitter.sv" "$S/spr_soc.sv" "$P4/spr_bridge.sv" "$SIM/tb_copper_blit.sv")
  for s in janushdl verilator; do
    has "$SIMS" $s || continue
    if [ $s = janushdl ]; then
      echo "== sim: tb_copper_blit, JanusHDL ${JHDL_FLAGS[*]}"
      "$JHDL" --top tb_copper_blit "${JHDL_FLAGS[@]}" --timescale 1ns/1ps -gWAVES="$WAVES" \
        "${RTL[@]}" 2>&1 | tee sim.copper_blit.jhdl.log
      grep -q '^PASS' sim.copper_blit.jhdl.log || rc=1
    else
      echo "== sim: tb_copper_blit, Verilator"
      "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_copper_blit \
        $([ "$WAVES" = 1 ] && echo --trace-fst) -GWAVES="1'b$WAVES" \
        --Mdir obj_dir.copper_blit -o Vtb "${RTL[@]}" > build.copper_blit.log 2>&1 ||
        { echo "build failed: $OUT/build.copper_blit.log"; grep -m8 %Error build.copper_blit.log; exit 1; }
      obj_dir.copper_blit/Vtb 2>&1 | tee sim.copper_blit.log
      grep -q '^PASS' sim.copper_blit.log || rc=1
    fi
  done
fi

# 2. the chip and its firmware
if has "$TESTS" lab_20_6 && has "$SIMS" verilator; then
  if command -v riscv-none-elf-gcc > /dev/null; then
    make -s -C "$REPO/6.build" app APP=sprites_copper > firmware.log 2>&1 ||
      { cat firmware.log; exit 1; }
  fi
  cp "$REPO/6.build/sw_build/sprites_copper/imem.hex" sprites_copper.hex
  mapfile -t RTLS < <(cd "$REPO" && top_rtl 2.rtl sprite_lab20_6 | tr ' ' '\n' | grep . |
    grep -v '/fpga_hdmi_pll\.sv$' | sed "s|^|$REPO/|")
  FILES=("$M/gowin_prims.sv" "${RTLS[@]}" "$REPO/1.labs/21.TetriSaraj-Full/2.sim/hdmi_fast.sv"
         "$M/sdram_model.sv" "$M/video_png.sv" "$SIM/tb_lab_20_6.sv")
  echo "== sim: tb_lab_20_6, Verilator"
  "$VERILATOR" --cc --exe --build -j 4 --prefix Vtb --timing --timescale 1ns/1ps -Wno-fatal \
    -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module tb_lab_20_6 --x-assign unique \
    --x-initial unique -I"$REPO/6.build/sw_build" -MAKEFLAGS OPT_FAST=-O3 -CFLAGS "-O2 -march=native" \
    $([ "$WAVES" = 1 ] && echo --trace-fst) -GWAVES="1'b$WAVES" -LDFLAGS -lz --Mdir obj_dir.lab_20_6 \
    "${FILES[@]}" "$M/video_png.cpp" "$REPO/5.sim/1.core/vmain.cpp" > build.lab_20_6.log 2>&1 ||
    { echo "build failed: $OUT/build.lab_20_6.log"; grep -m8 %Error build.lab_20_6.log; exit 1; }
  obj_dir.lab_20_6/Vtb +verilator+rand+reset+2 +verilator+seed+1 2>&1 | tee sim.lab_20_6.log
  grep -q '^PASS' sim.lab_20_6.log || rc=1
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
