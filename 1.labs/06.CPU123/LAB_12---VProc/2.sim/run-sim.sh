#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# CPU123 lab 12, VProc: C drives the fake frame buffer of
# 1.labs/03.fake-frame-buffer, before there is a CPU, in JanusHDL
# (Verilator the backup):
#   1. VProc (5.sim/0.models/wyvernsemi/vproc, with our patches) and the C
#      program (2.sw: the HAL, the driver, the program), compiled for the
#      PC with -DVPROC: each register access a VProc bus cycle
#   2. the bench (tb_cpu123_lab12.sv): every pixel of every frame, the
#      line of text, writes only in the blanking, the program's read-back
#
# env:  SIMS       the simulators: janushdl (default), verilator, or both:
#                  "janushdl verilator"
#       DUMP       1: also the first frame of each line, output/frame1.ppm,
#                  frame2.ppm (and, with ImageMagick, their text rows:
#                  0.doc/lab12-frames.png)
#       WAVES      1: also 2.sim/tb_cpu123_lab12.fst (not in git), from the
#                  first simulator of SIMS, and its WaveCrux session,
#                  2.sim/tb_cpu123_lab12.wavecrux (in git: open it in WaveCrux)
#       CC         default gcc
#       JHDL       default jhdl
#       VERILATOR  default verilator
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
REPO=$(cd ../../../.. && pwd)
SIMS=${SIMS:-janushdl}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
CC=${CC:-gcc}
DUMP=${DUMP:-0}
WAVES=${WAVES:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
TB=tb_cpu123_lab12

FFB=$REPO/1.labs/03.fake-frame-buffer/0.ffb-core
HDMI=$REPO/1.labs/02.HDMI123/0.hdmi-core
WS=$REPO/5.sim/0.models/wyvernsemi
RTL=("$HDMI/hdmi_pkg.sv" "$FFB/ffb_pkg.sv" "$FFB/fake_frame_buffer.sv")

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT/obj"
cd "$OUT"

# 1. VProc and the C, for the PC
echo "== VProc and the C program (2.sw), $CC -DVPROC"
cp -r "$WS/vproc" vproc
patch -s -p1 -d vproc < "$WS/vproc-coroutine.patch"
patch -s -p1 -d vproc < "$WS/vproc-hdl.patch"
V=$OUT/vproc
CF=(-c -fPIC -g -O2 -DVPROC_SV -DVERILATOR -I"$V/code")
"$CC" "${CF[@]}" -Wno-int-conversion "$V/code/VSched.c" -o obj/VSched.o
"$CC" "${CF[@]}" "$V/code/VUser.c" -o obj/VUser.o
for f in ffb main vproc_main; do
  "$CC" "${CF[@]}" -std=c11 -Wall -Wextra -DVPROC "$LAB/2.sw/$f.c" -o "obj/$f.o"
done
ar crs libcosim.a obj/*.o
"$CC" -shared -fPIC -o libcosim.so -Wl,--whole-archive libcosim.a -Wl,--no-whole-archive \
  -ldl -lpthread

# 2. the bench, in each simulator of SIMS
rc=0
w=$WAVES  # the FST and the pictures from the first simulator of SIMS
d=$DUMP
if has janushdl; then
  echo "== sim: $TB, JanusHDL --strict --xprop merge"
  "$JHDL" --top $TB --strict --xprop merge --timescale 1ns/1ps -gDUMP="$d" -gWAVES="$w" \
    +define+VPROC_BYTE_ENABLE +incdir+"$V" --sv-lib "$OUT/libcosim.so" \
    "${RTL[@]}" "$V/f_VProc.sv" "$SIM/$TB.sv" 2>&1 | tee sim.jhdl.log
  grep -q '^PASS' sim.jhdl.log || rc=1
  w=0
  d=0
fi
if has verilator; then
  echo "== sim: $TB, Verilator"
  # VProc finds VUserMain0 by name at run time: -E, whole archive
  "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module $TB \
    $( [ "$w" = 1 ] && echo --trace-fst --trace-structs ) \
    -GDUMP="$d" -GWAVES="$w" +define+VPROC_BYTE_ENABLE -I"$V" \
    -CFLAGS "-std=c++20 -Wno-attributes" \
    -LDFLAGS "-Wl,-E -Wl,--whole-archive $OUT/libcosim.a -Wl,--no-whole-archive -ldl -lpthread" \
    --Mdir obj_dir -o Vtb "${RTL[@]}" "$V/f_VProc.sv" "$SIM/$TB.sv" > build.log 2>&1 ||
    { echo "build failed: $OUT/build.log"; exit 1; }
  obj_dir/Vtb 2>&1 | tee sim.log
  grep -q '^PASS' sim.log || rc=1
fi

if [ "$DUMP" = 1 ] && [ $rc = 0 ] && command -v convert > /dev/null; then
  # the two frames, one above the other: the band of the text row
  convert frame1.ppm frame2.ppm -crop 1280x96+0+300 +repage -bordercolor white -border 0x3 \
    -append "$LAB/0.doc/lab12-frames.png"
  echo "picture: 0.doc/lab12-frames.png"
fi
if [ "$WAVES" = 1 ] && [ $rc = 0 ]; then
  cp $TB.fst "$SIM/$TB.fst"  # beside its session, as the session names it
  python3 "$REPO/5.sim/5.wavecrux/wavecrux-session-lab.py" "$SIM/$TB.fst" "$SIM/$TB.wavecrux" \
    --from-us 0 --view-us 2 \
    $TB.clk:binary $TB.vp_addr:hexadecimal $TB.vp_we:binary $TB.vp_rd:binary \
    $TB.vp_wdat:hexadecimal $TB.vp_wack:binary $TB.vp_rack:binary $TB.vp_rdat:hexadecimal \
    $TB.req:binary $TB.we:binary $TB.addr:hexadecimal $TB.wdata:hexadecimal \
    $TB.rdata:hexadecimal $TB.vblank:binary
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
