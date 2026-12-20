#!/bin/bash
#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 20, part 1, with open-source tools only (Yosys, nextpnr, Apicula),
# from its Gowin project: bash run-apicula.sh. The bitstream: build/top.fs,
# load it with openFPGALoader -b tangnano20k build/top.fs
#==========================================================================
cd "$(dirname "$0")"
exec bash "$(git rev-parse --show-toplevel)/6.build/top_build.Apicula/run-apicula.sh" \
  ../1.gowin/lab_20_1.gprj top build
