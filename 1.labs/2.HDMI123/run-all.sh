#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Every HDMI lab's 2.sim/run-sim.sh: Verilator lint and the bench (lab 1:
# all five video modes). Prints one line per lab; exit 0 when all pass.
# Each lab's output and log: LAB_<n>---*/2.sim/output/ (run-sim.log).

cd "$(dirname "$0")"
rc=0
for s in LAB_*/2.sim/run-sim.sh; do
  lab=${s%%/*}
  log=$(mktemp)
  if bash "$s" > "$log" 2>&1; then r=PASS; else r=FAIL; rc=1; fi
  mkdir -p "$lab/2.sim/output"
  mv "$log" "$lab/2.sim/output/run-sim.log"
  echo "$r  $lab: $lab/2.sim/output/run-sim.log"
done
exit $rc
