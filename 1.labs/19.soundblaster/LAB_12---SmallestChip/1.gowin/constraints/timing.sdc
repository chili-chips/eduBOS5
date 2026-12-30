//==========================================================================
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// Lab 19, part 12: timing. The 27 MHz oscillator and opl3_pll_108's
// system clock, 27 x 4 = 108 MHz (CLKOUT). The name is Gowin's netlist
// name: the rPLL u_pll in opl3_pll_108 u_pll; synthesis renames it
// u_pll_s1. No multicycle path: every step is one clock. BCLK is no clock
// here: a pin driven from a flop, as LRCK and DIN.
//==========================================================================

create_clock -name clk_27 -period 37.037 -waveform {0 18.518} [get_ports {clk_27}]
create_generated_clock -name clk_108 -source [get_ports {clk_27}] -master_clock clk_27 -multiply_by 4 [get_pins {u_pll/u_pll_s1/CLKOUT}]
