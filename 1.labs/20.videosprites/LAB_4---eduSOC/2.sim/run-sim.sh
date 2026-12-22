#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 20, part 4: the sprites on eduSOC. Two benches:
#   1. tb_spr_soc: the sprites' side, from the CPU's bus to the pixel
#      (spr_bridge, spr_soc: the engine with the collisions, the control
#      registers). Every pixel and every collision against a model, the
#      raster interrupt, the bus. JanusHDL and Verilator
#   2. tb_lab_20_4: the whole chip (lab_20_4) running its firmware,
#      4.sw/examples/sprites_bounce.c (6.build: make app APP=sprites_bounce,
#      when the RISC-V gcc is here): the balls bounce, the touches flash,
#      the raster interrupt splits the screen. Verilator (eduSOC is large)
#
# env:  SIMS         janushdl, verilator, or both (default)
#       TESTS        spr_soc lab_20_4 (default: both)
#       DUMP_FRAME   tb_spr_soc's checked frame for frame.ppm, default 0; -1: none
#       WAVES        1: also the benches' .fst (open them in WaveCrux)
#       JHDL         default jhdl;  VERILATOR  default verilator
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
REPO=$(cd ../../../.. && pwd)
SIMS=${SIMS:-janushdl verilator}
TESTS=${TESTS:-spr_soc lab_20_4}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
DUMP_FRAME=${DUMP_FRAME:-0}
WAVES=${WAVES:-0}
has() { case " $1 " in *" $2 "*) ;; *) return 1 ;; esac; }
has "$SIMS" janushdl || has "$SIMS" verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
. "$REPO/5.sim/jhdl-flags.sh"
. "$REPO/6.build/hw_build.lint/sources.sh"

S=$LAB/1.gowin/src
M=$REPO/5.sim/0.models
OUT=${OUT:-$SIM/output}
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"
rc=0

# 1. the sprites' side
if has "$TESTS" spr_soc; then
  RTL=("$REPO/1.labs/02.HDMI123/0.hdmi-core/hdmi_pkg.sv" "$REPO/2.rtl/3.eduSOC/soc_pkg.sv"
       "$REPO/2.rtl/3.eduSOC/soc_if.sv" "$S/generated/spr_csr_pkg.sv" "$S/generated/spr_csr.sv"
       "$S/spr_pkg.sv" "$S/line_buffer.sv" "$S/sprite_engine.sv" "$S/spr_soc.sv"
       "$S/spr_bridge.sv" "$SIM/tb_spr_soc.sv")
  for s in janushdl verilator; do
    has "$SIMS" $s || continue
    if [ $s = janushdl ]; then
      echo "== sim: tb_spr_soc, JanusHDL ${JHDL_FLAGS[*]}"
      "$JHDL" --top tb_spr_soc "${JHDL_FLAGS[@]}" --timescale 1ns/1ps -gDUMP_FRAME="$DUMP_FRAME" \
        -gWAVES="$WAVES" "${RTL[@]}" 2>&1 | tee sim.spr_soc.jhdl.log
      grep -q '^PASS' sim.spr_soc.jhdl.log || rc=1
    else
      echo "== sim: tb_spr_soc, Verilator"
      "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_spr_soc \
        $([ "$WAVES" = 1 ] && echo --trace-fst) -GDUMP_FRAME="$DUMP_FRAME" -GWAVES="1'b$WAVES" \
        --Mdir obj_dir.spr_soc -o Vtb "${RTL[@]}" > build.spr_soc.log 2>&1 ||
        { echo "build failed: $OUT/build.spr_soc.log"; exit 1; }
      obj_dir.spr_soc/Vtb 2>&1 | tee sim.spr_soc.log
      grep -q '^PASS' sim.spr_soc.log || rc=1
    fi
    DUMP_FRAME=-1  # frame.ppm from the first simulator only
  done
fi

# 2. the chip and its firmware
if has "$TESTS" lab_20_4 && has "$SIMS" verilator; then
  if command -v riscv-none-elf-gcc > /dev/null; then
    make -s -C "$REPO/6.build" app APP=sprites_bounce > firmware.log 2>&1 ||
      { cat firmware.log; exit 1; }
  fi
  cp "$REPO/6.build/sw_build/sprites_bounce/imem.hex" sprites_bounce.hex
  mapfile -t RTLS < <(cd "$REPO" && top_rtl 2.rtl sprite_lab20_4 | tr ' ' '\n' | grep . |
    grep -v '/fpga_hdmi_pll\.sv$' | sed "s|^|$REPO/|")
  FILES=("$M/gowin_prims.sv" "${RTLS[@]}" "$REPO/1.labs/21.TetriSaraj-Full/2.sim/hdmi_fast.sv"
         "$M/sdram_model.sv" "$M/video_png.sv" "$SIM/tb_lab_20_4.sv")
  echo "== sim: tb_lab_20_4, Verilator"
  "$VERILATOR" --cc --exe --build -j 4 --prefix Vtb --timing --timescale 1ns/1ps -Wno-fatal \
    -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module tb_lab_20_4 --x-assign unique \
    --x-initial unique -I"$REPO/6.build/sw_build" -MAKEFLAGS OPT_FAST=-O3 -CFLAGS "-O2 -march=native" \
    $([ "$WAVES" = 1 ] && echo --trace-fst) -GWAVES="1'b$WAVES" -LDFLAGS -lz --Mdir obj_dir.lab_20_4 \
    "${FILES[@]}" "$M/video_png.cpp" "$REPO/5.sim/1.core/vmain.cpp" > build.lab_20_4.log 2>&1 ||
    { echo "build failed: $OUT/build.lab_20_4.log"; grep -m8 %Error build.lab_20_4.log; exit 1; }
  obj_dir.lab_20_4/Vtb +verilator+rand+reset+2 +verilator+seed+1 2>&1 | tee sim.lab_20_4.log
  grep -q '^PASS' sim.lab_20_4.log || rc=1
fi

[ -f frame.ppm ] && echo "picture: $OUT/frame.ppm"
[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
