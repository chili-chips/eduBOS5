#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The IMEM bench (tb_imem.sv): imem.sv in words (PLUS_RVC=0) and halfwords
# (PLUS_RVC=1), fetches at any alignment, loads and UART writes against a
# model. Its initial value is a random image, made into imem.INIT.vh and
# imem.hex by 6.build/imem.INIT.py. JanusHDL (the primary; 4-state,
# --strict, --xprop merge), Icarus (after sv2v) and Verilator (the backup).
#
# usage: [SEED=<n>] [SIMS="janushdl icarus verilator"] bash run-imem.sh
#   SEED  the image and the random requests (default: a random seed, printed)
#   SIMS  the simulators (default "janushdl icarus"); one listed
#         but not on PATH fails the run, but Icarus is skipped, said so
# Exits 1 if a simulator that runs does not end in the PASS line, or if none runs.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$HERE/../.." && pwd)
. "$HERE/../jhdl-flags.sh"
SRC=("$R/2.rtl/3.eduSOC/soc_pkg.sv" "$R/2.rtl/2.eduBOS5/imem.sv" "$HERE/tb_imem.sv")
SIMS=${SIMS:-janushdl icarus}
SEED=${SEED:-$((RANDOM + 1))}
echo "SEED=$SEED"
W=$(mktemp -d "${TMPDIR:-/tmp}/imem_edusoc.XXXX")
# the work folder goes when the run passes; when it fails or is stopped, it
# stays and its path is printed
PASSED=0
trap '[ $PASSED = 1 ] && rm -rf "$W" || echo "work folder kept: $W"' EXIT
trap 'echo; echo "run-imem: stopped"; exit 130' INT TERM
cd "$W"
fails=0
ran=0

# the image: random words, IMEM full
BYTES=$(sed -nE 's/.*IMEM_BYTES *= *([0-9]+) *\* *1024;.*/\1/p' "$R/2.rtl/3.eduSOC/soc_pkg.sv")
python3 -c "import random, sys; random.seed($SEED); sys.stdout.buffer.write(random.randbytes($BYTES * 1024))" > image.bin
python3 "$R/6.build/imem.INIT.py" image.bin imem.INIT.vh $((BYTES * 1024)) > /dev/null
python3 "$R/6.build/imem.INIT.py" --hex image.bin imem.hex $((BYTES * 1024)) > /dev/null

use() {  # simulator, its commands: listed in SIMS and all on PATH
  local s=$1 t
  case " $SIMS " in *" $s "*) ;; *) return 1 ;; esac
  shift
  for t; do
    command -v "$t" > /dev/null && continue
    if [ $s = icarus ]; then echo "== $s: skipped, $t not found"; else
      echo "FAIL: $s: $t not found"; fails=$((fails + 1)); fi
    return 1
  done
  ran=$((ran + 1))
}

sim() {  # name, command: a pass is the PASS line and no error
  local n=$1 rc=0
  shift
  echo "== $n"
  timeout 600 "$@" > $n.out 2>&1 || rc=$?
  grep -aE '^(PASS|FAIL)|error' $n.out | head -25 || true
  if [ $rc != 0 ] || ! grep -aq '^PASS: ' $n.out || grep -aqE '%(Error|Fatal)' $n.out; then
    echo "FAIL: $n (exit $rc), see $W/$n.out"
    fails=$((fails + 1))
  fi
}

for rvc in 0 1; do
  if use janushdl jhdl; then
    sim janushdl.rvc$rvc jhdl --top tb_imem --timescale 1ns/10ps "${JHDL_FLAGS[@]}" --seed "$SEED" \
      "+incdir+$W" -gPLUS_RVC=$rvc "+SEED=$SEED" "${SRC[@]}"
  fi

  if use icarus iverilog vvp sv2v; then
    if sv2v -I "$W" "${SRC[@]}" > all.v 2> sv2v.log &&
      echo "+timescale+1ns/10ps" > timescale.cf &&
      iverilog -g2012 -c timescale.cf -P tb_imem.PLUS_RVC=$rvc -s tb_imem -o ivl$rvc.vvp all.v \
        > ivl.log 2>&1; then
      sim icarus.rvc$rvc vvp -n ivl$rvc.vvp "+SEED=$SEED"
    else
      echo "FAIL: the Icarus build, see $W/sv2v.log, $W/ivl.log"; fails=$((fails + 1))
    fi
  fi

  if use verilator verilator; then
    if verilator --cc --exe --build --prefix Vtb --timing --timescale 1ns/10ps -Wno-fatal -Wno-lint \
      -Wno-style -I"$W" -GPLUS_RVC=$rvc --top-module tb_imem -Mdir vl$rvc "${SRC[@]}" \
      "$R/5.sim/1.core/vmain.cpp" > vl.log 2>&1; then
      sim verilator.rvc$rvc ./vl$rvc/Vtb "+SEED=$SEED"
    else
      echo "FAIL: the Verilator build, see $W/vl.log"; fails=$((fails + 1))
    fi
  fi
done

[ $ran -gt 0 ] || { echo "run-imem: no simulator in SIMS on PATH"; exit 1; }
echo "run-imem: $fails failed"
[ $fails = 0 ]
PASSED=1

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
