//==========================================================================
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// Lab 18, soundsprites: timing. The 27 MHz oscillator and fpga_pll's 108 MHz
// system clock (27 x 4). The name is Gowin's netlist name: the rPLL u_pll
// in fpga_pll u_pll; synthesis renames it u_pll_s1. BCLK is no clock here:
// a pin driven from a flop, as LRCK and DIN, which change with it, 70
// clocks before the amplifier samples them. Nor is the SDRAM clock: every
// SDRAM pin flop sits in its I/O block, as in lab 12 (sdram_ctrl.sv).
//==========================================================================

create_clock -name clk_27 -period 37.037 -waveform {0 18.518} [get_ports {clk_27}]
create_generated_clock -name clk_108 -source [get_ports {clk_27}] -master_clock clk_27 -multiply_by 4 [get_pins {u_pll/u_pll_s1/CLKOUT}]
