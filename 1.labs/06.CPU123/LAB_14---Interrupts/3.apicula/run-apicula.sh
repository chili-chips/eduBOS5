#!/bin/bash
#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# This lab with open-source tools only (Yosys, nextpnr, Apicula), from its
# Gowin project: bash run-apicula.sh. The bitstream: build/cpu123_lab14.fs, load it
# with openFPGALoader -b tangnano20k build/cpu123_lab14.fs
#==========================================================================
cd "$(dirname "$0")"
exec bash "$(git rev-parse --show-toplevel)/6.build/top_build.Apicula/run-apicula.sh" \
  ../1.gowin/cpu123_lab14.gprj cpu123_lab14 build
