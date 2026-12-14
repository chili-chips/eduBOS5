#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 9, TetriSaraj on FreeRTOS, in JanusHDL (Verilator the backup), on the
# eduSOC bench (5.sim/2.soc-rtl/tb_soc.sv), the LCD build:
#   - freertos.c: two tasks, the LED every 2 ms, a byte from the UART's
#     interrupt, the tick's and the switches' costs, the stacks used
#   - tetris_rtos.c: the game as three tasks, with lab 8's checks, unchanged
#     (lab 8's run-sim.sh, APP=tetris_rtos): JanusHDL the short game (the
#     title), Verilator the whole game
#
# env:  SIMS   janushdl (default), verilator, or both: "janushdl verilator"
#       FULL   1: the whole game in JanusHDL too (hours)
#       SEED   default 1: Verilator's random register start values
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
REPO=$(cd ../../.. && pwd)
SIMS=${SIMS:-janushdl}
SEED=${SEED:-1}
OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"

rc=0
for s in janushdl verilator; do
  case " $SIMS " in *" $s "*) ;; *) continue ;; esac
  echo "== sim: tb_soc APP=freertos, $s, the LCD"
  t0=$SECONDS
  WORK=$OUT/freertos/$s SIMS=$s SEED=$SEED APPS=freertos BUILDS=lcd CPU=rtl \
    bash "$REPO/5.sim/2.soc-rtl/run-soc.sh" > "$OUT/freertos.$s.log" 2>&1 || rc=1
  echo "   $((SECONDS - t0)) s"
  grep -aoE '(ok  |FAIL): .*|^(PASS|FAIL).*' "$OUT/freertos/$s/lcd.freertos.$s.log" || rc=1
done

APP=tetris_rtos OUT=$OUT/tetris_rtos SIMS=$SIMS SEED=$SEED FULL=${FULL:-0} \
  bash "$REPO/1.labs/08.TetriSaraj-Bare/2.sim/run-sim.sh" || rc=1

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
