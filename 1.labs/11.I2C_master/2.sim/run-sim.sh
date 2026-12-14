#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 11, I2C master, in JanusHDL (Verilator the backup):
#   1. lint of the chip, lab_11 (Verilator -Wall)
#   2. tb_i2c_master: eduSOC's i2c_master alone, at 100 and 400 kHz,
#      against a slave that checks the I2C specification's timing; write,
#      read, repeated START, a wrong address, clock stretching
#   3. tb_lab_11: the chip against eduSOC's EDID model; the printed lines
#
# env:  SIMS       the simulators: janushdl (default; 4-state, --strict,
#                  --xprop merge), verilator (the backup), or both:
#                  "janushdl verilator"
#       WAVES      1: also tb_lab_11.fst (the first simulator of SIMS)
#       TRACE      1: also the bus for the drawings: edid_read.csv,
#                  stretch.csv (tb_i2c_master, 100 kHz)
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
WAVES=${WAVES:-0}
TRACE=${TRACE:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
. "$REPO/5.sim/jhdl-flags.sh"

SRC=$LAB/1.gowin/src
LIB=$REPO/2.rtl/1.lib
I2C=("$LIB/i2c/i2c_pkg.sv" "$LIB/0.vendor/GOWIN/fpga_iobuf.sv" "$LIB/i2c/i2c_engine.sv")
RTL=("$SRC/lab_11_pkg.sv" "${I2C[@]}" "$LIB/0.vendor/GOWIN/fpga_pll.sv" "$LIB/debounce.sv"
     "$REPO/1.labs/00.GPIO-LED-PushButton/LAB_3---PatternsAndButtons/1.gowin/src/button_press.sv"
     "$REPO/1.labs/07.UART/1.gowin/src/uart_tx.sv"
     "$SRC/edid_reader.sv" "$SRC/edid_printer.sv" "$SRC/lab_11.sv")
# eduSOC's i2c_master: its packages and the CSR's
MASTER=("$REPO/2.rtl/3.eduSOC/soc_pkg.sv" "$REPO/6.build/csr_build/generated-files/csr_pkg.sv"
        "${I2C[@]}" "$LIB/i2c/i2c_master.sv")
MODELS=$REPO/5.sim/0.models/gowin_prims.sv  # rPLL: 108 MHz, lock after 1 us; IOBUF
EDID=$REPO/5.sim/0.models/edid_model.sv

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

# 1. lint: an open output on purpose, .PIN (/*LINT:OK*/), waives its
# PINCONNECTEMPTY; any other finding fails
echo "== lint: lab_11"
printf '`verilator_config\nlint_off -file "%s"\n' "$MODELS" > models.vlt
"$VERILATOR" --lint-only -Wall --timing --top-module lab_11 models.vlt "$MODELS" "${RTL[@]}" \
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
    "$JHDL" --top "$tb" "${JHDL_FLAGS[@]}" --timescale 1ns/1ps \
      $( [ "$tb" = tb_i2c_master ] && echo "-gTRACE=$t" || echo "-gWAVES=$w" ) \
      "$@" 2>&1 | tee "$tb.jhdl.log"
    grep -q '^PASS' "$tb.jhdl.log" || rc=1
  else
    echo "== sim: $tb, Verilator"
    "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module "$tb" \
      --x-assign unique --x-initial unique \
      $( [ "$tb" = tb_i2c_master ] && echo "-GTRACE=$t" ||
         { echo "-GWAVES=$w"; [ "$w" = 1 ] && echo --trace-fst; } ) \
      --Mdir "obj_$tb" -o V$tb "$@" > "$tb.build.log" 2>&1 ||
      { echo "build failed: $OUT/$tb.build.log"; exit 1; }
    "obj_$tb/V$tb" +verilator+rand+reset+2 +verilator+seed+1 2>&1 | tee "$tb.log"
    grep -q '^PASS' "$tb.log" || rc=1
  fi
}
for s in janushdl verilator; do
  has $s || continue
  run $s tb_i2c_master "$MODELS" "${MASTER[@]}" "$SIM/tb_i2c_master.sv"
  run $s tb_lab_11 "$MODELS" "$EDID" "${RTL[@]}" "$SIM/tb_lab_11.sv"
  w=0
  t=0
done

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
