#!/bin/bash
#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 20, part 6, with open-source tools only (Yosys, nextpnr, Apicula):
# bash run-apicula.sh. Part 4's script, on this part's Gowin files
# (lab_20_6, sprites_copper.c in IMEM). The bitstream: build/lab_20_6.fs, load it with
# openFPGALoader -b tangnano20k build/lab_20_6.fs
#==========================================================================
cd "$(dirname "$0")"
exec bash ../../LAB_4---eduSOC/3.apicula/run-apicula.sh "$PWD/../1.gowin" lab_20_6 "$PWD/build"
