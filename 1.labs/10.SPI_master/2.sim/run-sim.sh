#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 10, SPI master, in JanusHDL (Verilator the backup):
#   1. lint of the chip, lab_10 (Verilator -Wall)
#   2. tb_spi_master: spi_master alone, in the 4 SPI modes, MSB and LSB
#      first, at div 1, 2 and 5, against a slave that checks the SPI rules
#   3. tb_lab_10: the chip against the flash model; the printed lines
#
# env:  SIMS       the simulators: janushdl (default; 4-state, --strict,
#                  --xprop merge), verilator (the backup), or both:
#                  "janushdl verilator"
#       SEED       default 1: the bytes of tb_spi_master
#       WAVES      1: also tb_lab_10.fst (the first simulator of SIMS)
#       TRACE      1: also the pins for the drawings: mode0.csv to
#                  mode3.csv (tb_spi_master), spi_id.csv (tb_lab_10)
#       JHDL       default jhdl (0.37 or later)
#       VERILATOR  default verilator (also the lint)
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
REPO=$(cd ../../.. && pwd)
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
SPI=$REPO/2.rtl/1.lib/spi/spi_master.sv
RTL=("$SRC/lab_10_pkg.sv" "$REPO/2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv"
     "$REPO/2.rtl/1.lib/debounce.sv"
     "$REPO/1.labs/00.GPIO-LED-PushButton/LAB_3---PatternsAndButtons/1.gowin/src/button_press.sv"
     "$SPI" "$REPO/1.labs/07.UART/1.gowin/src/uart_tx.sv"
     "$SRC/flash_reader.sv" "$SRC/line_printer.sv" "$SRC/lab_10.sv")
MODELS=$REPO/5.sim/0.models/gowin_prims.sv  # rPLL: 108 MHz, lock after 1 us
FLASH=$REPO/5.sim/0.models/spi_flash_model.sv

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

# 1. lint: an open output on purpose, .PIN (/*LINT:OK*/), waives its
# PINCONNECTEMPTY; any other finding fails
echo "== lint: lab_10"
printf '`verilator_config\nlint_off -file "%s"\n' "$MODELS" > models.vlt
"$VERILATOR" --lint-only -Wall --timing --top-module lab_10 models.vlt "$MODELS" "${RTL[@]}" \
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
w=$WAVES  # the FST from the first simulator of SIMS
t=$TRACE
run() {  # run <simulator> <bench> <files...>
  local s=$1 tb=$2
  shift 2
  if [ "$s" = janushdl ]; then
    echo "== sim: $tb, JanusHDL ${JHDL_FLAGS[*]}"
    "$JHDL" --top "$tb" "${JHDL_FLAGS[@]}" --timescale 1ns/1ps -gTRACE="$t" \
      $( [ "$tb" = tb_spi_master ] && echo "-gSEED=$SEED" || echo "-gWAVES=$w" ) \
      "$@" 2>&1 | tee "$tb.jhdl.log"
    grep -q '^PASS' "$tb.jhdl.log" || rc=1
  else
    echo "== sim: $tb, Verilator"
    "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module "$tb" \
      --x-assign unique --x-initial unique -GTRACE="$t" \
      $( [ "$tb" = tb_spi_master ] && echo "-GSEED=$SEED" ||
         { echo "-GWAVES=$w"; [ "$w" = 1 ] && echo --trace-fst; } ) \
      --Mdir "obj_$tb" -o V$tb "$@" > "$tb.build.log" 2>&1 ||
      { echo "build failed: $OUT/$tb.build.log"; exit 1; }
    "obj_$tb/V$tb" +verilator+rand+reset+2 +verilator+seed+"$SEED" 2>&1 | tee "$tb.log"
    grep -q '^PASS' "$tb.log" || rc=1
  fi
}
for s in janushdl verilator; do
  has $s || continue
  run $s tb_spi_master "$SPI" "$SIM/tb_spi_master.sv"
  run $s tb_lab_10 "$MODELS" "$FLASH" "${RTL[@]}" "$SIM/tb_lab_10.sv"
  w=0
  t=0
done

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
