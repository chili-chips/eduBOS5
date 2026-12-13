#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 3, fake frame buffer, in JanusHDL (Verilator the backup):
#   1. lint of the lab's top, the frame buffer and the HDMI core, then the
#      HDMI bench (02.HDMI123's tb_hdmi.sv): the timing at the HDMI pins,
#      in MODE_1280X720_RB2
#   2. the frame buffer bench (tb_ffb.sv): the picture, pixel by pixel,
#      the line that moves, the bus read-back; frame.ppm, a picture of one
#      frame
#
# env:  SIMS         the simulators: janushdl (default; 4-state, --strict,
#                    --xprop merge), verilator (the backup), or both:
#                    "janushdl verilator"
#       FFB_FRAMES   frames tb_ffb checks, default 34 (the line goes round
#                    the screen once); FFB_STEP its frames per step, default 1
#       DUMP_FRAME   the frame for frame.ppm, default 2; -1: none
#       WAVES        1: also tb_ffb.fst (and tb_hdmi.fst), from the first
#                    simulator of SIMS, and the WaveCrux sessions
#                    2.sim/tb_ffb.wavecrux (the pixel pipeline) and
#                    2.sim/tb_ffb-fsm.wavecrux (line_fsm)
#                    (1.labs/wavecrux-session.py; fst2vcd, fstminer on PATH)
#       PICS         1 (with WAVES=1): then draw the wave pictures of 0.doc
#                    from this run (draw-waves.py; Python 3 with matplotlib)
#       JHDL         default jhdl (0.31 or later)
#       VERILATOR    default verilator (also the lint)
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
HDMI=$(cd ../../02.HDMI123/0.hdmi-core && pwd)
SIMS=${SIMS:-janushdl}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
FFB_FRAMES=${FFB_FRAMES:-34}
FFB_STEP=${FFB_STEP:-1}
DUMP_FRAME=${DUMP_FRAME:-2}
WAVES=${WAVES:-0}
PICS=${PICS:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
export SIMS JHDL VERILATOR

# 1. lint and the HDMI bench (it makes output/ afresh)
MODES=1 PICS=0 bash "$HDMI/sim/run-hdmi-sim.sh" .. 1.gowin/src/top.sv \
  ../../03.fake-frame-buffer/0.ffb-core/ffb_pkg.sv \
  ../../03.fake-frame-buffer/0.ffb-core/fake_frame_buffer.sv \
  ../../03.fake-frame-buffer/1.gowin/src/line_fsm.sv

# 2. the frame buffer bench
OUT=$SIM/output
cd "$OUT"
RTL=("$HDMI/hdmi_pkg.sv" "$LAB/0.ffb-core/ffb_pkg.sv" "$LAB/0.ffb-core/fake_frame_buffer.sv"
     "$LAB/1.gowin/src/line_fsm.sv" "$SIM/tb_ffb.sv")
rc=0
w=$WAVES  # the FST and frame.ppm from the first simulator of SIMS
d=$DUMP_FRAME
if has janushdl; then
  echo "== sim: tb_ffb, JanusHDL --strict --xprop merge"
  "$JHDL" --top tb_ffb --strict --xprop merge --timescale 1ns/1ps \
    -gFRAMES="$FFB_FRAMES" -gSTEP_FRAMES="$FFB_STEP" -gDUMP_FRAME="$d" -gWAVES="$w" \
    "${RTL[@]}" 2>&1 | tee sim.ffb.jhdl.log
  grep -q '^PASS' sim.ffb.jhdl.log || rc=1
  w=0
  d=-1
fi
if has verilator; then
  echo "== sim: tb_ffb, Verilator"
  "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_ffb \
    $( [ "$w" = 1 ] && echo --trace-fst ) \
    -GFRAMES="$FFB_FRAMES" -GSTEP_FRAMES="$FFB_STEP" -GDUMP_FRAME="$d" -GWAVES="$w" \
    --Mdir obj_dir.ffb -o Vtb_ffb "${RTL[@]}" > build.ffb.log 2>&1 ||
    { echo "build failed: $OUT/build.ffb.log"; exit 1; }
  obj_dir.ffb/Vtb_ffb 2>&1 | tee sim.ffb.log
  grep -q '^PASS' sim.ffb.log || rc=1
fi
[ -f frame.ppm ] && echo "picture: $OUT/frame.ppm"
if [ "$WAVES" = 1 ] && [ $rc = 0 ]; then
  python3 "$LAB/../wavecrux-session.py" ffb tb_ffb.fst "$SIM/tb_ffb.wavecrux" ||
    echo "no WaveCrux session (see above)"
  python3 "$LAB/../wavecrux-session.py" ffb-fsm tb_ffb.fst "$SIM/tb_ffb-fsm.wavecrux" ||
    echo "no WaveCrux session (see above)"
  if [ "$PICS" = 1 ]; then
    python3 "$SIM/draw-waves.py" tb_ffb.fst "$LAB/0.doc" || rc=1
  fi
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
