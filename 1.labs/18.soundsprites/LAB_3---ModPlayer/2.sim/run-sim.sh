#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 18, part 3: eduSOC with the wave table, and the MOD player. Verilator
# by default (eduSOC is large); JanusHDL plays the song's start:
#   1. TEST.MOD (make_mod.py), its orders and recordings (mod_ref.py)
#   2. the firmware: mod_player.c (6.build: make app APP=mod_player), when
#      the RISC-V gcc is here; else the tracked imem.hex
#   3. tb_lab_18_3: the SoC; every order, every sample, the pins
#
# env:  SIMS       default verilator; janushdl, or both
#       SONG_MS    JanusHDL: ms of the song, default 15
#       WAVES      1: also tb_lab_18_3.fst
#       RTL        a changed copy of a file, in its place (a planted bug)
#       JHDL, VERILATOR   default jhdl, verilator
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
L18=$(cd ../.. && pwd)
REPO=$(cd ../../../.. && pwd)
SIMS=${SIMS:-verilator}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
SONG_MS=${SONG_MS:-15}
WAVES=${WAVES:-0}
. "$REPO/5.sim/jhdl-flags.sh"
. "$REPO/6.build/hw_build.lint/sources.sh"

M=$REPO/5.sim/0.models
mapfile -t RTLS < <(cd "$REPO" && top_rtl 2.rtl mod_lab18 | tr ' ' '\n' | grep . | sed "s|^|$REPO/|")
for f in ${RTL:-}; do
  for i in "${!RTLS[@]}"; do
    [ "$(basename "${RTLS[$i]}")" = "$(basename "$f")" ] && RTLS[$i]=$(realpath "$f")
  done
done
FILES=("$M/gowin_prims.sv" "${RTLS[@]}" "$M/sdram_model.sv" "$M/sd_card_model.sv" "$M/i2s_rx.sv"
  "$M/i2s_wav.sv" "$L18/1.gowin/src/sounds_pkg.sv" "$L18/2.sim/wavetable_model.sv" "$SIM/tb_lab_18_3.sv")

OUT=${OUT:-$SIM/output}
rm -rf "$OUT"
mkdir -p "$OUT/sd"
cd "$OUT"

python3 -B "$SIM/make_mod.py" sd
python3 -B "$SIM/mod_ref.py" -o sd/TEST.MOD sd/TEST.MOD
if command -v riscv-none-elf-gcc > /dev/null; then
  make -s -C "$REPO/6.build" app APP=mod_player > firmware.log 2>&1 || { cat firmware.log; exit 1; }
fi
cp "$REPO/6.build/sw_build/mod_player/imem.hex" mod_player.hex

rc=0
for s in $SIMS; do
  if [ "$s" = janushdl ]; then
    echo "== sim: tb_lab_18_3 -gSONG_MS=$SONG_MS, JanusHDL ${JHDL_FLAGS[*]}"
    g++ -shared -fPIC -O2 -o libmodels.so "$M/i2s_wav.cpp"
    "$JHDL" --top tb_lab_18_3 "${JHDL_FLAGS[@]}" --timescale 1ns/1ps --sv-lib ./libmodels.so \
      +incdir+"$REPO/6.build/sw_build" -gSONG_MS="$SONG_MS" -gWAVES="$WAVES" "${FILES[@]}" \
      > tb_lab_18_3.jhdl.log 2>&1 || true
    grep -E 'UART|ERROR|error|^tb_|^PASS|^FAIL' tb_lab_18_3.jhdl.log || true
    grep -q '^PASS' tb_lab_18_3.jhdl.log || rc=1
  else
    echo "== sim: tb_lab_18_3, Verilator"
    # vmain.cpp: the assertions off until the bench's reset is over
    "$VERILATOR" --cc --exe --build -j 4 --prefix Vtb --timing --timescale 1ns/1ps -Wno-fatal \
      -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module tb_lab_18_3 --x-assign unique \
      --x-initial unique -I"$REPO/6.build/sw_build" -MAKEFLAGS OPT_FAST=-O3 -CFLAGS "-O2 -march=native" \
      $([ "$WAVES" = 1 ] && echo --trace-fst) -GWAVES="1'b$WAVES" --Mdir obj "${FILES[@]}" \
      "$M/i2s_wav.cpp" "$REPO/5.sim/1.core/vmain.cpp" > build.log 2>&1 ||
      { echo "build failed: $OUT/build.log"; grep -m8 %Error build.log; exit 1; }
    obj/Vtb +verilator+rand+reset+2 +verilator+seed+1 2>&1 | tee tb_lab_18_3.log
    grep -q '^PASS' tb_lab_18_3.log || rc=1
  fi
done

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
