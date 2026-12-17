//==========================================================================
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// Lab 19, part 1: timing. The 27 MHz oscillator and opl3_pll's 35 MHz
// system clock: 27 / 9 x 35 = 105 MHz, divided by 3 (CLKOUTD3). The name is
// Gowin's netlist name: the rPLL u_pll in opl3_pll u_pll; synthesis renames
// it u_pll_s1. BCLK is no clock here: a pin driven from a flop, as LRCK and
// DIN.
//==========================================================================

create_clock -name clk_27 -period 37.037 -waveform {0 18.518} [get_ports {clk_27}]
create_generated_clock -name clk_35 -source [get_ports {clk_27}] -master_clock clk_27 -multiply_by 35 -divide_by 27 [get_pins {u_pll/u_pll_s1/CLKOUTD3}]
