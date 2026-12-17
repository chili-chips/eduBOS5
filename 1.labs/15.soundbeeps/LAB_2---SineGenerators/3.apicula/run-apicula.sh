#!/bin/bash
#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 15, step 2, with open-source tools only (Yosys, nextpnr, Apicula),
# from its Gowin project: bash run-apicula.sh. The bitstream:
# build/lab_15_2.fs, load it with openFPGALoader -b tangnano20k build/lab_15_2.fs
#==========================================================================
cd "$(dirname "$0")"
# 108 MHz is missed at seeds 1 to 5 (105.6 to 107.6 MHz), each worst path
# from the reset, timed as data (nextpnr#1864); seed 3 comes closest
export SEED=${SEED:-3}
exec bash "$(git rev-parse --show-toplevel)/6.build/top_build.Apicula/run-apicula.sh" \
  ../1.gowin/lab_15_2.gprj lab_15_2 build
