//==========================================================================
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// Lab 12 timing: the 27 MHz oscillator and fpga_pll's 108 MHz system clock
// (27 x 4). The name is Gowin's netlist name: the rPLL u_pll in fpga_pll
// u_pll; synthesis renames it u_pll_s1. The SDRAM clock is no clock here:
// a pin driven from a flop, as the SDRAM's other pins; every SDRAM pin
// flop sits in its I/O block, so their delays match, and the SDRAM clock
// rises half an SDRAM period (9.3 ns) from where the others change
// (2.rtl/1.lib/sdram/sdram_ctrl.sv). The UART pin changes once in 938
// clocks.
//==========================================================================

create_clock -name clk_27 -period 37.037 -waveform {0 18.518} [get_ports {clk_27}]
create_generated_clock -name clk_108 -source [get_ports {clk_27}] -master_clock clk_27 -multiply_by 4 [get_pins {u_pll/u_pll_s1/CLKOUT}]
