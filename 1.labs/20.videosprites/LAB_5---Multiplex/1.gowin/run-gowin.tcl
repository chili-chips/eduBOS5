#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Build lab 20, part 5 with Gowin EDA in batch mode, after bash
# run-gowin.sh prep. Run it in this folder:
#
#   gw_sh run-gowin.tcl
#
# Part 4's script, on this folder's build/: the same hardware, lab_20_4,
# with sprites_multiplex.c in IMEM. Output: build/lab_20_4/impl/pnr/
# lab_20_4.fs (and .bin).
#==========================================================================

source [file join [file dirname [info script]] .. .. LAB_4---eduSOC 1.gowin run-gowin.tcl]
