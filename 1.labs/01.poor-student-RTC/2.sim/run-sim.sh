#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 1, poor student's RTC, in JanusHDL (Verilator the backup):
#   1. lint of the block, rtc.sv, and of its bench (Verilator -Wall)
#   2. the RTC bench (5.sim/3.blocks/tb_rtc.sv): through the CSR ports, every
#      clock against the exact time; the carries, the loads, the latch of
#      the seconds on a read of nsec (about 300 000 checks)
#
# env:  SIMS       the simulators: janushdl (default; 4-state, --strict,
#                  --xprop merge), verilator (the backup), or both:
#                  "janushdl verilator"
#       SEED       default 1: the random loads and reads; Verilator also
#                  starts the registers at random values from it (a missing
#                  reset shows)
#       WAVES      1: also tb_rtc.fst, and the WaveCrux session
#                  2.sim/tb_rtc.wavecrux for it (from the first simulator of
#                  SIMS; 1.labs/wavecrux-session.py; fst2vcd, fstminer on PATH)
#       PICS       1 (with WAVES=1): then draw the wave pictures of 0.doc from
#                  this run (draw-sim.py; Python 3 with matplotlib)
#       JHDL       default jhdl (0.36 or later)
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
PICS=${PICS:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
. "$REPO/5.sim/jhdl-flags.sh"

PKGS=("$REPO/2.rtl/3.eduSOC/soc_pkg.sv" "$REPO/6.build/csr_build/generated-files/csr_pkg.sv")
RTC=$REPO/2.rtl/1.lib/rtc.sv
BENCH=("$REPO/5.sim/5.wavecrux/rtc_view.sv" "$REPO/5.sim/3.blocks/tb_rtc.sv")

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

# Verilator config: rtc.sv takes the whole CSR struct and reads its own
# fields; the packages of eduSOC have parameters this block does not use
cat > lint.vlt <<EOF
\`verilator_config
lint_off -rule UNUSEDSIGNAL -file "$RTC" -match "*'from_csr'*"
lint_off -rule UNUSEDPARAM -file "$REPO/2.rtl/3.eduSOC/soc_pkg.sv"
lint_off -rule UNUSEDPARAM -file "$REPO/6.build/csr_build/generated-files/csr_pkg.sv"
EOF

# 1. lint, the block and its bench: any finding fails
command -v "$VERILATOR" > /dev/null || { echo "LINT FAILED: $VERILATOR not found"; exit 1; }
echo "== lint: rtc, tb_rtc"
"$VERILATOR" --lint-only -Wall --top-module rtc lint.vlt "${PKGS[@]}" "$RTC" > lint.log 2>&1 || true
"$VERILATOR" --lint-only -Wall --timing --top-module tb_rtc lint.vlt "${PKGS[@]}" "$RTC" \
  "${BENCH[@]}" >> lint.log 2>&1 || true
found=$(grep -cE '^%(Warning|Error)' lint.log || true)
if [ "$found" != 0 ]; then
  grep -E '^%(Warning|Error)' lint.log
  echo "LINT FAILED: $found finding(s), $OUT/lint.log"
  exit 1
fi
echo "clean"

# 2. the bench
rc=0
w=$WAVES  # the FST from the first simulator of SIMS
if has janushdl; then
  echo "== sim: tb_rtc, JanusHDL ${JHDL_FLAGS[*]}"
  mkdir -p janushdl
  (cd janushdl && "$JHDL" --top tb_rtc --timescale 1ns/10ps "${JHDL_FLAGS[@]}" --seed "$SEED" \
    -gWAVES="$w" "+SEED=$SEED" "${PKGS[@]}" "$RTC" "${BENCH[@]}" > sim.log 2>&1 || true)
  grep -E '^(PASS|FAIL)|rror' janushdl/sim.log | head -25 || true
  grep -q '^PASS: ' janushdl/sim.log || { echo "FAIL: $OUT/janushdl/sim.log"; rc=1; }
  [ "$w" = 1 ] && FST=$OUT/janushdl/tb_rtc.fst
  w=0
fi
if has verilator; then
  echo "== sim: tb_rtc, Verilator"
  mkdir -p verilator
  if "$VERILATOR" --binary --timing --timescale 1ns/10ps -O2 -Wno-fatal -Wno-lint -Wno-style \
    --top-module tb_rtc --x-assign unique --x-initial unique \
    $( [ "$w" = 1 ] && echo --trace-fst ) -GWAVES="$w" --Mdir verilator/obj_dir -o Vtb \
    "${PKGS[@]}" "$RTC" "${BENCH[@]}" > verilator/build.log 2>&1; then
    (cd verilator && obj_dir/Vtb +verilator+rand+reset+2 +verilator+seed+"$SEED" "+SEED=$SEED" \
      > sim.log 2>&1 || true)
    grep -E '^(PASS|FAIL)|%(Error|Fatal)' verilator/sim.log | head -25 || true
    grep -q '^PASS: ' verilator/sim.log || { echo "FAIL: $OUT/verilator/sim.log"; rc=1; }
  else
    echo "build failed: $OUT/verilator/build.log"
    rc=1
  fi
  [ "$w" = 1 ] && FST=$OUT/verilator/tb_rtc.fst
fi

if [ "$WAVES" = 1 ] && [ $rc = 0 ]; then
  python3 "$REPO/1.labs/wavecrux-session.py" rtc "$FST" "$SIM/tb_rtc.wavecrux" ||
    echo "no WaveCrux session (see above)"
  if [ "$PICS" = 1 ]; then
    python3 "$SIM/draw-sim.py" "$FST" "$LAB/0.doc"
  fi
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
