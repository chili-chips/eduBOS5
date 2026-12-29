#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Build lab 19, part 8 with the small OPL3 (gw_sh), after bash run-gowin.sh
# prep. Run it in this folder:
#
#   gw_sh run-gowin.tcl
#
# Part 8's script, as it is, on this folder's build/: the same options, the
# same checks (timing met, eduSOC's and the OPL3's multicycle paths). Output:
# build/lab_19_8/impl/pnr/lab_19_8.fs; reports there: lab_19_8.rpt.txt
# (resources), lab_19_8_tr_content.html (timing).
#==========================================================================

source [file join .. .. LAB_8---eduSOC 1.gowin run-gowin.tcl]
