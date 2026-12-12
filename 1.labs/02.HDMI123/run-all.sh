#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Every HDMI lab's 2.sim/run-sim.sh: Verilator lint and the bench (lab 1:
# all five video modes), in the simulators of SIMS (as there: JanusHDL by
# default, about 20 min a mode), JOBS labs at a time (default: one a CPU).
# Prints one line per lab; exit 0 when all pass. Each lab's output and log:
# LAB_<n>---*/2.sim/output/ (run-sim.log).

cd "$(dirname "$0")"
JOBS=${JOBS:-$(nproc)}
one() {  # a lab's run-sim.sh
  local s=$1 lab=${1%%/*} log r
  log=$(mktemp)
  if bash "$s" > "$log" 2>&1; then r=PASS; else r=FAIL; fi
  mkdir -p "$lab/2.sim/output"
  mv "$log" "$lab/2.sim/output/run-sim.log"
  echo "$r  $lab: $lab/2.sim/output/run-sim.log"
}
export -f one
res=$(mktemp)
printf '%s\n' LAB_*/2.sim/run-sim.sh | xargs -P "$JOBS" -I{} bash -c 'one "$1"' _ {} | tee "$res"
rc=0
grep -q '^FAIL' "$res" && rc=1
rm -f "$res"
exit $rc
