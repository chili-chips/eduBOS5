#!/bin/bash
#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 19, part 11, with open-source tools only (Yosys, nextpnr, Apicula),
# from its Gowin project: bash run-apicula.sh. The bitstream:
# build/lab_19_11.fs, load it with openFPGALoader -b tangnano20k
# build/lab_19_11.fs
#==========================================================================
cd "$(dirname "$0")"
export SEED=${SEED:-1}
INC="../../0.common ../../../../2.rtl/1.lib/audio/opl3.CHILI" exec bash "$(git rev-parse --show-toplevel)/6.build/top_build.Apicula/run-apicula.sh" \
  ../1.gowin/lab_19_11.gprj lab_19_11 build
