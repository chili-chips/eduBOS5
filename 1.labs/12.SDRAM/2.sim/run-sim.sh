#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 12, SDRAM, in JanusHDL (Verilator the backup):
#   1. lint of the chip, lab_12 (Verilator -Wall)
#   2. tb_sdram_ctrl: eduSOC's sdram_ctrl alone, against the SDRAM model,
#      which checks the datasheets' timing; banks, rows, byte masks,
#      random reads and writes, the refresh
#   3. tb_lab_12: the chip against the SDRAM model; the printed lines
# each for sdram_ctrl's part 2 settings: OPEN_PAGE, LAZY_REFRESH and
# BANK_INTERLEAVE as three digits, 0 or 1 ("100": OPEN_PAGE only), and
# BANK_XOR as an optional fourth ("1111": all four)
#
# env:  SIMS       the simulators: janushdl (default; 4-state, --strict,
#                  --xprop merge), verilator (the backup), or both:
#                  "janushdl verilator"
#       WAVES      1: also tb_lab_12.fst (the first simulator of SIMS)
#       TRACE      1: also the pins of one write and one read, for the
#                  drawings: access.csv (tb_sdram_ctrl)
#       CONFIGS    the settings tb_sdram_ctrl runs (default
#                  "000 100 010 001 111 1111": each alone, then all)
#       LAB_CONFIGS  the settings tb_lab_12 runs (default "000 111")
#       TRAFFIC    1: tb_sdram_ctrl's test 8 only (standard traffic, at
#                  the chip's refresh rate), no tb_lab_12; e.g.
#                  TRAFFIC=1 SIMS=verilator CONFIGS="111 1111"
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
TRAFFIC=${TRAFFIC:-0}
CONFIGS=${CONFIGS:-000 100 010 001 111 1111}
LAB_CONFIGS=${LAB_CONFIGS:-000 111}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
. "$REPO/5.sim/jhdl-flags.sh"

SRC=$LAB/1.gowin/src
LIB=$REPO/2.rtl/1.lib
CTRL=("$LIB/sdram/sdram_pkg.sv" "$LIB/sdram/sdram_if.sv" "$LIB/0.vendor/GOWIN/fpga_iobuf.sv"
      "$LIB/sdram/sdram_ctrl.sv")
RTL=("$SRC/lab_12_pkg.sv" "${CTRL[@]}" "$LIB/0.vendor/GOWIN/fpga_pll.sv" "$LIB/debounce.sv"
     "$REPO/1.labs/00.GPIO-LED-PushButton/LAB_3---PatternsAndButtons/1.gowin/src/button_press.sv"
     "$REPO/1.labs/07.UART/1.gowin/src/uart_tx.sv"
     "$SRC/sdram_tester.sv" "$SRC/sdram_printer.sv" "$SRC/lab_12.sv")
MODELS=$REPO/5.sim/0.models/gowin_prims.sv  # rPLL: 108 MHz, lock after 1 us; IOBUF
SDRAM=$REPO/5.sim/0.models/sdram_model.sv

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

# 1. lint: an open output on purpose, .PIN (/*LINT:OK*/), waives its
# PINCONNECTEMPTY; any other finding fails
echo "== lint: lab_12"
printf '`verilator_config\nlint_off -file "%s"\n' "$MODELS" > models.vlt
"$VERILATOR" --lint-only -Wall --timing --top-module lab_12 models.vlt "$MODELS" "${RTL[@]}" \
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
run() {  # run <simulator> <bench> <settings> <files...>
  local s=$1 tb=$2 c=$3 g n
  shift 3
  g="OPEN_PAGE=${c:0:1} LAZY_REFRESH=${c:1:1} BANK_INTERLEAVE=${c:2:1} BANK_XOR=${c:3:1}"
  [ -n "${c:3:1}" ] || g="${g}0"  # no fourth digit: BANK_XOR=0
  [ "$tb" = tb_sdram_ctrl ] && [ "$TRAFFIC" = 1 ] && g="$g TRAFFIC=1 REFI_NS=15625"
  n=$tb.$c
  if [ "$s" = janushdl ]; then
    echo "== sim: $tb, $g, JanusHDL ${JHDL_FLAGS[*]}"
    # shellcheck disable=SC2046  # the -g list: several words
    "$JHDL" --top "$tb" "${JHDL_FLAGS[@]}" --timescale 1ns/1ps $(printf -- '-g%s ' $g) \
      $( [ "$tb" = tb_sdram_ctrl ] && echo "-gTRACE=$t" || echo "-gWAVES=$w" ) \
      "$@" 2>&1 | tee "$n.jhdl.log"
    grep -q '^PASS' "$n.jhdl.log" || rc=1
  else
    echo "== sim: $tb, $g, Verilator"
    # shellcheck disable=SC2046
    "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module "$tb" \
      --x-assign unique --x-initial unique $(printf -- '-G%s ' $g) \
      $( [ "$tb" = tb_sdram_ctrl ] && echo "-GTRACE=$t" ||
         { echo "-GWAVES=$w"; [ "$w" = 1 ] && echo --trace-fst; } ) \
      --Mdir "obj_$n" -o "V$tb" "$@" > "$n.build.log" 2>&1 ||
      { echo "build failed: $OUT/$n.build.log"; exit 1; }
    "obj_$n/V$tb" +verilator+rand+reset+2 +verilator+seed+1 2>&1 | tee "$n.log"
    grep -q '^PASS' "$n.log" || rc=1
  fi
}
for s in janushdl verilator; do
  has $s || continue
  for c in $CONFIGS; do
    run $s tb_sdram_ctrl "$c" "$MODELS" "$SDRAM" "${CTRL[@]}" "$SIM/tb_sdram_ctrl.sv"
    t=0
  done
  [ "$TRAFFIC" = 1 ] && continue
  for c in $LAB_CONFIGS; do
    run $s tb_lab_12 "$c" "$MODELS" "$SDRAM" "${RTL[@]}" "$SIM/tb_lab_12.sv"
    w=0
  done
done

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
