#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 3, fake frame buffer, with Verilator:
#   1. lint of the lab's top, the frame buffer and the HDMI core, then the
#      HDMI bench (02.HDMI123's tb_hdmi.sv): the timing at the HDMI pins,
#      in MODE_1280X720_RB2
#   2. the frame buffer bench (tb_ffb.sv): the picture, pixel by pixel,
#      the line that moves, the bus read-back; frame.ppm, a picture of one
#      frame
#
# env:  FFB_FRAMES   frames tb_ffb checks, default 34 (the line goes round
#                    the screen once); FFB_STEP its frames per step, default 1
#       DUMP_FRAME   the frame for frame.ppm, default 2; -1: none
#       WAVES        1: also tb_ffb.fst (and tb_hdmi.fst), and the WaveCrux
#                    session 2.sim/tb_ffb.wavecrux (1.labs/wavecrux-session.py;
#                    fst2vcd, fstminer on PATH)
#       JHDL         1: also run tb_ffb in JanusHDL (jhdl 0.31 or later),
#                    4-state, with --strict and --xprop merge (about 25 s a
#                    frame); JHDL_FRAMES its frames, default 2
#       VERILATOR    default verilator
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
HDMI=$(cd ../../02.HDMI123/0.hdmi-core && pwd)
VERILATOR=${VERILATOR:-verilator}
FFB_FRAMES=${FFB_FRAMES:-34}
FFB_STEP=${FFB_STEP:-1}
DUMP_FRAME=${DUMP_FRAME:-2}
WAVES=${WAVES:-0}
JHDL=${JHDL:-0}
JHDL_FRAMES=${JHDL_FRAMES:-2}

# 1. lint and the HDMI bench (it makes output/ afresh)
MODES=1 bash "$HDMI/sim/run-hdmi-sim.sh" .. 1.gowin/src/top.sv \
  ../../03.fake-frame-buffer/0.ffb-core/ffb_pkg.sv \
  ../../03.fake-frame-buffer/0.ffb-core/fake_frame_buffer.sv \
  ../../03.fake-frame-buffer/1.gowin/src/line_fsm.sv

# 2. the frame buffer bench
OUT=$SIM/output
cd "$OUT"
RTL=("$HDMI/hdmi_pkg.sv" "$LAB/0.ffb-core/ffb_pkg.sv" "$LAB/0.ffb-core/fake_frame_buffer.sv"
     "$LAB/1.gowin/src/line_fsm.sv" "$SIM/tb_ffb.sv")
PARAMS=(-GFRAMES="$FFB_FRAMES" -GSTEP_FRAMES="$FFB_STEP" -GDUMP_FRAME="$DUMP_FRAME"
        -GWAVES="$WAVES")
echo "== sim: tb_ffb, Verilator"
"$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_ffb \
  $( [ "$WAVES" = 1 ] && echo --trace-fst ) "${PARAMS[@]}" \
  --Mdir obj_dir.ffb -o Vtb_ffb "${RTL[@]}" > build.ffb.log 2>&1 ||
  { echo "build failed: $OUT/build.ffb.log"; exit 1; }
obj_dir.ffb/Vtb_ffb 2>&1 | tee sim.ffb.log
rc=0
grep -q '^PASS' sim.ffb.log || rc=1
[ -f frame.ppm ] && echo "picture: $OUT/frame.ppm"
if [ "$WAVES" = 1 ] && [ $rc = 0 ]; then
  python3 "$LAB/../wavecrux-session.py" ffb tb_ffb.fst "$SIM/tb_ffb.wavecrux" ||
    echo "no WaveCrux session (see above)"
fi

if [ "$JHDL" = 1 ]; then
  echo "== sim: tb_ffb, JanusHDL --strict --xprop merge"
  jhdl --top tb_ffb --strict --xprop merge --timescale 1ns/1ps -gFRAMES="$JHDL_FRAMES" \
    -gSTEP_FRAMES="$FFB_STEP" -gDUMP_FRAME=-1 -gWAVES=0 \
    "${RTL[@]}" > sim.ffb.jhdl.log 2>&1 || true
  tail -5 sim.ffb.jhdl.log
  grep -q '^PASS' sim.ffb.jhdl.log || rc=1
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
