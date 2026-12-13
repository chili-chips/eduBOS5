//==========================================================================
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// CPU123 lab 13 timing: the 27 MHz oscillator. Gowin derives the PLL's
// 54 MHz clock from it (0.common/cpu123_pll.sv).
//==========================================================================

create_clock -name clk_27 -period 37.037 -waveform {0 18.518} [get_ports {clk_27}]
