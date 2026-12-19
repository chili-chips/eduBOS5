#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Build lab 19, part 8 with Gowin EDA in batch mode (gw_sh; SUG100: Tcl
# commands), after bash run-gowin.sh prep. Run it in this folder:
#
#   gw_sh run-gowin.tcl
#
# The project build/lab_19_8 for the Tang Nano 20K (GW2AR-LV18QN88C8/I7),
# with eduSOC's options (6.build/top_build.GowinEDA/run-hwbuild.tcl). It
# fails when a clock misses its timing, or eduSOC's multicycle paths match
# the wrong cells (check-timing.tcl). Output: build/lab_19_8/impl/pnr/
# lab_19_8.fs (and .bin); reports there: lab_19_8.rpt.txt (resources),
# lab_19_8_tr_content.html (timing).
#==========================================================================

set HERE [file normalize [pwd]]
set B    [file join $HERE build]
set fl   [file join $B filelist.f]
if {![file exists $fl] || ![file exists [file join $B imem.INIT.vh]]} {
   puts "run-gowin.tcl: no $fl or imem.INIT.vh; run 'bash run-gowin.sh prep' first"
   exit 1
}

create_project -name lab_19_8 -dir $B -pn GW2AR-LV18QN88C8/I7 -device_version C -force

set fh [open $fl r]
foreach f [split [read $fh] "\n"] {
   set f [string trim $f]
   if {$f eq ""} { continue }
   add_file [file normalize [file join $HERE $f]]
}
close $fh
add_file [file join $B lab_19_8.cst]
add_file [file join $B lab_19_8.sdc]

#--- synthesis: build/ first, for its imem.INIT.vh (sb_player.c); the font
# from sw_build; the OPL3's tables from 0.common
set REPO [file normalize [file join $HERE .. .. .. ..]]
set_option -top_module            lab_19_8
set_option -output_base_name      lab_19_8
set_option -include_path          "$B;[file join $REPO 6.build sw_build];[file join $REPO 1.labs 19.soundblaster 0.common]"
set_option -verilog_std           sysv2017
set_option -print_all_synthesis_warning 1
set_option -opt_goal              timing

#--- place and route
set_option -timing_driven         1
set_option -place_option          4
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

# the OPL3's multicycle paths (constraints/timing.sdc) took paths, all of
# them with 4 clocks (4 x 9.259 ns): its report_timing -from u_opl3 lists them
proc check_opl3 {rpt} {
   set cells [report_cells $rpt]
   set i -1
   for {set k 0} {$k < [llength $cells]} {incr k} {
      set c [lindex $cells $k]
      if {[string first "Report Command:report_timing -setup -from \[get_regs {*u_fm/u_opl3/*}" $c] == 0} {
         set i $k
         break
      }
   }
   if {$i < 0} {
      puts "OPL3 MCP CHECK FAILED: no report_timing -from u_opl3 in $rpt"
      exit 6
   }
   # its table, as check_mcp reads one: 9 cells a path, the relation 7th
   set n 0
   set bad 0
   for {set k [expr {$i + 10}]} {[regexp {^[0-9]+$} [lindex $cells $k]]} {incr k 9} {
      incr n
      set rel [lindex $cells [expr {$k + 6}]]
      if {$rel ne "37.037"} {
         puts "OPL3 MCP CHECK FAILED: path to [lindex $cells [expr {$k + 3}]]: relation $rel"
         incr bad
      }
   }
   if {$n == 0 || $bad > 0} {
      puts "OPL3 MCP CHECK FAILED: $n paths, $bad not 37.037 ns"
      exit 6
   }
   puts "MCP check: u_sb/u_fm/u_opl3: $n paths, all 37.037 ns"
}
set rpt [file join $B lab_19_8 impl pnr lab_19_8_tr_content.html]
check_mcp   $rpt
check_opl3  $rpt
check_slack $rpt
puts "run-gowin.tcl: lab_19_8 built, timing met"
