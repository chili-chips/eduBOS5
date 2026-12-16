#!/bin/bash
#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# This lab with open-source tools only (Yosys, nextpnr, Apicula), from its
# Gowin project: bash run-apicula.sh. The bitstream: build/lab_14.fs, load it
# with openFPGALoader -b tangnano20k build/lab_14.fs
#==========================================================================
cd "$(dirname "$0")"
# 108 MHz is close to what nextpnr reaches: seed 2 meets it (109.3 MHz),
# seeds 1 and 3 miss it (105.7, 103.9)
export SEED=${SEED:-2}
exec bash "$(git rev-parse --show-toplevel)/6.build/top_build.Apicula/run-apicula.sh" \
  ../1.gowin/lab_14.gprj lab_14 build
