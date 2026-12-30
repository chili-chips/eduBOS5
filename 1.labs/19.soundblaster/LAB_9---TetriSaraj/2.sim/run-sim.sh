#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 19, part 9: TetriSaraj with the Sound Blaster, on part 8's SoC
# (lab_19_8, its RTL unchanged). Verilator by default: the game, about 6 s
# of the board's time; JanusHDL the start only (SHORT):
#   1. the microSD card: the effects (4.sdcard/make_fx.py), part 8's
#      GENMIDI.OP2; JanusHDL's: the bank and START.RAW
#   2. the music's twin (tetris_sb_ref.py): the key-ons of the fixed seed's
#      song, Ja posetah, on its instrument (program 40, the violin)
#   3. the firmware, 4.sw/examples/tetris_sb.c (make app APP=tetris_sb in
#      6.build, when riscv-none-elf-gcc is on PATH; else the image there)
#   4. tb_lab_19_9: the SoC plays the game; Nuked-OPL3, the twin, the
#      effects, the mix, the pins, the frames (the bench's header)
#
# env:  SIMS       verilator (default), janushdl, or both
#       TRACE      1: also lab19_9.csv, every sample of the chip and of Nuked
#       WAVES      1: also tb_lab_19_9.fst (the first simulator of SIMS)
#       JHDL       default jhdl;  VERILATOR  default verilator
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
L19=$(cd ../.. && pwd)
REPO=$(cd ../../../.. && pwd)
SIMS=${SIMS:-verilator}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
WAVES=${WAVES:-0}
TRACE=${TRACE:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
. "$REPO/5.sim/jhdl-flags.sh"
. "$REPO/6.build/hw_build.lint/sources.sh"

COM=$L19/0.common
CHILI=$REPO/2.rtl/1.lib/audio/opl3.CHILI
M=$REPO/5.sim/0.models
BANK=$L19/LAB_8---eduSOC/4.sdcard/GENMIDI.OP2
mapfile -t RTLS < <(cd "$REPO" && top_rtl 2.rtl sb_lab8 | tr ' ' '\n' | grep . |
  sed "s|^|$REPO/|")
MODELS=("$M/gowin_prims.sv" "$M/sdram_model.sv" "$M/sd_card_model.sv" "$M/i2s_rx.sv"
  "$M/i2s_wav.sv")
INC=(-I"$REPO/6.build/sw_build" -I"$COM" -I"$CHILI")

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

# 1. the cards: files.lst for sd_card_model, a hex file a file
card() {  # card <dir> <file>...
  local d=$1
  shift
  : > "$d/files.lst"
  for f in "$@"; do
    od -An -v -tx1 -w1 "$d/$f" | tr -d ' ' > "$d/$f.hex"
    echo "$f $d/$f.hex $(stat -c %s "$d/$f")" >> "$d/files.lst"
  done
}
python3 "$LAB/4.sdcard/make_fx.py" sd
cp "$BANK" sd/
card sd GENMIDI.OP2 START.RAW LOCK.RAW LINE.RAW OVER.RAW LEVEL.RAW
mkdir -p sd_short
cp sd/GENMIDI.OP2 sd/START.RAW sd_short/
card sd_short GENMIDI.OP2 START.RAW
printf '0 start\n1 game\n' > sections.txt

# 2. the twin
RATE=$((108000000 / (2 * 34 * 32)))  # csr.i2s.rate at BCLK_HALF 34
python3 "$SIM/tetris_sb_ref.py" --bank sd/GENMIDI.OP2 --program 40 --rate $RATE --loops 3 \
  -o song.ref "$REPO/4.sw/music/ja-posetah.mid"

# 3. the firmware
if command -v riscv-none-elf-gcc > /dev/null; then
  make -s -C "$REPO/6.build" app APP=tetris_sb > firmware.log 2>&1 ||
    { cat firmware.log; exit 1; }
fi
cp "$REPO/6.build/sw_build/tetris_sb/imem.hex" tetris_sb.hex

# 4. the game
FILES=("${MODELS[@]}" "${RTLS[@]}" "$SIM/tb_lab_19_9.sv")
CPP=("$M/i2s_wav.cpp" "$COM/opl3_ref.cpp")
rc=0
w=$WAVES
for s in verilator janushdl; do
  has $s || continue
  if [ "$s" = janushdl ]; then
    g++ -shared -fPIC -O2 -I"$COM" -o libmodels.so "${CPP[@]}" > libmodels.log 2>&1 ||
      { cat libmodels.log; exit 1; }
    echo "== sim: tb_lab_19_9 -gSHORT=1, JanusHDL ${JHDL_FLAGS[*]}"
    "$JHDL" --top tb_lab_19_9 "${JHDL_FLAGS[@]}" --timescale 1ns/1ps --sv-lib ./libmodels.so \
      +incdir+"$REPO/6.build/sw_build" +incdir+"$COM" +incdir+"$CHILI" -gSHORT=1 -gFILES=sd_short/files.lst \
      -gSD_DIR=sd_short -gTRACE="$TRACE" -gWAVES="$w" "${FILES[@]}" 2>&1 | tee tb_lab_19_9.jhdl.log
    grep -q '^PASS' tb_lab_19_9.jhdl.log || rc=1
  else
    echo "== sim: tb_lab_19_9, Verilator"
    # vmain.cpp: the assertions off until the bench's reset is over
    "$VERILATOR" --cc --exe --build -j 4 --prefix Vtb --timing --timescale 1ns/1ps -Wno-fatal \
      -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module tb_lab_19_9 --x-assign unique \
      --x-initial unique "${INC[@]}" -MAKEFLAGS OPT_FAST=-O3 -CFLAGS "-I$COM -O2 -march=native" \
      $([ "$w" = 1 ] && echo --trace-fst) -GTRACE="$TRACE" -GWAVES="$w" --Mdir obj_tb_lab_19_9 "${FILES[@]}" \
      "${CPP[@]}" "$REPO/5.sim/1.core/vmain.cpp" \
      > tb_lab_19_9.build.log 2>&1 || { echo "build failed: $OUT/tb_lab_19_9.build.log"; exit 1; }
    obj_tb_lab_19_9/Vtb +verilator+rand+reset+2 +verilator+seed+1 2>&1 | tee tb_lab_19_9.log
    grep -q '^PASS' tb_lab_19_9.log || rc=1
  fi
  w=0
done

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
