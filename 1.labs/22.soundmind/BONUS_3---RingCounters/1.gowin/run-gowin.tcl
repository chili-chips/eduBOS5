#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Build lab 22, bonus 3 with Gowin EDA in batch mode (gw_sh; SUG100: Tcl
# commands), after bash run-gowin.sh prep. Run it in this folder:
#
#   gw_sh run-gowin.tcl
#
# The project build/lab_22_b3 for the Tang Nano 20K (GW2AR-LV18QN88C8/I7),
# with eduSOC's options (6.build/top_build.GowinEDA/run-hwbuild.tcl) but the placer. It
# fails when a clock misses its timing, or eduSOC's multicycle paths match
# the wrong cells (check-timing.tcl). Output: build/lab_22_b3/impl/pnr/
# lab_22_b3.fs (and .bin); reports there: lab_22_b3.rpt.txt (resources),
# lab_22_b3_tr_content.html (timing).
#==========================================================================

set HERE [file normalize [pwd]]
set B    [file join $HERE build]
set fl   [file join $B filelist.f]
if {![file exists $fl] || ![file exists [file join $B imem.INIT.vh]]} {
   puts "run-gowin.tcl: no $fl or imem.INIT.vh; run 'bash run-gowin.sh prep' first"
   exit 1
}

create_project -name lab_22_b3 -dir $B -pn GW2AR-LV18QN88C8/I7 -device_version C -force

set fh [open $fl r]
foreach f [split [read $fh] "\n"] {
   set f [string trim $f]
   if {$f eq ""} { continue }
   add_file [file normalize [file join $HERE $f]]
}
close $fh
add_file [file join $B lab_22_b3.cst]
add_file [file join $B lab_22_b3.sdc]

#--- synthesis: build/ first, for its imem.INIT.vh (fir_queue.c); the font
# from sw_build
set REPO [file normalize [file join $HERE .. .. .. ..]]
set_option -top_module            lab_22_b3
set_option -output_base_name      lab_22_b3
set_option -include_path          "$B;[file join $REPO 6.build sw_build]"
set_option -verilog_std           sysv2017
set_option -print_all_synthesis_warning 1
set_option -opt_goal              timing

#--- place and route
set_option -timing_driven         1
# placer 3, not eduSOC's 4: with 4, eduSOC's UART read path misses 108 MHz here
# (99 to 101 MHz); with 3 the chip meets it
set_option -place_option          3
set_option -route_option          1
set_option -ireg_in_iob           1
set_option -oreg_in_iob           1
set_option -ioreg_in_iob          1
set_option -correct_hold_violation 1
set_option -rpt_auto_place_io_info 1

#--- dual-purpose pins: MSPI (the SPI flash) and SSPI (the HDMI DDC lines,
# the I2S pins) are user I/O
set_option -use_mspi_as_gpio      1
set_option -use_sspi_as_gpio      1

#--- bitstream
set_option -bit_format            bin
set_option -bit_compress          1
set_option -loading_rate          25.000 ;# MHz, as eduSOC
set_option -bit_incl_bsram_init   1

run all

source [file join $REPO 6.build top_build.GowinEDA check-timing.tcl]

set rpt [file join $B lab_22_b3 impl pnr lab_22_b3_tr_content.html]
check_mcp   $rpt
check_slack $rpt
puts "run-gowin.tcl: lab_22_b3 built, timing met"
