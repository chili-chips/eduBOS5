//==========================================================================
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// Lab 16's bonus build, lab_16_bonus: timing.sdc's clocks, one level down.
// lab_16 is the instance u_lab, so the PLL is u_lab/u_pll.
//==========================================================================

create_clock -name clk_27 -period 37.037 -waveform {0 18.518} [get_ports {clk_27}]
create_generated_clock -name clk_108 -source [get_ports {clk_27}] -master_clock clk_27 -multiply_by 4 [get_pins {u_lab/u_pll/u_pll_s1/CLKOUT}]
