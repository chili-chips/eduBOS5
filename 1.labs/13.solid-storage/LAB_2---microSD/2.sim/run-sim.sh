#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 13, part 2, the microSD card, in JanusHDL (Verilator the backup):
#   1. lint of the chip, lab_13_2 (Verilator -Wall)
#   2. tb_sd_card: eduSOC's sd_card alone, both modes (SD_BUS 0: SPI mode,
#      1: the SD bus), each with an SDHC card and with a slow SDSC card
#      (R1 or the response late, the block late), against the card model,
#      which checks the SD specification
#   3. tb_lab_13_2: the chip against the card model; the printed text, with
#      an SDHC card, a slow SDSC card, and no card
#
# env:  SIMS       the simulators: janushdl (default; 4-state, --strict,
#                  --xprop merge), verilator (the backup), or both:
#                  "janushdl verilator"
#       SEED       default 1: Verilator's random start values
#       WAVES      1: also tb_lab_13_2.fst (the first run of tb_lab_13_2 in
#                  the first simulator of SIMS)
#       TRACE      1: also sd.csv, the card's pins from power-up to the end
#                  of block 0, for the drawings
#       JHDL       default jhdl (0.37 or later)
#       VERILATOR  default verilator (also the lint)
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
REPO=$(cd ../../../.. && pwd)
SIMS=${SIMS:-janushdl}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
SEED=${SEED:-1}
WAVES=${WAVES:-0}
TRACE=${TRACE:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
. "$REPO/5.sim/jhdl-flags.sh"

SRC=$LAB/1.gowin/src
LIB=$REPO/2.rtl/1.lib
SD=("$LIB/sd/sd_pkg.sv" "$LIB/spi/spi_master.sv" "$LIB/sd/sd_spi.sv")
RTL=("$SRC/lab_13_2_pkg.sv" "${SD[@]}" "$LIB/0.vendor/GOWIN/fpga_pll.sv" "$LIB/debounce.sv"
     "$REPO/1.labs/00.GPIO-LED-PushButton/LAB_3---PatternsAndButtons/1.gowin/src/button_press.sv"
     "$REPO/1.labs/07.UART/1.gowin/src/uart_tx.sv"
     "$LAB/../0.common/text_printer.sv" "$SRC/sd_reader.sv" "$SRC/lab_13_2.sv")
CARD=("$REPO/6.build/csr_build/generated-files/csr_pkg.sv" "${SD[@]}" "$LIB/sd/sd_bus.sv"
      "$LIB/0.vendor/GOWIN/fpga_iobuf.sv" "$LIB/sd/sd_card.sv" "$REPO/5.sim/0.models/gowin_prims.sv")
MODELS=$REPO/5.sim/0.models/gowin_prims.sv  # rPLL: 108 MHz, lock after 1 us; IOBUF
MODEL=$REPO/5.sim/0.models/sd_card_model.sv

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

# 1. lint: an open output on purpose, .PIN (/*LINT:OK*/), waives its
# PINCONNECTEMPTY; any other finding fails
echo "== lint: lab_13_2"
printf '`verilator_config\nlint_off -file "%s"\n' "$MODELS" > models.vlt
"$VERILATOR" --lint-only -Wall --timing --top-module lab_13_2 models.vlt "$MODELS" "${RTL[@]}" \
  > lint.log 2>&1 || true
found=0
while IFS= read -r l; do
  loc=$(echo "$l" | grep -oE '[^ :]+\.sv:[0-9]+' | head -1 || true)
  if [ -n "$loc" ] && echo "$l" | grep -q 'PINCONNECTEMPTY' &&
     sed -n "${loc##*:}p" "${loc%:*}" | grep -q 'LINT:OK'; then
    continue
  fi
  echo "$l"
  found=$((found + 1))
done < <(grep -E '^%(Warning|Error)' lint.log | grep -v '^%Error: Exiting' || true)
if [ $found -ne 0 ]; then
  echo "LINT FAILED: $found finding(s), $OUT/lint.log"
  exit 1
fi
echo "clean"

# 2, 3. the benches, in each simulator of SIMS
rc=0
w=$WAVES  # the FST from the first run of tb_lab_13_2
t=$TRACE
run() {  # run <simulator> <bench> <name> "<-G parameters>" <files...>
  local s=$1 tb=$2 name=$3 params=$4 p=()
  shift 4
  for x in $params; do p+=("$x"); done
  [ "$tb" = tb_lab_13_2 ] && p+=("-GTRACE=$t" "-GWAVES=$w")
  if [ "$s" = janushdl ]; then
    echo "== sim: $tb $params, JanusHDL ${JHDL_FLAGS[*]}"
    "$JHDL" --top "$tb" "${JHDL_FLAGS[@]}" --timescale 1ns/1ps ${p[@]+"${p[@]/#-G/-g}"} "$@" 2>&1 |
      tee "$name.jhdl.log"
    grep -q '^PASS' "$name.jhdl.log" || rc=1
  else
    echo "== sim: $tb $params, Verilator"
    "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module "$tb" \
      --x-assign unique --x-initial unique ${p[@]+"${p[@]}"} \
      $([ "$tb" = tb_lab_13_2 ] && [ "$w" = 1 ] && echo --trace-fst) \
      --Mdir "obj_$name" -o Vtb "$@" > "$name.build.log" 2>&1 ||
      { echo "build failed: $OUT/$name.build.log"; exit 1; }
    "obj_$name/Vtb" +verilator+rand+reset+2 +verilator+seed+"$SEED" 2>&1 | tee "$name.log"
    grep -q '^PASS' "$name.log" || rc=1
  fi
  if [ "$tb" = tb_lab_13_2 ]; then
    w=0
    t=0
  fi
}
SLOW_SPI="-GSDHC=0 -GNCR_SPI=8 -GNAC_SPI=200"
for s in janushdl verilator; do
  has $s || continue
  run $s tb_sd_card spi "-GSD_BUS=0" "${CARD[@]}" "$MODEL" "$SIM/tb_sd_card.sv"
  run $s tb_sd_card spi_slow "-GSD_BUS=0 $SLOW_SPI" "${CARD[@]}" "$MODEL" "$SIM/tb_sd_card.sv"
  run $s tb_sd_card bus "-GSD_BUS=1" "${CARD[@]}" "$MODEL" "$SIM/tb_sd_card.sv"
  run $s tb_sd_card bus_slow "-GSD_BUS=1 -GSDHC=0 -GNCR_BUS=64 -GNAC_BUS=3000" \
    "${CARD[@]}" "$MODEL" "$SIM/tb_sd_card.sv"
  run $s tb_lab_13_2 lab "" "$MODELS" "$MODEL" "${RTL[@]}" "$SIM/tb_lab_13_2.sv"
  run $s tb_lab_13_2 lab_slow "$SLOW_SPI" "$MODELS" "$MODEL" "${RTL[@]}" "$SIM/tb_lab_13_2.sv"
  run $s tb_lab_13_2 lab_no_card "-GNO_CARD=1" "$MODELS" "$MODEL" "${RTL[@]}" \
    "$SIM/tb_lab_13_2.sv"
done

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
