#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 19, part 10: part 8's Sound Blaster on the OPL3's own clock. Verilator by default
# (the whole firmware run: about 1.2 s of the board's time), JanusHDL for
# the card alone and the song's start:
#   1. the microSD card's files (make_sd.py) and the firmware's twin
#      (sb_player_ref.py): the OPL3 writes each song must make
#   2. the firmware, 4.sw/examples/sb_player.c (make app APP=sb_player in
#      6.build, when riscv-none-elf-gcc is on PATH; else the image there)
#   3. lint of lab_19_10, the card's files (Verilator -Wall)
#   4. tb_sb_card_10: the card alone on its bus, every port and DSP command;
#      the crossings; the clock stopped, wrong, right. In Verilator from
#      several phases of the two clocks
#   5. tb_lab_19_10: the SoC and its firmware; Nuked-OPL3, the reference's
#      writes, the PCM, the mix, the pins (the bench's header)
#
# env:  SIMS       verilator (default), janushdl, or both
#       MIDI_MS    JanusHDL's run: that far into the song (default 15); 0 all.
#                  Verilator runs it all
#       RTL        changed copies of RTL files (a planted bug): each takes
#                  the place of the file with its name
#       TRACE      1: also lab19_10.csv, every sample of the chip and of Nuked
#       WAVES      1: also tb_lab_19_10.fst (the first simulator of SIMS)
#       JHDL       default jhdl;  VERILATOR  default verilator
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
L8=$(cd ../../LAB_8---eduSOC && pwd)  # the card's files, the firmware's twin
L19=$(cd ../.. && pwd)
REPO=$(cd ../../../.. && pwd)
SIMS=${SIMS:-verilator}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
MIDI_MS=${MIDI_MS:-15}
WAVES=${WAVES:-0}
TRACE=${TRACE:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
. "$REPO/5.sim/jhdl-flags.sh"
. "$REPO/6.build/hw_build.lint/sources.sh"

COM=$L19/0.common
CHILI=$REPO/2.rtl/1.lib/audio/opl3.CHILI
SRC=$LAB/1.gowin/src
M=$REPO/5.sim/0.models
# eduSOC, the OPL3, the card: sources.sh's list (top_rtl lab_19_10)
mapfile -t RTLS < <(cd "$REPO" && top_rtl 2.rtl sb_lab10 | tr ' ' '\n' | grep . |
  sed "s|^|$REPO/|")
# a planted bug: its changed copy takes the place of the file
for f in ${RTL:-}; do
  for i in "${!RTLS[@]}"; do
    [ "$(basename "${RTLS[$i]}")" = "$(basename "$f")" ] && RTLS[$i]=$(realpath "$f")
  done
done
MODELS=("$M/gowin_prims.sv" "$M/sdram_model.sv" "$M/sd_card_model.sv" "$M/i2s_rx.sv"
  "$M/i2s_wav.sv")
INC=(-I"$REPO/6.build/sw_build" -I"$COM" -I"$CHILI")

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT/sd"
cd "$OUT"

# 1. the card's files, the reference writes
python3 "$L8/2.sim/make_sd.py" sd
RATE=49716  # csr.i2s.rate
for f in TEST.MID TEST.VGM; do
  python3 "$L8/2.sim/sb_player_ref.py" --bank sd/GENMIDI.OP2 --rate $RATE -o "sd/$f.ref" "sd/$f"
done
printf '0 init\n1 midi\n2 gap\n3 vgm\n4 end\n' > sections.txt

# 2. the firmware
if command -v riscv-none-elf-gcc > /dev/null; then
  make -s -C "$REPO/6.build" app APP=sb_player > firmware.log 2>&1 ||
    { cat firmware.log; exit 1; }
fi
cp "$REPO/6.build/sw_build/sb_player/imem.hex" sb_player.hex

# 3. lint: the card's files and the top; eduSOC's are linted as eduSOC
echo "== lint: lab_19_10"
{
  printf '`verilator_config\n'
  for f in "${MODELS[@]}" "${RTLS[@]}"; do
    case $f in
      */opl3.CHILI/opl3_pkg.sv) printf 'lint_off -file "%s"\n' "$f" ;;  # opl3_fpga's, as it is
      "$SRC"/* | "$L8"/* | */opl3.CHILI/* | */audio/sb/* | */fifo/async_fifo.sv | \
        */3.eduSOC/io_split.sv | */3.eduSOC/sdram_arb.sv) ;;
      *) printf 'lint_off -file "%s"\n' "$f" ;;
    esac
  done
  printf 'lint_off -rule UNUSEDPARAM -file "%s"\n' "$CHILI/opl3_regs_pkg.sv"
  # each block takes the whole CSR struct, and uses its own part; i2s_pkg
  # lends its sample type
  printf 'lint_off -rule UNUSEDSIGNAL -file "%s" -match "*from_csr*"\n' "$SRC/i2s_exact.sv"
} > models.vlt
"$VERILATOR" --lint-only -Wall --timing --timescale 1ns/1ps --top-module lab_19_10 "${INC[@]}" \
  models.vlt "$M/gowin_prims.sv" "${RTLS[@]}" > lint.log 2>&1 || true
found=0
while IFS= read -r l; do
  loc=$(echo "$l" | grep -oE '[^ :]+\.sv:[0-9]+' | head -1 || true)
  if [ -n "$loc" ] && echo "$l" | grep -q 'PINCONNECTEMPTY' &&
     sed -n "${loc##*:}p" "${loc%:*}" | grep -q 'LINT:OK'; then
    continue
  fi
  echo "$l" | grep -qE "UNUSEDSIGNAL: .*'NC_" && continue
  echo "$l"
  found=$((found + 1))
done < <(grep -E '^%(Warning|Error)' lint.log | grep -v '^%Error: Exiting' || true)
if [ $found -ne 0 ]; then
  echo "LINT FAILED: $found finding(s), $OUT/lint.log"
  exit 1
fi
echo "clean"

CPP=("$M/i2s_wav.cpp" "$COM/opl3_ref.cpp")
if has janushdl; then
  g++ -shared -fPIC -O2 -I"$COM" -o libmodels.so "${CPP[@]}" > libmodels.log 2>&1 ||
    { cat libmodels.log; exit 1; }
fi

rc=0
# 4. the card alone
CARD=()
for f in "${RTLS[@]}"; do
  case $f in
    */opl3.CHILI/* | */sb_*.sv | */isa_dma.sv | */soc_pkg.sv | */soc_if.sv | \
      */async_fifo.sv | */opl_clk_mon.sv)
      CARD+=("$f") ;;
  esac
done
CARD+=("$SIM/tb_sb_card_10.sv")
if has verilator; then
  echo "== sim: tb_sb_card_10, Verilator"
  "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_sb_card_10 \
    --x-assign unique --x-initial unique "${INC[@]}" --Mdir obj_tb_sb_card_10 -o Vtb "${CARD[@]}" \
    > tb_sb_card_10.build.log 2>&1 || { echo "build failed: $OUT/tb_sb_card_10.build.log"; exit 1; }
  # the two clocks have no relation: each phase meets its own crossings
  for ph in 0 1 2 3 4; do
    obj_tb_sb_card_10/Vtb +verilator+rand+reset+2 +verilator+seed+$ph +phase=$ph 2>&1 |
      tee tb_sb_card_10.$ph.log | grep tb_sb_card_10
    grep -q '^PASS' tb_sb_card_10.$ph.log || rc=1
  done
fi
if has janushdl; then
  echo "== sim: tb_sb_card_10, JanusHDL ${JHDL_FLAGS[*]}"
  "$JHDL" --top tb_sb_card_10 "${JHDL_FLAGS[@]}" --timescale 1ns/1ps +incdir+"$COM" +incdir+"$CHILI" "${CARD[@]}" \
    2>&1 | tee tb_sb_card_10.jhdl.log
  grep -q '^PASS' tb_sb_card_10.jhdl.log || rc=1
fi

# 5. the SoC and its firmware
FILES=("${MODELS[@]}" "${RTLS[@]}" "$SIM/tb_lab_19_10.sv")
w=$WAVES
for s in verilator janushdl; do
  has $s || continue
  if [ "$s" = janushdl ]; then
    echo "== sim: tb_lab_19_10 -gMIDI_MS=$MIDI_MS, JanusHDL ${JHDL_FLAGS[*]}"
    "$JHDL" --top tb_lab_19_10 "${JHDL_FLAGS[@]}" --timescale 1ns/1ps --sv-lib ./libmodels.so \
      +incdir+"$REPO/6.build/sw_build" +incdir+"$COM" +incdir+"$CHILI" -gMIDI_MS="$MIDI_MS" -gMEAS_MS=1 -gTRACE="$TRACE" -gWAVES="$w" \
      "${FILES[@]}" 2>&1 | tee tb_lab_19_10.jhdl.log
    grep -q '^PASS' tb_lab_19_10.jhdl.log || rc=1
  else
    echo "== sim: tb_lab_19_10, Verilator"
    # vmain.cpp: the assertions off until the bench's reset is over
    "$VERILATOR" --cc --exe --build -j 4 --prefix Vtb --timing --timescale 1ns/1ps -Wno-fatal \
      -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module tb_lab_19_10 --x-assign unique \
      --x-initial unique "${INC[@]}" -MAKEFLAGS OPT_FAST=-O3 -CFLAGS "-I$COM -O2 -march=native" \
      $([ "$w" = 1 ] && echo --trace-fst) -GTRACE="$TRACE" -GWAVES="$w" --Mdir obj_tb_lab_19_10 "${FILES[@]}" \
      "${CPP[@]}" "$REPO/5.sim/1.core/vmain.cpp" \
      > tb_lab_19_10.build.log 2>&1 || { echo "build failed: $OUT/tb_lab_19_10.build.log"; exit 1; }
    obj_tb_lab_19_10/Vtb +verilator+rand+reset+2 +verilator+seed+1 2>&1 | tee tb_lab_19_10.log
    grep -q '^PASS' tb_lab_19_10.log || rc=1
  fi
  w=0
done

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
