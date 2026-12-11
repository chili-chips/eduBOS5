#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Build lab 4, the wall clock, with Gowin EDA in batch mode (gw_sh; SUG100:
# Tcl commands). Run it in this folder:
#
#   gw_sh run-gowin.tcl
#
# It builds lab_4.gprj for the Tang Nano 20K (GW2AR-LV18QN88C8/I7) and
# fails when a clock misses its timing. Output: impl/pnr/lab_4.fs (load it
# with the Gowin Programmer or openFPGALoader); reports:
# impl/pnr/lab_4.rpt.txt (resources), lab_4_tr_content.html (timing). The
# IDE does the same: open lab_4.gprj, add src to the include path
# (Project > Configuration > Synthesize), Run All.
#==========================================================================

open_project lab_4.gprj

set_option -top_module            top
set_option -output_base_name      lab_4
set_option -verilog_std           sysv2017
set_option -include_path          "[file normalize src]"
set_option -print_all_synthesis_warning 1
set_option -timing_driven         1
set_option -rpt_auto_place_io_info 1
set_option -bit_compress          1
set_option -loading_rate          25.000 ;# MHz, bitstream load from the flash at power-up (default 2.5); above 30 MHz needs FASTRD_N low, the TangNano20K pulls it up

run all

#--- timing: the Total Negative Slack Summary has a row per clock and
# Setup or Hold: clock, type, TNS, failing endpoints. Every row must have
# 0, and both clocks must be among them: the system clock (fpga_pll's
# u_pll*/CLKOUT) and the pixel clock (u_div/CLKOUT)
set rpt [file join impl pnr lab_4_tr_content.html]
if {![file exists $rpt]} {
   puts "TIMING CHECK FAILED: no timing report $rpt"
   exit 3
}
set fh [open $rpt r]
set t  [read $fh]
close $fh
regsub -all {<[^>]*>} $t "\n" t
set cells {}
foreach l [split $t "\n"] {
   set l [string trim $l]
   if {$l ne ""} { lappend cells $l }
}

set i [lsearch -exact $cells "Total Negative Slack Summary:"]
if {$i < 0} {
   puts "TIMING CHECK FAILED: no Total Negative Slack Summary in $rpt"
   exit 3
}
set bad 0
foreach c {clk_108 clk_pix} { set seen($c) 0 }
for {set k [expr {$i + 5}]} {$k + 3 < [llength $cells]} {incr k 4} {
   set clk [lindex $cells $k]
   set typ [lindex $cells [expr {$k + 1}]]
   if {$typ ne "Setup" && $typ ne "Hold"} { break }
   set n [lindex $cells [expr {$k + 3}]]
   if {$n != 0} {
      puts "Timing: $clk $typ: $n failing endpoint(s)"
      incr bad
   }
   if {[info exists seen($clk)]} { set seen($clk) 1 }
}
foreach c {clk_108 clk_pix} {
   if {!$seen($c)} {
      puts "TIMING CHECK FAILED: the clock $c is not in the report"
      exit 4
   }
}
if {$bad > 0} {
   puts "TIMING CHECK FAILED: failing endpoints, see $rpt"
   exit 5
}

# Max Frequency Summary rows: number, clock, constraint, Fmax, logic levels
set f [lsearch -exact $cells "Max Frequency Summary:"]
if {$f >= 0} {
   foreach c {clk_108 clk_pix} {
      set j [lsearch -start $f -exact $cells $c]
      if {$j >= 0} {
         puts "Timing: $c, clock [lindex $cells [expr {$j + 1}]], Fmax [lindex $cells [expr {$j + 2}]]"
      }
   }
}
puts "run-gowin.tcl: lab_4 built, timing met"
