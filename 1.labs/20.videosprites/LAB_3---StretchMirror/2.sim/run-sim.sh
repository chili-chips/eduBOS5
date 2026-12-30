#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 20, part 3, stretch, mirror, animation, in JanusHDL (Verilator the backup):
#   1. lint of the lab's top, the sprite engine, lab 3's frame buffer and
#      the HDMI core, then the HDMI bench (02.HDMI123's tb_hdmi.sv): the timing at
#      the HDMI pins, in MODE_1280X720_RB2
#   2. the sprite bench (tb_lab_20_3.sv), twice: 16 sprites a line (the
#      show, the bus read-back, the scenes: mirror, stretch, time over,
#      behind, animation, clipping), then 4 a line (LINE_MAX=4, the show
#      only). Every pixel against a model; frame.ppm, a picture
#
# env:  SIMS         the simulators: janushdl (default; 4-state, --strict,
#                    --xprop merge), verilator (the backup), or both:
#                    "janushdl verilator"
#       DUMP_FRAME   the checked frame for frame.ppm, default 0 (the show); -1: none
#       WAVES        1: also tb_lab_20_3.fst, from the first run of the first
#                    simulator of SIMS (open it in WaveCrux)
#       JHDL         default jhdl (0.40 or later)
#       VERILATOR    default verilator (also the lint)
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
LABS=$(cd ../../.. && pwd)
HDMI=$LABS/../2.rtl/1.lib/video/hdmi
FFB=$LABS/03.fake-frame-buffer
SIMS=${SIMS:-janushdl}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
DUMP_FRAME=${DUMP_FRAME:-0}
WAVES=${WAVES:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
export SIMS JHDL VERILATOR

# 1. lint and the HDMI bench (it makes output/ afresh)
MODES=1 PICS=0 bash "$HDMI/sim/run-hdmi-sim.sh" .. 1.gowin/src/top.sv \
  "$LABS"/03.fake-frame-buffer/0.ffb-core/ffb_pkg.sv \
  "$LABS"/03.fake-frame-buffer/0.ffb-core/fake_frame_buffer.sv \
  "$LABS"/03.fake-frame-buffer/1.gowin/src/line_fsm.sv \
  "$LABS"/20.videosprites/LAB_3---StretchMirror/1.gowin/src/spr_pkg.sv \
  "$LABS"/20.videosprites/LAB_2---LineBuffer/1.gowin/src/line_buffer.sv \
  "$LABS"/20.videosprites/LAB_3---StretchMirror/1.gowin/src/sprite_engine.sv \
  "$LABS"/20.videosprites/LAB_3---StretchMirror/1.gowin/src/show_fsm.sv

# 2. the sprite bench, two starts: "name params"
OUT=$SIM/output
cd "$OUT"
S=$LAB/1.gowin/src
RTL=("$HDMI/hdmi_pkg.sv" "$FFB/0.ffb-core/ffb_pkg.sv" "$FFB/0.ffb-core/fake_frame_buffer.sv"
     "$FFB/1.gowin/src/line_fsm.sv" "$S/spr_pkg.sv" "$LAB/../LAB_2---LineBuffer/1.gowin/src/line_buffer.sv"
     "$S/sprite_engine.sv" "$S/show_fsm.sv" "$SIM/tb_lab_20_3.sv")
RUNS=("a LINE_MAX=16"
      "b LINE_MAX=4 FRAMES=3 PAUSE_AT=-1 BEHIND_AT=1 BUS_TEST=0")
rc=0
w=$WAVES
for sim in janushdl verilator; do
  has $sim || continue
  for r in "${RUNS[@]}"; do
    read -r name params <<< "$r"
    d=$DUMP_FRAME
    [ "$name" = a ] || d=-1
    g=()
    for p in $params DUMP_FRAME="$d" WAVES="$w"; do g+=("$p"); done
    w=0
    if [ $sim = janushdl ]; then
      echo "== sim: tb_lab_20_3, run $name, JanusHDL --strict --xprop merge"
      "$JHDL" --top tb_lab_20_3 --strict --xprop merge --timescale 1ns/1ps \
        "${g[@]/#/-g}" "${RTL[@]}" 2>&1 | tee "sim.spr.$name.jhdl.log"
      grep -q '^PASS' "sim.spr.$name.jhdl.log" || rc=1
    else
      echo "== sim: tb_lab_20_3, run $name, Verilator"
      "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_lab_20_3 \
        $( [ "${g[-1]}" = WAVES=1 ] && echo --trace-fst ) "${g[@]/#/-G}" \
        --Mdir "obj_dir.spr.$name" -o Vtb "${RTL[@]}" > "build.spr.$name.log" 2>&1 ||
        { echo "build failed: $OUT/build.spr.$name.log"; exit 1; }
      "obj_dir.spr.$name/Vtb" 2>&1 | tee "sim.spr.$name.log"
      grep -q '^PASS' "sim.spr.$name.log" || rc=1
    fi
  done
  DUMP_FRAME=-1  # frame.ppm from the first simulator only
done
[ -f frame.ppm ] && echo "picture: $OUT/frame.ppm"
[ -f tb_lab_20_3.fst ] && echo "waves: $OUT/tb_lab_20_3.fst (open it in WaveCrux)"

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
