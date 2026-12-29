// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// eduSOC timing: the 27 MHz oscillator, the PLL's 108 MHz system clock, and
// the multicycle paths of eduBOS5's 3-state core.
//
// The 3-state core (EN_WAIT4REGS=1) holds the fetched instruction and
// the register file read it addresses stable for two clocks: paths from the
// IMEM fetch port and from the register file LUT RAMs get 2 cycles
// (2.rtl/2.eduBOS5/README.md; proven: 3.formal/run-mcp-formal.sh). The
// names are Gowin's, after synthesis: the fetch port is BSRAM port B (DOB)
// of u_imem, the register file RAM16SDP4 cells of u_rf. check-timing.tcl
// fails the build unless they match those paths, all in the core, and the
// DOB paths reach the instruction decode (so DOB is the fetch port, not the
// port of the data loads). The report_timing commands are its input.
// The paths are inside eduSOC. Its tops hold it in u_soc: top_sdc_cat
// (hw_build.lint/sources.sh) adds that in front.
//==========================================================================

create_clock -name clk_27 -period 37.037 -waveform {0 18.518} [get_ports {clk_27}]
create_generated_clock -name clk_108 -source [get_ports {clk_27}] -master_clock clk_27 -multiply_by 4 [get_pins {u_clk_rst_gen/u_pll/u_pll_s1/CLKOUT}]

set_multicycle_path -through [get_pins {u_cpu/u_imem/mem_mem_0_*_s/DOB*}] -setup -end 2
set_multicycle_path -through [get_pins {u_cpu/u_imem/mem_mem_0_*_s/DOB*}] -hold -end 1
set_multicycle_path -through [get_pins {u_cpu/u_cpu_0/u_rf/*rf_*/DO*}] -setup -end 2
set_multicycle_path -through [get_pins {u_cpu/u_cpu_0/u_rf/*rf_*/DO*}] -hold -end 1

report_timing -setup -through [get_pins {u_cpu/u_imem/mem_mem_0_*_s/DOB*}] -max_paths 2000 -max_common_paths 1
report_timing -setup -through [get_pins {u_cpu/u_cpu_0/u_rf/*rf_*/DO*}] -max_paths 2000 -max_common_paths 1
// the worst paths of every clock, for the record (check-timing.tcl reads the slack summary)
report_timing -setup -max_paths 25 -max_common_paths 1
