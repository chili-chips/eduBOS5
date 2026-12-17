#!/bin/bash
#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# This lab with open-source tools only (Yosys, nextpnr, Apicula), from its
# Gowin project: bash run-apicula.sh. The bitstream: build/lab_15.fs, load it
# with openFPGALoader -b tangnano20k build/lab_15.fs
#==========================================================================
cd "$(dirname "$0")"
# 108 MHz is close to what nextpnr reaches. With cordic_rotate, seed 4 meets
# it (114.1 MHz). A build a step before: seeds 1, 2 and 4 met it, seeds 3, 5,
# 6 and 7 missed it (97.0 to 107.8), seed 3's worst path starting at the
# reset, timed as data (nextpnr#1864)
export SEED=${SEED:-4}
exec bash "$(git rev-parse --show-toplevel)/6.build/top_build.Apicula/run-apicula.sh" \
  ../1.gowin/lab_15.gprj lab_15 build
