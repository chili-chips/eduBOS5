#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, bonus 3: step 6's MAC array with its results in a queue, and
# the queue's counters in hardware. Three runs:
#   1. tb_queue: the array and the queue on their bus (macq_soc), random
#      filters and bursts against a model: the counters, the sticky flag
#      and every pop. Both CPU helpers on (PLUS_PUSHPOP, PLUS_POP_VALID)
#      for each N in NS (Verilator) and for N = 8 (JanusHDL); then N = 8
#      with neither, and with each alone (Verilator)
#   2. tb_queue with mac_queue's planted bugs: BUG=1 (the wrap) and BUG=2
#      (the valid bit): each must FAIL
#   3. tb_lab_22_b3: the whole chip (lab_22_b3) running the firmware,
#      4.sw/examples/fir_queue.c (6.build: make app, when the RISC-V gcc is
#      here): step 6's FIR filter drained in bursts by the counters, every
#      output against NumPy's (step 6's fir.py expect), and an overflow on
#      purpose; each way the chip has: by the counters, by the valid
#      bit, by push-and-pop, by both. Verilator
#
# env:  SIMS     janushdl, verilator, or both (default)
#       TESTS    queue bug lab (default: all three)
#       NS       the lanes for tb_queue (default: 4 8 16 32)
#       WAVES    1: also the benches' .fst (open them in WaveCrux)
#       JHDL     default jhdl;  VERILATOR  default verilator
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
STEP3=$(cd ../../LAB_3---MacArray && pwd)
STEP6=$(cd ../../LAB_6---MacRing && pwd)
REPO=$(cd ../../../.. && pwd)
SIMS=${SIMS:-janushdl verilator}
TESTS=${TESTS:-queue bug lab}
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

RTL=("$REPO/2.rtl/3.eduSOC/soc_pkg.sv" "$REPO/2.rtl/3.eduSOC/soc_if.sv"
     "$S/generated/macq_csr_pkg.sv" "$S/generated/macq_csr.sv" "$S3/mac_pkg.sv" "$S3/mac_dot.sv"
     "$S3/mac_array.sv" "$S/mac_queue.sv" "$S/macq_soc.sv" "$SIM/tb_queue.sv")

# one Verilator run of tb_queue: name, N, BUG, PLUS_PUSHPOP, PLUS_POP_VALID
vl_queue() {
  "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_queue \
    $([ "$WAVES" = 1 ] && echo --trace-fst) -GN="$2" -GBUG="$3" -GPLUS_PUSHPOP="1'b$4" \
    -GPLUS_POP_VALID="1'b$5" -GWAVES="1'b$WAVES" \
    --Mdir obj_dir.$1 -o Vtb "${RTL[@]}" > build.$1.log 2>&1 ||
    { echo "build failed: $OUT/build.$1.log"; exit 1; }
  obj_dir.$1/Vtb 2>&1 | tee sim.$1.log | grep -E '^(tb_queue|PASS|FAIL)'
}

# 1. the array and the queue on their bus
if has "$TESTS" queue; then
  if has "$SIMS" janushdl; then
    echo "== sim: tb_queue, N = 8, both helpers, JanusHDL ${JHDL_FLAGS[*]}"
    "$JHDL" --top tb_queue "${JHDL_FLAGS[@]}" --timescale 1ns/1ps -gN=8 -gWAVES="$WAVES" \
      -gPLUS_PUSHPOP=1 -gPLUS_POP_VALID=1 \
      "${RTL[@]}" 2>&1 | tee sim.queue.jhdl.log | grep -E '^(tb_queue|PASS|FAIL|ERROR)'
    grep -q '^PASS' sim.queue.jhdl.log || rc=1
  fi
  if has "$SIMS" verilator; then
    for n in $NS; do
      echo "== sim: tb_queue, N = $n, both helpers, Verilator"
      vl_queue queue$n "$n" 0 1 1
      grep -q '^PASS' sim.queue$n.log || rc=1
    done
    for h in 00 10 01; do  # PLUS_PUSHPOP, PLUS_POP_VALID
      echo "== sim: tb_queue, N = 8, PLUS_PUSHPOP = ${h:0:1}, PLUS_POP_VALID = ${h:1:1}, Verilator"
      vl_queue queue8_$h 8 0 "${h:0:1}" "${h:1:1}"
      grep -q '^PASS' sim.queue8_$h.log || rc=1
    done
  fi
fi

# 2. the planted bugs: the bench must catch each. BUG, PLUS_PUSHPOP,
# PLUS_POP_VALID, what it is
if has "$TESTS" bug && has "$SIMS" verilator; then
  for b in "1 0 0:the pointers one slot short" "2 1 1:the valid bit one result early"; do
    set -- ${b%%:*}
    echo "== sim: tb_queue, N = 8, BUG = $1 (${b#*:}), Verilator"
    vl_queue bug$1 8 "$1" "$2" "$3"
    if grep -q '^FAIL' sim.bug$1.log; then
      echo "ok: the bench catches planted bug $1; its first errors:"
      grep -m3 '^ERROR' sim.bug$1.log | sed 's/^/  /'
      grep '^tb_queue' sim.bug$1.log | sed 's/^/  /'
    else
      echo "ERROR: planted bug $1 passed the bench"
      rc=1
    fi
  done
fi

# 3. the chip and its firmware
if has "$TESTS" lab && has "$SIMS" verilator; then
  if command -v riscv-none-elf-gcc > /dev/null; then
    make -s -C "$REPO/6.build" app APP=fir_queue > firmware.fir_queue.log 2>&1 ||
      { cat firmware.fir_queue.log; exit 1; }
  fi
  cp "$REPO/6.build/sw_build/fir_queue/imem.hex" fir_queue.hex
  python3 "$STEP6/fir.py" expect > fir.want.txt
  mapfile -t RTLS < <(cd "$REPO" && top_rtl 2.rtl mac_lab22_b3 | tr ' ' '\n' | grep . |
    sed "s|^|$REPO/|")
  FILES=("$M/gowin_prims.sv" "${RTLS[@]}" "$M/sdram_model.sv" "$SIM/tb_lab_22_b3.sv")
  echo "== Verilator build: tb_lab_22_b3"
  "$VERILATOR" --cc --exe --build -j 4 --prefix Vtb --timing --timescale 1ns/1ps -Wno-fatal \
    -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module tb_lab_22_b3 --x-assign unique \
    --x-initial unique -I"$REPO/6.build/sw_build" -MAKEFLAGS OPT_FAST=-O3 \
    -CFLAGS "-O2 -march=native" $([ "$WAVES" = 1 ] && echo --trace-fst) -GWAVES="1'b$WAVES" \
    --Mdir obj_dir.lab "${FILES[@]}" "$REPO/5.sim/1.core/vmain.cpp" > build.lab.log 2>&1 ||
    { echo "build failed: $OUT/build.lab.log"; grep -m8 %Error build.lab.log; exit 1; }
  log=sim.fir_queue.log
  obj_dir.lab/Vtb +verilator+rand+reset+2 +verilator+seed+1 +IMEM=fir_queue.hex > $log 2>&1
  grep -aq '^PASS' $log || { echo "ERROR: fir_queue: no PASS ($OUT/$log)"; rc=1; }
  grep -a "UART| fir: " $log | sed 's/.*UART| //; s/\r//' > fir.got.txt
  if cmp -s fir.want.txt fir.got.txt; then
    echo "ok: fir_queue: $(($(wc -l < fir.want.txt) * 16)) samples as fir.py's (NumPy)"
    grep -a "UART| fir_queue: " $log | grep -v done | sed 's/.*UART|/  /'
  else
    echo "ERROR: fir_queue: the outputs differ from fir.py's"
    diff fir.want.txt fir.got.txt | head -4
    rc=1
  fi
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
