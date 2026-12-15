#!/bin/bash
#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# This lab with open-source tools only (Yosys, nextpnr, Apicula), from its
# Gowin project: bash run-apicula.sh. The bitstream: build/lab_12.fs, load it
# with openFPGALoader -b tangnano20k build/lab_12.fs
#==========================================================================
cd "$(dirname "$0")"
# seeds 1 to 3 meet 108 MHz (114, 115, 119 MHz); with all three part 2
# parameters (PARAMS="OPEN_PAGE=1 LAZY_REFRESH=1 BANK_INTERLEAVE=1") only seed 3
export SEED=${SEED:-2}
exec bash "$(git rev-parse --show-toplevel)/6.build/top_build.Apicula/run-apicula.sh" \
  ../1.gowin/lab_12.gprj lab_12 build
