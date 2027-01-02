#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Sanity, after every change (README.md, Simulation): the five core benches
# with fewer programs and vectors, in JanusHDL (the primary), Icarus (for
# learning: not the halt bench) and Verilator (the backup), the eduSOC bench
# (Verilator: the base firmware and every example; with VProc as the CPU,
# native and on the ISS: main and rtc; with FCAPZ=1: the debugger at the
# JTAG pins), the RTC and machine timer block benches and the models'
# example (0.models/example) in JanusHDL and Verilator, the lint (chip
# view) and the format check; about 50 minutes (the eduSOC bench half an
# hour). Prints one line per run, logs in work/logs/sanity/; exits 1 if
# any run fails.
#
# usage: [SEED=<n>|off] [SIMS="janushdl icarus verilator"] bash run-sanity.sh
#   SIMS  the simulators of the benches but eduSOC (default: these three)

set -u
cd "$(dirname "$0")"
R=..
LOG=work/logs/sanity
export SIMS=${SIMS:-janushdl icarus verilator}
mkdir -p $LOG
fails=0

run() {  # name, command...
  local n=$1 t0=$SECONDS r
  shift
  if "$@" > $LOG/$n.log 2>&1; then r=PASS; else r=FAIL; fails=$((fails + 1)); fi
  printf '%-14s %4d s  %s  %s\n' "$n" $((SECONDS - t0)) "$r" "$(grep -a -m1 '^SEED=' $LOG/$n.log)"
}

run power-up  bash 1.core/run-power-up.sh
run muldiv    env N_RAND=2000 IVL_RAND=100 JHDL_RAND=50 bash 1.core/run-muldiv.sh
run halt      env N_PROG=50 JHDL_PROG=3 bash 1.core/run-halt.sh
run rtos      bash 1.core/run-rtos.sh
run rvc       bash 1.core/run-rvc.sh
run soc       env SIMS=verilator bash 2.soc-rtl/run-soc.sh
run soc-native env SIMS=verilator CPU=native APPS="main rtc" bash 2.soc-rtl/run-soc.sh
run soc-iss    env SIMS=verilator CPU=iss APPS="main rtc" bash 2.soc-rtl/run-soc.sh
run soc-fcapz  env SIMS=verilator APPS=fcapz bash 2.soc-rtl/run-soc.sh
run rtc       bash 3.blocks/run-rtc.sh
run mtimer    bash 3.blocks/run-mtimer.sh
run soc-ram   bash 3.blocks/run-soc-ram.sh
run imem      bash 3.blocks/run-imem.sh
run icache    bash 3.blocks/run-icache.sh
run csr-reads bash 3.blocks/run-csr-reads.sh
run illegal-store bash 3.blocks/run-illegal-store.sh
run models    bash 0.models/example/run-example.sh
run lint      bash $R/6.build/hw_build.lint/run-lint.sh
run format    bash $R/6.build/hw_build.lint/run-format.sh --check

echo "sanity: $fails failed (logs: $PWD/$LOG)"
[ $fails = 0 ]

# -----------------------------------------------------------------------------
# Project:     eduBOS5
# Description: RISC-V CPU for teaching and FPGA SoCs
# -----------------------------------------------------------------------------
