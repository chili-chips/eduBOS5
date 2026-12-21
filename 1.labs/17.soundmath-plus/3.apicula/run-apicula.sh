#!/bin/bash
#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# This lab with open-source tools only (Yosys, nextpnr, Apicula), from its
# Gowin project: bash run-apicula.sh. The bitstream: build/lab_17.fs, load it
# with openFPGALoader -b tangnano20k build/lab_17.fs
#==========================================================================
cd "$(dirname "$0")"
# Seed 1: 120.2 MHz. Seeds 1 to 10 reach 103.5 to 120.2 MHz; 3, 5, 6 and 7
# miss 108, their worst paths starting at the reset, timed as data
# (nextpnr#1864)
export SEED=${SEED:-1}
exec bash "$(git rev-parse --show-toplevel)/6.build/top_build.Apicula/run-apicula.sh" \
  ../1.gowin/lab_17.gprj lab_17 build
