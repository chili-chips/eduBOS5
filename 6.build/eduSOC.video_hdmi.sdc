// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// eduSOC video clocks, HDMI (make filelist appends it to eduSOC.sdc, in
// top_build.GowinEDA/hw_build/eduSOC.sdc): the video PLL's 371.25 MHz serial clock (27 MHz x
// 55 / 4) and the pixel clock, a fifth of it (CLKDIV). They meet clk_108
// only in video.sv's CDC points (dual-clock RAMs, synchronizers):
// asynchronous groups. The names are Gowin's: video.sv's generate block
// g_hdmi, fpga_hdmi_pll's rPLL u_pll and CLKDIV u_div.
//==========================================================================

create_generated_clock -name clk_ser -source [get_ports {clk_27}] -master_clock clk_27 -multiply_by 55 -divide_by 4 [get_pins {u_video/g_hdmi.u_pll/u_pll/CLKOUT}]
create_generated_clock -name clk_pix -source [get_pins {u_video/g_hdmi.u_pll/u_pll/CLKOUT}] -master_clock clk_ser -divide_by 5 [get_pins {u_video/g_hdmi.u_pll/u_div/CLKOUT}]
set_clock_groups -asynchronous -group [get_clocks {clk_27 clk_108}] -group [get_clocks {clk_ser clk_pix}]
