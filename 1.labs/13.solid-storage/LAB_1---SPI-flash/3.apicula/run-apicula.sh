#!/bin/bash
#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# This lab with open-source tools only (Yosys, nextpnr, Apicula), from its
# Gowin project: bash run-apicula.sh. The bitstream: build/lab_13_1.fs, load it
# with openFPGALoader -b tangnano20k build/lab_13_1.fs
#==========================================================================
cd "$(dirname "$0")"
# 108 MHz is close to what nextpnr reaches (its reset-as-data paths): seed 1
# misses it (101.6 MHz), 3 meets it (112.4)
export SEED=${SEED:-3}
exec bash "$(git rev-parse --show-toplevel)/6.build/top_build.Apicula/run-apicula.sh" \
  ../1.gowin/lab_13_1.gprj lab_13_1 build
