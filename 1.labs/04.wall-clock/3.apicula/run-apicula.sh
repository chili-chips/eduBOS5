#!/bin/bash
#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# This lab with open-source tools only (Yosys, nextpnr, Apicula), from its
# Gowin project: bash run-apicula.sh [1|2], the lab's part 1 (default) or
# part 2 (top's PIPE_CHECK=1: a pipeline stage in clock_reader). The
# bitstream: build/top.fs (part 2: build/part2/top.fs), load it with
# openFPGALoader -b tangnano20k build/top.fs
#==========================================================================
cd "$(dirname "$0")"
PART=${1:-1}
case $PART in
  1) OUT=build ;;
  2) OUT=build/part2; export PARAMS="PIPE_CHECK=1" ;;
  *) echo "usage: run-apicula.sh [1|2]"; exit 2 ;;
esac
INC=../1.gowin/src exec bash "$(git rev-parse --show-toplevel)/6.build/top_build.Apicula/run-apicula.sh" \
  ../1.gowin/lab_4.gprj top $OUT
