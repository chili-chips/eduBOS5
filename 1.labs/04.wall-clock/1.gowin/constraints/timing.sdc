//==========================================================================
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// Lab 4, wall clock, timing: the 27 MHz oscillator and the two PLLs it
// feeds. fpga_pll's 108 MHz system clock (27 x 4); the HDMI PLL's 302.4 MHz
// serial clock (27 x 56 / 5, MODE_1280X720_RB2) and the pixel clock, a
// fifth of it (CLKDIV). The two meet only in hms_sync (a handshake): two
// asynchronous groups. The names are Gowin's netlist names: the rPLL u_pll
// in fpga_pll u_pll; in hdmi_backend u_hdmi, fpga_hdmi_pll u_pll, which holds
// the rPLL u_pll and the CLKDIV u_div. Synthesis renames each rPLL u_pll_s1.
// The serial clock's x56 / 5 is MODE_1280X720_RB2's: another MODE needs its
// own multiply and divide here.
//==========================================================================

create_clock -name clk_27 -period 37.037 -waveform {0 18.518} [get_ports {clk_27}]
create_generated_clock -name clk_108 -source [get_ports {clk_27}] -master_clock clk_27 -multiply_by 4 [get_pins {u_pll/u_pll_s1/CLKOUT}]
create_generated_clock -name clk_ser -source [get_ports {clk_27}] -master_clock clk_27 -multiply_by 56 -divide_by 5 [get_pins {u_hdmi/u_pll/u_pll_s1/CLKOUT}]
create_generated_clock -name clk_pix -source [get_pins {u_hdmi/u_pll/u_pll_s1/CLKOUT}] -master_clock clk_ser -divide_by 5 [get_pins {u_hdmi/u_pll/u_div/CLKOUT}]
set_clock_groups -asynchronous -group [get_clocks {clk_27 clk_108}] -group [get_clocks {clk_ser clk_pix}]

// the report (impl/pnr/lab_4.tr): the 10 worst paths of clock_reader, the
// path the lab's two parts are about; then the 25 worst of the design
report_timing -setup -mod_ins {u_reader} -max_paths 10 -max_common_paths 1
report_timing -setup -max_paths 25 -max_common_paths 1
