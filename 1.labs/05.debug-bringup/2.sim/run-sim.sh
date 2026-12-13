#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 5, debug and bring-up, in JanusHDL (Verilator the backup): the eduSOC
# bench (5.sim/2.soc-rtl/tb_soc.sv, APP=fcapz) with FCAPZ=1. The SoC runs
# main.c; the bench is the PC at the JTAG pins (a GW_JTAG model) and checks:
#   - the IDCODE, 0x0000081B (GW2AR-18); ER1 selected (IR 0x42)
#   - the ELA (version 0x00054C41, 64 bits x 2048 samples) and the EIO
#     (0x0005494F, 5 inputs, 3 outputs)
#   - capture 1, trigger on LED1, S1 pressed through the EIO: in order, S1
#     (debounced), the CPU's stores of "[S1]" to the UART (0x2000_0104),
#     its store to the LED register (0x2000_0200, LED1's bit), then LED1;
#     the pc moves; the console gets "[S1]"
#   - capture 2, trigger on halted, halt raised through the EIO: halt, then
#     halted, then the same pc and no load or store in every sample after
#     it; no echo on the console until halt is released, then the echo
# Both captures (1: 480 samples before the trigger and 16 after it; 2: 16
# and 16) go to output/<simulator>/captures.txt.
# JanusHDL runs the short script (FCAPZ_SHORT): from 200 us on, while the
# firmware boots, the IDCODE, ER1, the cores, and capture 2 with 12 samples
# before and 4 after. The full one would take it hours: every sample read
# back is 4 JTAG scans, 88 us, and capture 1 has 497 (eduBOS5 issue #10).
#
# env:  SIMS       the simulators: janushdl (default; 4-state, --strict,
#                  --xprop merge), verilator (the backup), or both:
#                  "janushdl verilator"
#       FULL       1: the full script in JanusHDL too (hours)
#       SEED       default 1: Verilator's random register start values
#       WAVES      1: each capture as a waveform, as fCAPZ's host saves one
#                  (VCD, then FST: output/capture-<n>.fst), and its WaveCrux
#                  session, 2.sim/capture-<n>.wavecrux (from the first
#                  simulator of SIMS; vcd2fst, fst2vcd on PATH)
#       PICS       1: then draw the pictures of 0.doc from this run
#                  (draw-sim.py; Python 3 with matplotlib)
#       JHDL       default jhdl
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
REPO=$(cd ../../.. && pwd)
SIMS=${SIMS:-janushdl}
SEED=${SEED:-1}
WAVES=${WAVES:-0}
PICS=${PICS:-0}
FULL=${FULL:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"

rc=0
first=""
for s in janushdl verilator; do
  has $s || continue
  short=0
  [ $s = janushdl ] && [ "$FULL" != 1 ] && short=1
  echo "== sim: tb_soc APP=fcapz FCAPZ=1, $s, $([ $short = 1 ] && echo short || echo full) script"
  t0=$SECONDS
  WORK=$OUT/$s SIMS=$s SEED=$SEED APPS=fcapz CPU=rtl TB_PARAMS="-GFCAPZ_SHORT=$short" \
    bash "$REPO/5.sim/2.soc-rtl/run-soc.sh" \
    > "$OUT/$s.log" 2>&1 || true
  log=$OUT/$s/fcapz.fcapz.$s.log
  echo "   $((SECONDS - t0)) s"
  if [ -f "$log" ]; then
    grep -aoE '(ok  |FAIL): .*|^(PASS|FAIL).*' "$log" || true
    grep -a '^fcapz: capture ' "$log" > "$OUT/$s/captures.txt" || true
  else
    tail -20 "$OUT/$s.log"
  fi
  # the captures the run must have made: capture 2 alone in the short script
  ok=1
  [ -f "$log" ] && grep -aq '^PASS' "$log" || ok=0
  [ $short = 1 ] || grep -q "capture 1 sample 0 " "$OUT/$s/captures.txt" 2> /dev/null || ok=0
  grep -q "capture $((2 - short)) sample 0 " "$OUT/$s/captures.txt" 2> /dev/null || ok=0
  if [ $ok = 1 ]; then
    [ $short = 1 ] || [ -n "$first" ] || first=$s
  else
    echo "FAIL: $OUT/$s.log"
    rc=1
  fi
done

if [ $rc = 0 ] && [ -n "$first" ]; then
  CAP=$OUT/$first/captures.txt
  if [ "$WAVES" = 1 ]; then
    for n in 1 2; do
      python3 "$SIM/draw-sim.py" vcd "$CAP" $n "$OUT/capture-$n.vcd"
      vcd2fst "$OUT/capture-$n.vcd" "$OUT/capture-$n.fst" > /dev/null
      python3 "$REPO/1.labs/wavecrux-session.py" fcapz "$OUT/capture-$n.fst" \
        "$SIM/capture-$n.wavecrux"
    done
  fi
  if [ "$PICS" = 1 ]; then
    python3 "$SIM/draw-sim.py" probes "$REPO/6.build/eduSOC.fcapz.prob" "$LAB/0.doc/lab5-probes.png"
    python3 "$SIM/draw-sim.py" waves "$CAP" "$LAB/0.doc"
  fi
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
