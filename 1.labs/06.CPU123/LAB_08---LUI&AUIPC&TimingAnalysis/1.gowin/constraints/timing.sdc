// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

create_clock -name clk_27 -period 37.037 -waveform {0 18.518} [get_ports {clk_27}]
#create_generated_clock -name genclkd -source [get_ports {clk_27}] -master_clock clk_27 -divide_by 2097152 [get_pins {clk_div_22_s0/Q}]
#create_generated_clock -name genclkd -source [get_ports {clk_27}] -master_clock clk_27 -multiply_by 2 [get_pins {clk_div_22_s0/Q}]
report_timing -setup -max_paths 2500 -max_common_paths 1
