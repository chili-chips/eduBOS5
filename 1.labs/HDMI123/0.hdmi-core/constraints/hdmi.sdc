//==========================================================================
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// HDMI labs timing: the 27 MHz oscillator. Gowin derives the PLL's serial
// clock and the pixel clock (CLKDIV) from it, for whichever MODE is built.
//==========================================================================

create_clock -name clk_27 -period 37.037 -waveform {0 18.518} [get_ports {clk_27}]
