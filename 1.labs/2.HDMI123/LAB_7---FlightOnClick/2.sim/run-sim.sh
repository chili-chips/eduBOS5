#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# HDMI lab 7: Verilator lint of the lab, then the bench (tb_hdmi.sv): the
# game in MODE_1280X720_RB2, S2 held: its timing at the HDMI pins.
# WAVES=1: an FST for WaveCrux. Options: 0.hdmi-core/sim/run-hdmi-sim.sh.

cd "$(dirname "$0")"
MODES=${MODES:-1} PRESS_S2=${PRESS_S2:-0} \
  exec bash ../../0.hdmi-core/sim/run-hdmi-sim.sh .. 1.gowin/src/top.sv
