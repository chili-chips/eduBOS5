#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# HDMI lab 1: Verilator lint of the lab, then the bench (tb_hdmi.sv): the test
# pattern in all five video modes: timing at the HDMI pins, the white frame.
# WAVES=1: an FST and its WaveCrux session, 2.sim/tb_hdmi.wavecrux.
# Options: 2.rtl/1.lib/video/hdmi/sim/run-hdmi-sim.sh.

cd "$(dirname "$0")"
MODES=${MODES:-"0 1 2 3 4"} CHECK_PATTERN=${CHECK_PATTERN:-1} SESSION=${SESSION:-hdmi} \
  exec bash ../../../../2.rtl/1.lib/video/hdmi/sim/run-hdmi-sim.sh .. 1.gowin/src/top.sv hdmi_test_pattern.sv
