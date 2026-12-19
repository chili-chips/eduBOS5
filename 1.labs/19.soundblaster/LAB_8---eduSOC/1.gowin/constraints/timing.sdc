// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 19, part 8: eduSOC's timing (6.build/eduSOC.sdc, with the HDMI
// output's eduSOC.video_hdmi.sdc; run-gowin.sh puts them first) and the
// OPL3's: in sb_fm, the chip steps once every 4 clocks of 108 MHz (its
// clock enable ce), and every flop in it is ce-gated, so a path from one
// of its flops to another has 4 clocks (hold: 3, back to the edge before).
//==========================================================================

// Gowin 1.9.12: a * crosses levels only at the start of a pattern
// (u_sb/u_fm/u_opl3/*/*/* is an error, TA2003)
set_multicycle_path -from [get_regs {*u_fm/u_opl3/*}] -to [get_regs {*u_fm/u_opl3/*}] -setup -end 4
set_multicycle_path -from [get_regs {*u_fm/u_opl3/*}] -to [get_regs {*u_fm/u_opl3/*}] -hold -end 3
// for run-gowin.tcl: the paths it took, each with 4 clocks
report_timing -setup -from [get_regs {*u_fm/u_opl3/*}] -to [get_regs {*u_fm/u_opl3/*}] -max_paths 200 -max_common_paths 1
