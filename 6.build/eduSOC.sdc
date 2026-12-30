// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// eduSOC timing: the 27 MHz oscillator and the PLL's 108 MHz system clock.
// No multicycle paths: every path, eduBOS5's 3-state core too, is 1 clock.
// check-timing.tcl reads the slack summary.
//==========================================================================

create_clock -name clk_27 -period 37.037 -waveform {0 18.518} [get_ports {clk_27}]
create_generated_clock -name clk_108 -source [get_ports {clk_27}] -master_clock clk_27 -multiply_by 4 [get_pins {u_clk_rst_gen/u_pll/u_pll_s1/CLKOUT}]

// the worst paths of every clock, for the record
report_timing -setup -max_paths 25 -max_common_paths 1
