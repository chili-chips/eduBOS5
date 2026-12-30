#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Regression, before a push (README.md, Simulation): the four core benches
# in full, the eduSOC bench, the RTC and machine timer block benches and the
# models' example (0.models/example), in JanusHDL (the primary), Icarus (for
# learning) and Verilator (the backup; the eduSOC bench: Verilator only),
# with the registers at 0 (SEED=off) and at SEEDS random seeds; the eduSOC
# bench once with VProc as the CPU (native, ISS), the screen to PNG files
# and the melody to a .wav file, TetriSaraj (a short game, LCD and HDMI),
# and with FCAPZ=1 (the debugger at the JTAG pins); the lab benches, as CI
# runs them (GPIO labs 0 to 3, RTC, HDMI, fake frame buffer, wall clock,
# debug (fCAPZ), UART, CPU123 labs 1 to 16, TetriSaraj, SPI, I2C, SDRAM,
# storage, I2S, the synth, filter and partials labs, sound and video
# sprites); the multicycle proofs (3-state, also with
# RF_SYNC_READ and with RV32M; the 2-state core must fail); riscv-formal with legal code on both
# cores, RV32I and RV32IM (needs RISCV_FORMAL, a riscv-formal clone:
# skipped, said so, without it); the lint in both views, the format check
# and LintCrux (when lintcrux is on PATH). A few hours on 16 cores.
# Prints one line per run, logs in work/logs/regression/; exits 1 if any run
# fails.
#
# usage: [SEEDS=<n>] [JOBS=<n>] [SIMS=<sims>] [RISCV_FORMAL=<clone>] bash run-regression.sh
#   SIMS   the simulators of the benches but eduSOC (default "janushdl icarus verilator")
#   SEEDS  random seeds per bench, besides SEED=off (default 2)
#   JOBS   parallel riscv-formal checks (default: all CPUs)

set -u
cd "$(dirname "$0")"
R=..
LOG=work/logs/regression
export SIMS=${SIMS:-janushdl icarus verilator}
mkdir -p $LOG
SEEDS=${SEEDS:-2}
JOBS=${JOBS:-$(nproc)}
fails=0

run() {  # name, command...
  local n=$1 t0=$SECONDS r
  shift
  if "$@" > $LOG/$n.log 2>&1; then r=PASS; else r=FAIL; fails=$((fails + 1)); fi
  printf '%-22s %5d s  %s  %s\n' "$n" $((SECONDS - t0)) "$r" "$(grep -a -m1 '^SEED=' $LOG/$n.log)"
}
fails_run() {  # name, command...: the command must fail (a known counterexample)
  local n=$1 t0=$SECONDS r
  shift
  if "$@" > $LOG/$n.log 2>&1; then
    r="FAIL (passed)"; fails=$((fails + 1))
  elif ! grep -a -q "model found for base case\|was asserted" $LOG/$n.log; then
    r="FAIL (failed without a counterexample)"; fails=$((fails + 1))
  else
    r="PASS (counterexample, as it must)"
  fi
  printf '%-22s %5d s  %s\n' "$n" $((SECONDS - t0)) "$r"
}

seeds="off"
for i in $(seq 1 "$SEEDS"); do seeds="$seeds $((RANDOM + 1))"; done
for s in $seeds; do
  run power-up.$s env SEED=$s bash 1.core/run-power-up.sh
  run muldiv.$s   env SEED=$s bash 1.core/run-muldiv.sh
  run halt.$s     env SEED=$s bash 1.core/run-halt.sh
  run rtos.$s     env SEED=$s SIMS="janushdl icarus verilator" bash 1.core/run-rtos.sh
  run soc.$s      env SEED=$s SIMS=verilator bash 2.soc-rtl/run-soc.sh
  run rtc.$s      env SEED=$s bash 3.blocks/run-rtc.sh
  run mtimer.$s   env SEED=$s SIMS="janushdl icarus verilator" bash 3.blocks/run-mtimer.sh
  run soc-ram.$s  env SEED=$s SIMS="janushdl icarus verilator" bash 3.blocks/run-soc-ram.sh
  run csr-reads.$s env SEED=$s SIMS="janushdl icarus verilator" bash 3.blocks/run-csr-reads.sh
  run models.$s   env SEED=$s bash 0.models/example/run-example.sh
done

run soc-native         env SIMS=verilator CPU=native bash 2.soc-rtl/run-soc.sh
run soc-iss            env SIMS=verilator CPU=iss bash 2.soc-rtl/run-soc.sh
run soc-video          env SIMS=verilator APPS=video PNG=2 bash 2.soc-rtl/run-soc.sh
run soc-sound          env SIMS=verilator APPS=melody WAV=1 MELODY_MS=700 bash 2.soc-rtl/run-soc.sh
run soc-tetris         env SIMS=verilator APPS=tetris PNG=2 bash 2.soc-rtl/run-soc.sh
run soc-fcapz          env SIMS=verilator APPS=fcapz bash 2.soc-rtl/run-soc.sh

for s in $R/1.labs/00.GPIO-LED-PushButton/LAB_[0-3]---*/2.sim/run-sim.sh \
         $R/1.labs/06.CPU123/LAB_0[1-9]---*/2.sim/run-sim.sh; do
  l=${s%/2.sim/run-sim.sh}
  l=${l##*/LAB_}; run "lab.$(basename "${s%%/LAB_*}" | cut -d. -f2 | cut -d- -f1).${l%%---*}" bash "$s"
done
run lab.cpu123.10     bash $R/1.labs/06.CPU123/LAB_10---Verification/3.sim/run-sim.sh
run lab.cpu123.11     bash $R/1.labs/06.CPU123/LAB_11---ISS/3.sim/run-sim.sh
for n in 12---VProc "13---CSRs&Traps" 14---Interrupts 15---Timer 16---ContextSwitch; do
  run "lab.cpu123.${n%%---*}" bash "$R/1.labs/06.CPU123/LAB_$n/2.sim/run-sim.sh"
done
run lab.hdmi          bash $R/1.labs/02.HDMI123/run-all.sh
run lab.ffb           bash $R/1.labs/03.fake-frame-buffer/2.sim/run-sim.sh
run lab.clock         bash $R/1.labs/04.wall-clock/2.sim/run-sim.sh
run lab.fcapz         bash $R/1.labs/05.debug-bringup/2.sim/run-sim.sh
run lab.uart          bash $R/1.labs/07.UART/2.sim/run-sim.sh
run lab.tetris        bash $R/1.labs/08.TetriSaraj-Bare/2.sim/run-sim.sh
run lab.rtc           bash $R/1.labs/01.poor-student-RTC/2.sim/run-sim.sh
run lab.spi           bash $R/1.labs/10.SPI_master/2.sim/run-sim.sh
run lab.i2c           bash $R/1.labs/11.I2C_master/2.sim/run-sim.sh
run lab.sdram         bash $R/1.labs/12.SDRAM/2.sim/run-sim.sh
for s in $R/1.labs/13.solid-storage/LAB_[12]---*/2.sim/run-sim.sh \
         $R/1.labs/20.videosprites/LAB_[1-9]---*/2.sim/run-sim.sh; do
  l=${s%/2.sim/run-sim.sh}
  l=${l##*/LAB_}; run "lab.$(basename "${s%%/LAB_*}" | cut -d. -f2 | cut -d- -f1).${l%%---*}" bash "$s"
done
run lab.i2s           bash $R/1.labs/14.I2S_master/2.sim/run-sim.sh
run lab.synth         bash $R/1.labs/15.soundbeeps/2.sim/run-sim.sh
run lab.filter        bash $R/1.labs/16.soundmath-minus/2.sim/run-sim.sh
run lab.additive      bash $R/1.labs/17.soundmath-plus/2.sim/run-sim.sh
run lab.soundsprites  bash $R/1.labs/18.soundsprites/2.sim/run-sim.sh

run mcp.3stg          bash $R/3.formal/run-mcp-formal.sh source 1
run mcp.3stg-rfsync   env RF_SYNC=1 bash $R/3.formal/run-mcp-formal.sh source 1
run mcp.3stg-mul      env MUL=1 bash $R/3.formal/run-mcp-formal.sh source 1
run mcp.3stg-mul17    env MUL=1 MUL17=1 bash $R/3.formal/run-mcp-formal.sh source 1
fails_run mcp.2stg    bash $R/3.formal/run-mcp-formal.sh source 0

if [ -n "${RISCV_FORMAL:-}" ]; then
  for en in 0 1; do
    run rvf.legal.$en     env LEGAL=1 bash $R/3.formal/run-riscv-formal.sh $en "$JOBS"
    run rvf.mul-legal.$en env MUL=1 LEGAL=1 bash $R/3.formal/run-riscv-formal.sh $en "$JOBS"
  done
  run rvf.rfsync-legal.1  env RF_SYNC=1 LEGAL=1 bash $R/3.formal/run-riscv-formal.sh 1 "$JOBS"
  # the divide retires 36 (3-state 37) clocks after it starts: bound 44 for the M insn checks
  M_INSN=$(printf 'insn_%s_ch0 ' mul mulh mulhsu mulhu div divu rem remu)
  for en in 0 1; do
    run rvf.m-depth44.$en env MUL=1 LEGAL=1 DEPTH=44 bash $R/3.formal/run-riscv-formal.sh $en "$JOBS" "$M_INSN"
  done
else
  echo "riscv-formal: skipped (set RISCV_FORMAL to a riscv-formal clone)"
fi

run lint.chip   bash $R/6.build/hw_build.lint/run-lint.sh
run lint.sim    env VIEW=sim bash $R/6.build/hw_build.lint/run-lint.sh
run format      bash $R/6.build/hw_build.lint/run-format.sh --check
if command -v lintcrux > /dev/null; then
  run lintcrux  bash $R/6.build/hw_build.lint/run-lintcrux.sh --fail-on-new-violations
else
  echo "lintcrux: skipped (not on PATH)"
fi

echo "regression: $fails failed (logs: $PWD/$LOG)"
[ $fails = 0 ]

# -----------------------------------------------------------------------------
# Project:     eduBOS5
# Description: RISC-V CPU for teaching and FPGA SoCs
# -----------------------------------------------------------------------------
