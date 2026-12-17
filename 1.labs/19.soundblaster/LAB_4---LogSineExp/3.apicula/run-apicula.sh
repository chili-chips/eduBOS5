#!/bin/bash
#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 19, part 4, with open-source tools only (Yosys, nextpnr, Apicula),
# from its Gowin project: bash run-apicula.sh. The bitstream:
# build/lab_19_4.fs, load it with openFPGALoader -b tangnano20k
# build/lab_19_4.fs
#==========================================================================
cd "$(dirname "$0")"
export SEED=${SEED:-1}
# control_operators (upstream's): its SVA assertion is for simulation
export SLANG_OPTS="--ignore-assertions"
INC=../../0.common exec bash "$(git rev-parse --show-toplevel)/6.build/top_build.Apicula/run-apicula.sh" \
  ../1.gowin/lab_19_4.gprj lab_19_4 build
