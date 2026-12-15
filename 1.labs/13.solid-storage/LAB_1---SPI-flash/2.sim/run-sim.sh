#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 13, part 1, the SPI flash as storage, in JanusHDL (Verilator the
# backup):
#   1. lint of the chip, lab_13_1 (Verilator -Wall)
#   2. tb_lab_13_1: the chip against the flash model; the counter in the
#      last sector, the printed text, the carry, S1 while printing
#   3. tb_lab_13_1 with the counter at 0x0ff000, in the bitstream: refused,
#      no flash command at all
#
# env:  SIMS       the simulators: janushdl (default; 4-state, --strict,
#                  --xprop merge), verilator (the backup), or both:
#                  "janushdl verilator"
#       SEED       default 1: Verilator's random start values
#       WAVES      1: also tb_lab_13_1.fst (the first run of the first
#                  simulator of SIMS)
#       TRACE      1: also flash.csv, the flash pins of one count, for the
#                  drawings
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
RTL=("$SRC/lab_13_1_pkg.sv" "$REPO/2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv"
     "$REPO/2.rtl/1.lib/debounce.sv"
     "$REPO/1.labs/00.GPIO-LED-PushButton/LAB_3---PatternsAndButtons/1.gowin/src/button_press.sv"
     "$REPO/2.rtl/1.lib/spi/spi_master.sv" "$REPO/1.labs/07.UART/1.gowin/src/uart_tx.sv"
     "$LAB/../0.common/text_printer.sv" "$SRC/flash_store.sv" "$SRC/lab_13_1.sv")
MODELS=$REPO/5.sim/0.models/gowin_prims.sv  # rPLL: 108 MHz, lock after 1 us
FLASH=$REPO/5.sim/0.models/spi_flash_model.sv
REFUSED=1044480  # 0x0ff000: the last sector below 0x100000, the bitstream's

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

# 1. lint: an open output on purpose, .PIN (/*LINT:OK*/), waives its
# PINCONNECTEMPTY; any other finding fails
echo "== lint: lab_13_1"
printf '`verilator_config\nlint_off -file "%s"\n' "$MODELS" > models.vlt
"$VERILATOR" --lint-only -Wall --timing --top-module lab_13_1 models.vlt "$MODELS" "${RTL[@]}" \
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

# 2, 3. the bench, in each simulator of SIMS
rc=0
w=$WAVES  # the FST from the first run
t=$TRACE
run() {  # run <simulator> <name> <-G parameters...>
  local s=$1 name=$2
  shift 2
  if [ "$s" = janushdl ]; then
    echo "== sim: tb_lab_13_1 $*, JanusHDL ${JHDL_FLAGS[*]}"
    "$JHDL" --top tb_lab_13_1 "${JHDL_FLAGS[@]}" --timescale 1ns/1ps -gTRACE="$t" -gWAVES="$w" \
      "${@/#-G/-g}" "$MODELS" "$FLASH" "${RTL[@]}" "$SIM/tb_lab_13_1.sv" 2>&1 |
      tee "$name.jhdl.log"
    grep -q '^PASS' "$name.jhdl.log" || rc=1
  else
    echo "== sim: tb_lab_13_1 $*, Verilator"
    "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_lab_13_1 \
      --x-assign unique --x-initial unique -GTRACE="$t" -GWAVES="$w" \
      $([ "$w" = 1 ] && echo --trace-fst) "$@" \
      --Mdir "obj_$name" -o Vtb "$MODELS" "$FLASH" "${RTL[@]}" "$SIM/tb_lab_13_1.sv" \
      > "$name.build.log" 2>&1 || { echo "build failed: $OUT/$name.build.log"; exit 1; }
    "obj_$name/Vtb" +verilator+rand+reset+2 +verilator+seed+"$SEED" 2>&1 | tee "$name.log"
    grep -q '^PASS' "$name.log" || rc=1
  fi
  w=0
  t=0
}
for s in janushdl verilator; do
  has $s || continue
  run $s tb_lab_13_1
  run $s tb_lab_13_1_refused -GSTORE_ADDR=$REFUSED
done

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
