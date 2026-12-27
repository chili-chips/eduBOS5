#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, step 7: the draw. Three checks:
#   1. gumbel.py prove: the Gumbel-max draw has the odds 2^(logit / 16),
#      chi-square on the composer's own logits (NumPy)
#   2. tb_draw: the MAC array and its draw on the bus (mac7_soc), random
#      layers, each drawn row against a model; for each N in NS
#      (Verilator) and for N = 8 (JanusHDL)
#   3. tb_lab_22_7: the whole chip (lab_22_7) running the firmware,
#      4.sw/examples/composer_gumbel.c (6.build: make app, when the RISC-V
#      gcc is here): its tunes are gumbel.py's, note for note; the MAC's
#      draws are the C's. Where step 3's clocks go, and the clocks of each
#      draw. Verilator
#
# env:  SIMS     janushdl, verilator, or both (default)
#       TESTS    prove draw lab (default: all)
#       NS       the lanes for tb_draw (default: 4 8 16 32)
#       WAVES    1: also the benches' .fst (open them in WaveCrux)
#       JHDL     default jhdl;  VERILATOR  default verilator
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
STEP3=$(cd ../../LAB_3---MacArray && pwd)
REPO=$(cd ../../../.. && pwd)
SIMS=${SIMS:-janushdl verilator}
TESTS=${TESTS:-prove draw lab}
NS=${NS:-4 8 16 32}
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

python3 "$LAB/gumbel.py" check

# 1. the odds
if has "$TESTS" prove; then
  echo "== gumbel.py prove"
  python3 "$LAB/gumbel.py" prove | tee prove.log
  grep -q 'prove: PASS' prove.log || rc=1
fi

# 2. the array and its draw on the bus
if has "$TESTS" draw; then
  RTL=("$REPO/2.rtl/3.eduSOC/soc_pkg.sv" "$REPO/2.rtl/3.eduSOC/soc_if.sv"
       "$S/generated/mac7_csr_pkg.sv" "$S/generated/mac7_csr.sv" "$S3/mac_pkg.sv" "$S/gumbel_pkg.sv"
       "$S3/mac_dot.sv" "$S3/mac_array.sv" "$S/mac_draw.sv" "$S/mac7_soc.sv" "$SIM/tb_draw.sv")
  if has "$SIMS" janushdl; then
    echo "== sim: tb_draw, N = 8, JanusHDL ${JHDL_FLAGS[*]}"
    "$JHDL" --top tb_draw "${JHDL_FLAGS[@]}" --timescale 1ns/1ps -gN=8 -gWAVES="$WAVES" \
      "${RTL[@]}" 2>&1 | tee sim.draw.jhdl.log
    grep -q '^PASS' sim.draw.jhdl.log || rc=1
  fi
  if has "$SIMS" verilator; then
    for n in $NS; do
      echo "== sim: tb_draw, N = $n, Verilator"
      "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_draw \
        $([ "$WAVES" = 1 ] && echo --trace-fst) -GN="$n" -GWAVES="1'b$WAVES" \
        --Mdir obj_dir.draw$n -o Vtb "${RTL[@]}" > build.draw$n.log 2>&1 ||
        { echo "build failed: $OUT/build.draw$n.log"; exit 1; }
      obj_dir.draw$n/Vtb 2>&1 | tee sim.draw$n.log | grep -E '^(tb_draw|PASS|FAIL|ERROR)'
      grep -q '^PASS' sim.draw$n.log || rc=1
    done
  fi
fi

# 3. the chip and its firmware
if has "$TESTS" lab && has "$SIMS" verilator; then
  if command -v riscv-none-elf-gcc > /dev/null; then
    make -s -C "$REPO/6.build" app APP=composer_gumbel > firmware.composer_gumbel.log 2>&1 ||
      { cat firmware.composer_gumbel.log; exit 1; }
  fi
  cp "$REPO/6.build/sw_build/composer_gumbel/imem.hex" composer_gumbel.hex
  for seed in 1 2 3 4; do
    python3 "$LAB/gumbel.py" tune $seed
  done > tunes.want.txt
  mapfile -t RTLS < <(cd "$REPO" && top_rtl 2.rtl mac_lab22_7 | tr ' ' '\n' | grep . |
    sed "s|^|$REPO/|")
  FILES=("$M/gowin_prims.sv" "${RTLS[@]}" "$M/sdram_model.sv" "$SIM/tb_lab_22_7.sv")
  echo "== Verilator build: tb_lab_22_7"
  "$VERILATOR" --cc --exe --build -j 4 --prefix Vtb --timing --timescale 1ns/1ps -Wno-fatal \
    -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module tb_lab_22_7 --x-assign unique \
    --x-initial unique -I"$REPO/6.build/sw_build" -MAKEFLAGS OPT_FAST=-O3 \
    -CFLAGS "-O2 -march=native" $([ "$WAVES" = 1 ] && echo --trace-fst) -GWAVES="1'b$WAVES" \
    --Mdir obj_dir.lab "${FILES[@]}" "$REPO/5.sim/1.core/vmain.cpp" > build.lab.log 2>&1 ||
    { echo "build failed: $OUT/build.lab.log"; grep -m8 %Error build.lab.log; exit 1; }
  log=sim.composer_gumbel.log
  obj_dir.lab/Vtb +verilator+rand+reset+2 +verilator+seed+1 +IMEM=composer_gumbel.hex > $log 2>&1
  grep -aq '^PASS' $log || { echo "ERROR: composer_gumbel: no PASS ($OUT/$log)"; rc=1; }
  grep -a "UART| tune: " $log | sed 's/.*UART| tune: //; s/\r//' > tunes.got.txt
  if cmp -s tunes.want.txt tunes.got.txt; then
    echo "ok: composer_gumbel: 4 tunes as gumbel.py's"
    grep -a "UART| composer_gumbel: " $log | grep -v done | sed 's/.*UART|/  /'
  else
    echo "ERROR: composer_gumbel: the tunes differ from gumbel.py's"
    diff tunes.want.txt tunes.got.txt | head -4
    rc=1
  fi
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
