#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, step 4: the MAC as an instruction. Two benches:
#   1. tb_mac_cfu: the unit (mac_cfu) on its own, random requests against
#      a model, as eduBOS5 sends them; JanusHDL and Verilator
#   2. tb_lab_22_4: the whole chip (lab_22_4) running the firmware,
#      4.sw/examples/composer_cfu.c and voice_cfu.c (6.build: make app,
#      when the RISC-V gcc is here). Checked against step 1: the tunes are
#      quant.py's, note for note; the gains vquant.py's, gain for gain; and
#      the firmware's own tests, mac4 against the C dot product and every
#      output against step 1's C on the CPU. Their clocks. Verilator
#      (eduSOC is large)
#
# env:  SIMS     janushdl, verilator, or both (default)
#       TESTS    cfu lab (default: both)
#       WAVES    1: also the benches' .fst (open them in WaveCrux)
#       JHDL     default jhdl;  VERILATOR  default verilator
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
STEP1=$(cd ../../LAB_1---Int8C && pwd)
STEP3=$(cd ../../LAB_3---MacArray && pwd)
REPO=$(cd ../../../.. && pwd)
SIMS=${SIMS:-janushdl verilator}
TESTS=${TESTS:-cfu lab}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
WAVES=${WAVES:-0}
has() { case " $1 " in *" $2 "*) ;; *) return 1 ;; esac; }
has "$SIMS" janushdl || has "$SIMS" verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
. "$REPO/5.sim/jhdl-flags.sh"
. "$REPO/6.build/hw_build.lint/sources.sh"

S=$LAB/1.gowin/src
S3=$STEP3/1.gowin/src
M=$REPO/5.sim/0.models
OUT=${OUT:-$SIM/output}
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"
rc=0

# 1. the unit on its own
if has "$TESTS" cfu; then
  RTL=("$REPO/2.rtl/2.eduBOS5/edubos5_pkg.sv" "$S3/mac_pkg.sv" "$S3/mac_dot.sv" "$S/mac_cfu.sv"
       "$SIM/tb_mac_cfu.sv")
  if has "$SIMS" janushdl; then
    echo "== sim: tb_mac_cfu, JanusHDL ${JHDL_FLAGS[*]}"
    "$JHDL" --top tb_mac_cfu "${JHDL_FLAGS[@]}" --timescale 1ns/1ps -gWAVES="$WAVES" \
      "${RTL[@]}" 2>&1 | tee sim.cfu.jhdl.log
    grep -q '^PASS' sim.cfu.jhdl.log || rc=1
  fi
  if has "$SIMS" verilator; then
    echo "== sim: tb_mac_cfu, Verilator"
    "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_mac_cfu \
      $([ "$WAVES" = 1 ] && echo --trace-fst) -GWAVES="1'b$WAVES" \
      --Mdir obj_dir.cfu -o Vtb "${RTL[@]}" > build.cfu.log 2>&1 ||
      { echo "build failed: $OUT/build.cfu.log"; exit 1; }
    obj_dir.cfu/Vtb 2>&1 | tee sim.cfu.log | grep -E '^(tb_mac_cfu|PASS|FAIL|ERROR)'
    grep -q '^PASS' sim.cfu.log || rc=1
  fi
fi

# 2. the chip and its firmware
if has "$TESTS" lab && has "$SIMS" verilator; then
  for app in composer_cfu voice_cfu; do
    if command -v riscv-none-elf-gcc > /dev/null; then
      make -s -C "$REPO/6.build" app APP=$app > firmware.$app.log 2>&1 ||
        { cat firmware.$app.log; exit 1; }
    fi
    cp "$REPO/6.build/sw_build/$app/imem.hex" $app.hex
  done
  for seed in 1 2 3 4; do
    python3 "$STEP1/quant.py" tune $seed
  done > tunes.want.txt
  python3 "$STEP1/vquant.py" frames > frames.want.txt
  mapfile -t RTLS < <(cd "$REPO" && top_rtl 2.rtl mac_lab22_4 | tr ' ' '\n' | grep . |
    sed "s|^|$REPO/|")
  FILES=("$M/gowin_prims.sv" "${RTLS[@]}" "$M/sdram_model.sv" "$SIM/tb_lab_22_4.sv")
  echo "== Verilator build: tb_lab_22_4"
  "$VERILATOR" --cc --exe --build -j 4 --prefix Vtb --timing --timescale 1ns/1ps -Wno-fatal \
    -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module tb_lab_22_4 --x-assign unique \
    --x-initial unique -I"$REPO/6.build/sw_build" -MAKEFLAGS OPT_FAST=-O3 \
    -CFLAGS "-O2 -march=native" $([ "$WAVES" = 1 ] && echo --trace-fst) -GWAVES="1'b$WAVES" \
    --Mdir obj_dir.lab "${FILES[@]}" "$REPO/5.sim/1.core/vmain.cpp" > build.lab.log 2>&1 ||
    { echo "build failed: $OUT/build.lab.log"; grep -m8 %Error build.lab.log; exit 1; }
  for app in composer_cfu voice_cfu; do
    log=sim.$app.log
    obj_dir.lab/Vtb +verilator+rand+reset+2 +verilator+seed+1 "+IMEM=$app.hex" > $log 2>&1
    grep -aq '^PASS' $log || { echo "ERROR: $app: no PASS ($OUT/$log)"; rc=1; }
    if [ $app = composer_cfu ]; then
      grep -a "UART| tune: " $log | sed 's/.*UART| tune: //; s/\r//' > tunes.got.txt
      if cmp -s tunes.want.txt tunes.got.txt; then
        echo "ok: composer_cfu: 4 tunes as quant.py's"
        grep -a "UART| composer_cfu: \([0-9]* \(words\|windows\)\|the first\)" $log | sed 's/.*UART|/  /'
        grep -a "UART| composer_cfu: seed" $log | sed 's/.*UART|/  /'
      else
        echo "ERROR: composer_cfu: the tunes differ from quant.py's"
        diff tunes.want.txt tunes.got.txt | head -4
        rc=1
      fi
    else
      grep -ao "voice: [0-9]* -[0-9]*: [0-9 ]*" $log | sed 's/ *$//' > frames.got.txt || true
      if cmp -s frames.want.txt frames.got.txt; then
        echo "ok: voice_cfu: $(wc -l < frames.want.txt) frames as vquant.py's;$(
          grep -a "UART| voice_cfu: [0-9]* frames" $log | sed 's/.*voice_cfu://')"
        grep -a "UART| voice_cfu: [0-9]* clocks" $log | sed 's/.*UART|/  /'
      else
        echo "ERROR: voice_cfu: the gains differ from vquant.py's"
        diff frames.want.txt frames.got.txt | head -4
        rc=1
      fi
    fi
  done
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
