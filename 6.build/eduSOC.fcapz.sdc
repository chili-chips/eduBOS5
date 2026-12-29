// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// eduSOC on-chip debug, eduSOC_fcapz_top (make filelist FCAPZ=1 appends it
// to eduSOC.sdc).
//
// clk_dbg, fCAPZ's JTAG side: clk_108 / 4 (CLKDIV), 27 MHz. The JTAG clock
// at the TCK pin, 2.7 MHz at most (fCAPZ's Gowin TAP needs clk_dbg at
// 10 x TCK or more): no fabric flop runs on it. fCAPZ takes TCK and the
// GW_JTAG outputs into clk_dbg through two flops, and GW_JTAG takes TDO from
// a clk_dbg flop that holds it between TCK's falling edges.
//
// fCAPZ crosses between clk_dbg and clk_108 through synchronizers (its
// toggles and handshake, the EIO's inputs), its dual-clock sample RAM, and
// settings that are still when the arm reaches clk_108; soc_fcapz takes
// the EIO's outputs through two flops. So the three are asynchronous groups.
// The names are Gowin's, inside eduSOC (as eduSOC.sdc's): the CLKDIV is in
// soc_fcapz, eduSOC's generate block g_fcapz.
//==========================================================================

create_generated_clock -name clk_dbg -source [get_pins {u_clk_rst_gen/u_pll/u_pll_s1/CLKOUT}] -master_clock clk_108 -divide_by 4 [get_pins {g_fcapz.u_debug/u_clk_dbg/u_div/CLKOUT}]
create_clock -name clk_tck -period 400 -waveform {0 200} [get_ports {jtag_tck}]
set_clock_groups -asynchronous -group [get_clocks {clk_tck}] -group [get_clocks {clk_dbg}] -group [get_clocks {clk_27 clk_108}]
