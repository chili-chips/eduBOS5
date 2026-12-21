// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 19, part 10: the audio clock, on top of eduSOC's timing
// (6.build/eduSOC.sdc and eduSOC.video_hdmi.sdc; run-gowin.sh puts them
// first). It comes from another crystal than clk_27, so no edge of the two
// has a fixed distance: asynchronous. They meet only in async_fifo and in
// 2-flop synchronizers.
//
// Part 8's multicycle paths are gone: the OPL3 has a slow clock now.
//==========================================================================

create_clock -name clk_opl -period 34.921 -waveform {0 17.46} [get_ports {clk_opl}]
// The crossings: not cut, but limited to one clk_108 period. A gray pointer
// is safe only while its bits arrive less than one step apart: a longer wire
// for one bit, and two steps mix. No hold check: there is no edge to hold to
set_max_delay -from [get_clocks {clk_108}] -to [get_clocks {clk_opl}] 9.259
set_max_delay -from [get_clocks {clk_opl}] -to [get_clocks {clk_108}] 9.259
set_false_path -hold -from [get_clocks {clk_108}] -to [get_clocks {clk_opl}]
set_false_path -hold -from [get_clocks {clk_opl}] -to [get_clocks {clk_108}]

// Nothing crosses between the audio and the video
set_clock_groups -asynchronous -group [get_clocks {clk_opl}] -group [get_clocks {clk_ser clk_pix}]
