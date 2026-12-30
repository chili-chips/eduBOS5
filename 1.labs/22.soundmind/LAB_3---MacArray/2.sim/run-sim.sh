#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, step 3: the MAC array. Two benches:
#   1. tb_mac: the array on its bus (mac_soc), random layers against a
#      model; for each N in NS (Verilator) and for N = 8 (JanusHDL)
#   2. tb_lab_22_3: the whole chip (lab_22_3) running the firmware,
#      4.sw/examples/composer_mac.c and voice_mac.c (6.build: make app,
#      when the RISC-V gcc is here). Checked against step 1: the tunes are
#      quant.py's, note for note; the gains vquant.py's, gain for gain; and
#      the firmware's own test, every output of the MAC against step 1's C
#      on the CPU. Their clocks for each N in NS. Verilator (eduSOC is
#      large)
#
# env:  SIMS     janushdl, verilator, or both (default)
#       TESTS    mac lab (default: both)
#       NS       the lanes to run (default: 4 8 16 32)
#       WAVES    1: also the benches' .fst (open them in WaveCrux)
#       BUGS     1: also the planted bug (ROUND_BUG=1: the output stage floors),
#                tb_mac, N = 8, Verilator: it must fail
#       JHDL     default jhdl;  VERILATOR  default verilator
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
STEP1=$(cd ../../LAB_1---Int8C && pwd)
REPO=$(cd ../../../.. && pwd)
SIMS=${SIMS:-janushdl verilator}
TESTS=${TESTS:-mac lab}
NS=${NS:-4 8 16 32}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
WAVES=${WAVES:-0}
BUGS=${BUGS:-0}
has() { case " $1 " in *" $2 "*) ;; *) return 1 ;; esac; }
has "$SIMS" janushdl || has "$SIMS" verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
. "$REPO/5.sim/jhdl-flags.sh"
. "$REPO/6.build/hw_build.lint/sources.sh"

S=$LAB/1.gowin/src
NN=$REPO/2.rtl/1.lib/nn
M=$REPO/5.sim/0.models
OUT=${OUT:-$SIM/output}
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"
rc=0

# 1. the array on its bus
if has "$TESTS" mac; then
  RTL=("$REPO/2.rtl/3.eduSOC/soc_pkg.sv" "$REPO/2.rtl/3.eduSOC/soc_if.sv"
       "$S/generated/mac_csr_pkg.sv" "$S/generated/mac_csr.sv" "$NN/mac_pkg.sv" "$NN/mac_dot.sv"
       "$NN/mac_array.sv" "$S/mac_soc.sv" "$SIM/tb_mac.sv")
  if has "$SIMS" janushdl; then
    echo "== sim: tb_mac, N = 8, JanusHDL ${JHDL_FLAGS[*]}"
    "$JHDL" --top tb_mac "${JHDL_FLAGS[@]}" --timescale 1ns/1ps -gN=8 -gWAVES="$WAVES" \
      "${RTL[@]}" 2>&1 | tee sim.mac.jhdl.log
    grep -q '^PASS' sim.mac.jhdl.log || rc=1
  fi
  if has "$SIMS" verilator; then
    for n in $NS; do
      echo "== sim: tb_mac, N = $n, Verilator"
      "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_mac \
        $([ "$WAVES" = 1 ] && echo --trace-fst) -GN="$n" -GWAVES="1'b$WAVES" \
        --Mdir obj_dir.mac$n -o Vtb "${RTL[@]}" > build.mac$n.log 2>&1 ||
        { echo "build failed: $OUT/build.mac$n.log"; exit 1; }
      obj_dir.mac$n/Vtb 2>&1 | tee sim.mac$n.log | grep -E '^(tb_mac|PASS|FAIL|ERROR)'
      grep -q '^PASS' sim.mac$n.log || rc=1
    done
    if [ "$BUGS" = 1 ]; then
      echo "== sim: tb_mac, N = 8, ROUND_BUG=1 (a floor for the round), Verilator: must fail"
      "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_mac \
        -GN=8 -GROUND_BUG=1 --Mdir obj_dir.bug -o Vtb "${RTL[@]}" > build.bug.log 2>&1 ||
        { echo "build failed: $OUT/build.bug.log"; exit 1; }
      obj_dir.bug/Vtb > sim.bug.log 2>&1 || true
      if grep -q '^FAIL' sim.bug.log; then
        echo "-- ROUND_BUG=1 caught: $(grep -m1 '^ERROR' sim.bug.log); $(grep -m1 '^FAIL' sim.bug.log)"
      else
        echo "-- ROUND_BUG=1 NOT caught"
        rc=1
      fi
    fi
  fi
fi

# 2. the chip and its firmware, for each N
if has "$TESTS" lab && has "$SIMS" verilator; then
  for app in composer_mac voice_mac; do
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
  mapfile -t RTLS < <(cd "$REPO" && top_rtl 2.rtl mac_lab22_3 | tr ' ' '\n' | grep . |
    sed "s|^|$REPO/|")
  FILES=("$M/gowin_prims.sv" "${RTLS[@]}" "$M/sdram_model.sv" "$SIM/tb_lab_22_3.sv")
  echo "== Verilator build: tb_lab_22_3"
  for n in $NS; do
    "$VERILATOR" --cc --exe --build -j 4 --prefix Vtb --timing --timescale 1ns/1ps -Wno-fatal \
      -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module tb_lab_22_3 --x-assign unique \
      --x-initial unique -I"$REPO/6.build/sw_build" -MAKEFLAGS OPT_FAST=-O3 \
      -CFLAGS "-O2 -march=native" $([ "$WAVES" = 1 ] && echo --trace-fst) -GWAVES="1'b$WAVES" \
      -GMAC_N="$n" --Mdir obj_dir.lab$n "${FILES[@]}" "$REPO/5.sim/1.core/vmain.cpp" \
      > build.lab$n.log 2>&1 ||
      { echo "build failed: $OUT/build.lab$n.log"; grep -m8 %Error build.lab$n.log; exit 1; }
    for app in composer_mac voice_mac; do
      log=sim.$app.$n.log
      obj_dir.lab$n/Vtb +verilator+rand+reset+2 +verilator+seed+1 "+IMEM=$app.hex" > $log 2>&1
      grep -aq '^PASS' $log || { echo "ERROR: $app, N = $n: no PASS ($OUT/$log)"; rc=1; }
      if [ $app = composer_mac ]; then
        grep -a "UART| tune: " $log | sed 's/.*UART| tune: //; s/\r//' > tunes.got.$n.txt
        if cmp -s tunes.want.txt tunes.got.$n.txt; then
          echo "ok: composer_mac, N = $n: 4 tunes as quant.py's;$(grep -a "UART| composer_mac: [0-9]* windows" $log |
            sed 's/.*composer_mac://')"
          grep -a "UART| composer_mac: seed" $log | sed 's/.*UART|/  /'
        else
          echo "ERROR: composer_mac, N = $n: the tunes differ from quant.py's"
          diff tunes.want.txt tunes.got.$n.txt | head -4
          rc=1
        fi
      else
        grep -ao "voice: [0-9]* -[0-9]*: [0-9 ]*" $log | sed 's/ *$//' > frames.got.$n.txt || true
        if cmp -s frames.want.txt frames.got.$n.txt; then
          echo "ok: voice_mac, N = $n: $(wc -l < frames.want.txt) frames as vquant.py's;$(
            grep -a "UART| voice_mac: [0-9]* frames" $log | sed 's/.*voice_mac://')"
          grep -a "UART| voice_mac: [0-9]* clocks" $log | sed 's/.*UART|/  /'
        else
          echo "ERROR: voice_mac, N = $n: the gains differ from vquant.py's"
          diff frames.want.txt frames.got.$n.txt | head -4
          rc=1
        fi
      fi
    done
  done
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
