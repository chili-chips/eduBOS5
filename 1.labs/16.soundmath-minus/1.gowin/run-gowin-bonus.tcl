#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 16's bonus, timing closure: build lab_16_bonus, lab 16 with the
# envelope's pipeline register. Run it in this folder:
#
#   gw_sh run-gowin-bonus.tcl
#
# Output: impl/pnr/lab_16_bonus.fs; reports impl/pnr/lab_16_bonus.rpt.txt,
# lab_16_bonus_tr_content.html. It fails when timing is missed.
#==========================================================================

set top lab_16_bonus
source run-gowin.tcl
