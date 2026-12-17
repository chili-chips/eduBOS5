#!/bin/bash
#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# This lab with open-source tools only (Yosys, nextpnr, Apicula), from its
# Gowin project: bash run-apicula.sh. The bitstream: build/lab_7.fs, load it
# with openFPGALoader -b tangnano20k build/lab_7.fs
#==========================================================================
cd "$(dirname "$0")"
# seeds 3 and 4 meet 108 MHz at 115200, 2 and 3 Mbaud; seed 4: 112.8, 122.1,
# 115.9 MHz (seeds 1 and 2 miss one rate by a few MHz)
export SEED=${SEED:-4}
exec bash "$(git rev-parse --show-toplevel)/6.build/top_build.Apicula/run-apicula.sh" \
  ../1.gowin/lab_7.gprj lab_7 build
