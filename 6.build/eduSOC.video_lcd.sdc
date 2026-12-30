// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// eduSOC video clock, the RGB LCD (make filelist VIDEO_OUT=LCD appends it
// to eduSOC.sdc, in top_build.GowinEDA/hw_build/eduSOC.sdc): the video PLL's 33.75 MHz pixel
// clock (27 MHz x 5 / 4). It meets clk_108 only in video.sv's CDC points
// (dual-clock RAMs, synchronizers): asynchronous groups. The names are
// Gowin's: video.sv's generate block g_lcd, its lcd_800x480_rgb565 u_lcd,
// fpga_pll's rPLL u_pll.
//==========================================================================

create_generated_clock -name clk_pix -source [get_ports {clk_27}] -master_clock clk_27 -multiply_by 5 -divide_by 4 [get_pins {u_video/g_lcd.u_lcd/u_pll/u_pll/CLKOUT}]
set_clock_groups -asynchronous -group [get_clocks {clk_27 clk_108}] -group [get_clocks {clk_pix}]
