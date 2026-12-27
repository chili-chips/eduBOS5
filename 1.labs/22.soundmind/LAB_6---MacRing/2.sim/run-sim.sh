#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, step 6: the MAC array with X as a ring. Two benches:
#   1. tb_ring: the array on its bus (mac6_soc), random rings, windows and
#      filters against a model; for each N in NS (Verilator) and for N = 8
#      (JanusHDL)
#   2. tb_lab_22_6: the whole chip (lab_22_6) running the firmware,
#      4.sw/examples/fir_ring.c (6.build: make app, when the RISC-V gcc is
#      here): an FIR filter on a clarinet, every output against NumPy's
#      (fir.py expect) and the CPU's. Its clocks a sample. Verilator
#
# env:  SIMS     janushdl, verilator, or both (default)
#       TESTS    ring lab (default: both)
#       NS       the lanes for tb_ring (default: 4 8 16 32)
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
TESTS=${TESTS:-ring lab}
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

# 1. the array on its bus
if has "$TESTS" ring; then
  RTL=("$REPO/2.rtl/3.eduSOC/soc_pkg.sv" "$REPO/2.rtl/3.eduSOC/soc_if.sv"
       "$S/generated/mac6_csr_pkg.sv" "$S/generated/mac6_csr.sv" "$S3/mac_pkg.sv" "$S3/mac_dot.sv"
       "$S3/mac_array.sv" "$S/mac6_soc.sv" "$SIM/tb_ring.sv")
  if has "$SIMS" janushdl; then
    echo "== sim: tb_ring, N = 8, JanusHDL ${JHDL_FLAGS[*]}"
    "$JHDL" --top tb_ring "${JHDL_FLAGS[@]}" --timescale 1ns/1ps -gN=8 -gWAVES="$WAVES" \
      "${RTL[@]}" 2>&1 | tee sim.ring.jhdl.log
    grep -q '^PASS' sim.ring.jhdl.log || rc=1
  fi
  if has "$SIMS" verilator; then
    for n in $NS; do
      echo "== sim: tb_ring, N = $n, Verilator"
      "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module tb_ring \
        $([ "$WAVES" = 1 ] && echo --trace-fst) -GN="$n" -GWAVES="1'b$WAVES" \
        --Mdir obj_dir.ring$n -o Vtb "${RTL[@]}" > build.ring$n.log 2>&1 ||
        { echo "build failed: $OUT/build.ring$n.log"; exit 1; }
      obj_dir.ring$n/Vtb 2>&1 | tee sim.ring$n.log | grep -E '^(tb_ring|PASS|FAIL|ERROR)'
      grep -q '^PASS' sim.ring$n.log || rc=1
    done
  fi
fi

# 2. the chip and its firmware
if has "$TESTS" lab && has "$SIMS" verilator; then
  python3 "$LAB/fir.py" check
  if command -v riscv-none-elf-gcc > /dev/null; then
    make -s -C "$REPO/6.build" app APP=fir_ring > firmware.fir_ring.log 2>&1 ||
      { cat firmware.fir_ring.log; exit 1; }
  fi
  cp "$REPO/6.build/sw_build/fir_ring/imem.hex" fir_ring.hex
  python3 "$LAB/fir.py" expect > fir.want.txt
  mapfile -t RTLS < <(cd "$REPO" && top_rtl 2.rtl mac_lab22_6 | tr ' ' '\n' | grep . |
    sed "s|^|$REPO/|")
  FILES=("$M/gowin_prims.sv" "${RTLS[@]}" "$M/sdram_model.sv" "$SIM/tb_lab_22_6.sv")
  echo "== Verilator build: tb_lab_22_6"
  "$VERILATOR" --cc --exe --build -j 4 --prefix Vtb --timing --timescale 1ns/1ps -Wno-fatal \
    -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module tb_lab_22_6 --x-assign unique \
    --x-initial unique -I"$REPO/6.build/sw_build" -MAKEFLAGS OPT_FAST=-O3 \
    -CFLAGS "-O2 -march=native" $([ "$WAVES" = 1 ] && echo --trace-fst) -GWAVES="1'b$WAVES" \
    --Mdir obj_dir.lab "${FILES[@]}" "$REPO/5.sim/1.core/vmain.cpp" > build.lab.log 2>&1 ||
    { echo "build failed: $OUT/build.lab.log"; grep -m8 %Error build.lab.log; exit 1; }
  log=sim.fir_ring.log
  obj_dir.lab/Vtb +verilator+rand+reset+2 +verilator+seed+1 +IMEM=fir_ring.hex > $log 2>&1
  grep -aq '^PASS' $log || { echo "ERROR: fir_ring: no PASS ($OUT/$log)"; rc=1; }
  grep -a "UART| fir: " $log | sed 's/.*UART| //; s/\r//' > fir.got.txt
  if cmp -s fir.want.txt fir.got.txt; then
    echo "ok: fir_ring: $(($(wc -l < fir.want.txt) * 16)) samples as fir.py's (NumPy)"
    grep -a "UART| fir_ring: " $log | grep -v done | sed 's/.*UART|/  /'
  else
    echo "ERROR: fir_ring: the outputs differ from fir.py's"
    diff fir.want.txt fir.got.txt | head -4
    rc=1
  fi
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
