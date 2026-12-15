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
# with all SDRAM pin flops in the I/O blocks, seed 1 misses 108 MHz (104 MHz),
# seeds 2 and 3 meet it (116, 114 MHz)
export SEED=${SEED:-2}
exec bash "$(git rev-parse --show-toplevel)/6.build/top_build.Apicula/run-apicula.sh" \
  ../1.gowin/lab_12.gprj lab_12 build
