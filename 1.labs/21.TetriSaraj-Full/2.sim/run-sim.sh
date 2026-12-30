#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 21: TetriSaraj, the full game. Verilator by default: the sequencer
# alone, then the whole chip playing a game, its three lives; JanusHDL the
# sequencer, and the chip to the music's first note (SHORT):
#   1. the microSD card (4.sdcard/make_card.py); JanusHDL's: one song, one
#      effect
#   2. what the sequencer must write for the fixed seed's song (seq_ref.py)
#   3. the firmware, 4.sw/examples/tetris_full.c (make app APP=tetris_full in
#      6.build, when riscv-none-elf-gcc is on PATH; else the image there)
#   4. tb_song_seq, tb_lab_21 (each bench's header)
#
# env:  SIMS       verilator (default), janushdl, or both
#       TESTS      song_seq lab_21 (default: both)
#       RTL        a folder of changed copies: a file there replaces ours
#       OUT        the output folder (default 2.sim/output)
#       WAVES      1: also tb_lab_21.fst (the first simulator of SIMS)
#       JHDL       default jhdl;  VERILATOR  default verilator
# Exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
REPO=$(cd ../../.. && pwd)
L19=$REPO/1.labs/19.soundblaster
SIMS=${SIMS:-verilator}
TESTS=${TESTS:-song_seq lab_21}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
WAVES=${WAVES:-0}
has() { case " $1 " in *" $2 "*) ;; *) return 1 ;; esac; }
has "$SIMS" janushdl || has "$SIMS" verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
. "$REPO/5.sim/jhdl-flags.sh"
. "$REPO/6.build/hw_build.lint/sources.sh"

COM=$L19/0.common
CHILI=$REPO/2.rtl/1.lib/audio/opl3.CHILI
M=$REPO/5.sim/0.models
OUT=${OUT:-$SIM/output}
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

mapfile -t RTLS < <(cd "$REPO" && top_rtl 2.rtl game_lab21 | tr ' ' '\n' | grep . |
  while read -r f; do
    if [ -n "${RTL:-}" ] && [ -f "$RTL/$(basename "$f")" ]; then echo "$RTL/$(basename "$f")"
    else echo "$REPO/$f"; fi
  done)
pick() { printf '%s\n' "${RTLS[@]}" | grep -E "/($1)\.sv$"; }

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
python3 "$LAB/4.sdcard/make_card.py" sd
card sd SONG0.SEQ SONG1.SEQ SONG2.SEQ SONG3.SEQ SONG4.SEQ SONG5.SEQ \
  START.RAW LOCK.RAW LINE.RAW OVER.RAW LEVEL.RAW
mkdir -p sd_short
cp sd/SONG0.SEQ sd/START.RAW sd_short/
card sd_short SONG0.SEQ START.RAW
printf '0 start\n1 game\n' > sections.txt

# 2. the song: the fixed seed's, of 6 songs, and of 1
python3 "$SIM/seq_ref.py" "sd/SONG$((0x2026edb5 % 6)).SEQ" song.hex song.ref
python3 "$SIM/seq_ref.py" sd/SONG0.SEQ short.hex short.ref

# 3. the firmware
if command -v riscv-none-elf-gcc > /dev/null; then
  make -s -C "$REPO/6.build" app APP=tetris_full > firmware.log 2>&1 ||
    { cat firmware.log; exit 1; }
fi
cp "$REPO/6.build/sw_build/tetris_full/imem.hex" tetris_full.hex

# 4. the benches
CPP=("$M/i2s_wav.cpp" "$M/video_png.cpp" "$COM/opl3_ref.cpp")
rc=0
sim() {  # sim <janushdl|verilator> <bench> <file>... [-- <param>...]
  local s=$1 tb=$2 f=() inc=() p g=()
  shift 2
  while [ $# -gt 0 ] && [ "$1" != -- ]; do f+=("$1"); shift; done
  [ $# -gt 0 ] && shift
  for p in "$@"; do g+=("-g$p"); done
  if [ "$s" = janushdl ]; then
    echo "== sim: $tb $*, JanusHDL ${JHDL_FLAGS[*]}"
    "$JHDL" --top "$tb" "${JHDL_FLAGS[@]}" --timescale 1ns/1ps --sv-lib ./libmodels.so \
      +incdir+"$REPO/6.build/sw_build" +incdir+"$COM" +incdir+"$CHILI" "${g[@]}" "${f[@]}" 2>&1 | tee "$tb.jhdl.log"
    grep -q '^PASS' "$tb.jhdl.log" || rc=1
  else
    echo "== sim: $tb $*, Verilator"
    # vmain.cpp: the assertions off until the bench's reset is over
    "$VERILATOR" --cc --exe --build -j 4 --prefix Vtb --timing --timescale 1ns/1ps -Wno-fatal \
      -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module "$tb" --x-assign unique \
      --x-initial unique -I"$REPO/6.build/sw_build" -I"$COM" -I"$CHILI" -MAKEFLAGS OPT_FAST=-O3 \
      -CFLAGS "-I$COM -I$M -O2 -march=native" $([ "$WAVES" = 1 ] && echo --trace-fst) \
      "${g[@]/#-g/-G}" -LDFLAGS -lz --Mdir "obj_$tb" "${f[@]}" "${CPP[@]}" "$REPO/5.sim/1.core/vmain.cpp" \
      > "$tb.build.log" 2>&1 || { echo "build failed: $OUT/$tb.build.log"; exit 1; }
    "obj_$tb/Vtb" +verilator+rand+reset+2 +verilator+seed+1 2>&1 | tee "$tb.log"
    grep -q '^PASS' "$tb.log" || rc=1
  fi
}

# HDMI without its serial clock: hdmi_fast.sv in place of the two
mapfile -t SOC < <(printf '%s\n' "${RTLS[@]}" |
  sed "s|.*/fpga_hdmi_pll\.sv$|$SIM/hdmi_fast.sv|" | grep -v '/fpga_oser10\.sv$')
mapfile -t SEQ < <(pick 'soc_pkg|soc_if|song_csr_pkg|song_csr|song_seq|opl_share')
CHIP=("$M/gowin_prims.sv" "$M/sdram_model.sv" "$M/sd_card_model.sv" "$M/spi_flash_model.sv"
  "$M/i2s_rx.sv" "$M/i2s_wav.sv" "$M/video_png.sv" "${SOC[@]}" "$SIM/tb_lab_21.sv")
for s in verilator janushdl; do
  has "$SIMS" $s || continue
  if [ "$s" = janushdl ]; then
    g++ -shared -fPIC -O2 -I"$COM" -I"$M" -o libmodels.so "${CPP[@]}" -lz > libmodels.log 2>&1 ||
      { cat libmodels.log; exit 1; }
  fi
  if has "$TESTS" song_seq; then
    sim $s tb_song_seq "${SEQ[@]}" "$SIM/tb_song_seq.sv"
  fi
  if has "$TESTS" lab_21; then
    if [ "$s" = janushdl ]; then
      sim $s tb_lab_21 "${CHIP[@]}" -- SHORT=1 'FILES="sd_short/files.lst"' 'SD_DIR="sd_short"' \
        'SONG="short.ref"' PIX_EVERY=1 WAVES="$WAVES"
    else
      sim $s tb_lab_21 "${CHIP[@]}" -- WAVES="$WAVES"
    fi
  fi
done

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
