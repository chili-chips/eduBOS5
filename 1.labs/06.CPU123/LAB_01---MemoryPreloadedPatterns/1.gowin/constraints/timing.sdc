//==========================================================================
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// CPU123 lab 1 timing: the 27 MHz oscillator, the PLL's divided output
// (27 MHz / 6 / 128 = 35.156 kHz) and the clock divider's (/ 4 = 8.789
// kHz), written out so the timing report names them.
// The names are Gowin's: the rPLL rpll_inst in Gowin_rPLL u_pll, the
// CLKDIV clkdiv_inst in Gowin_CLKDIV u_clkdiv.
//==========================================================================

create_clock -name clk_27 -period 37.037 -waveform {0 18.518} [get_ports {clk_27}]
create_generated_clock -name clk_pll -source [get_ports {clk_27}] -master_clock clk_27 -divide_by 768 [get_pins {u_pll/rpll_inst/CLKOUTD}]
create_generated_clock -name clk -source [get_pins {u_pll/rpll_inst/CLKOUTD}] -master_clock clk_pll -divide_by 4 [get_pins {u_clkdiv/clkdiv_inst/CLKOUT}]
