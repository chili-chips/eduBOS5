#!/bin/bash
#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 15, step 1, with open-source tools only (Yosys, nextpnr, Apicula),
# from its Gowin project: bash run-apicula.sh. The bitstream:
# build/lab_15_1.fs, load it with openFPGALoader -b tangnano20k build/lab_15_1.fs
#==========================================================================
cd "$(dirname "$0")"
export SEED=${SEED:-1}
exec bash "$(git rev-parse --show-toplevel)/6.build/top_build.Apicula/run-apicula.sh" \
  ../1.gowin/lab_15_1.gprj lab_15_1 build
