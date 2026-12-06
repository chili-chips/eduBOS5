# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause

#=======================================
# Timing Constraints file
#=======================================

# 37ns = 27MHz, which is the frequency of external XTAL oscillator
create_clock -name clk_27 -period 37.037 -waveform {0 18.518} [get_ports {clk_27}]


# external clock divider: TODO
#WARN  (CK3000) : Can't calculate clocks' relationship between: "u_clkdiv/clkdiv_inst/CLKOUT.default_gen_clk" and "pc[9]"
#create_generated_clock -name genClk  -source [get_ports {clk}] -divide_by 2 -master_clock clk -add [get_pins {pll_out}]

#create_generated_clock -name gen_memclk -source [get_pins {u_clkdiv/clkdiv_inst/CLKOUT}] -master_clock clk_27 -divide_by 1024 [get_pins {pc_9_s0/Q}]


#___End-of-File