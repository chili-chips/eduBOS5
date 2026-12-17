#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Build lab 15, or one of its steps, with Gowin EDA in batch mode (gw_sh;
# SUG100: Tcl commands). Run it in the 1.gowin folder of the chip:
#
#   gw_sh run-gowin.tcl                  # lab 15's chip: lab_15.gprj
#   gw_sh ../../1.gowin/run-gowin.tcl    # in LAB_1, LAB_2, LAB_4: lab_15_<n>.gprj
#
# It builds the folder's .gprj, whose top has the same name, for the Tang
# Nano 20K (GW2AR-LV18QN88C8/I7) and fails when a clock misses its timing.
# Output: impl/pnr/<name>.fs (load it with the Gowin Programmer or
# openFPGALoader); reports: impl/pnr/<name>.rpt.txt (resources),
# <name>_tr_content.html (timing). The IDE does the same: open the .gprj,
# Run All.
#==========================================================================

set prj [lindex [glob -nocomplain *.gprj] 0]
if {$prj eq ""} {
   puts "run-gowin.tcl: no .gprj here; run it in a 1.gowin folder"
   exit 1
}
set name [file rootname [file tail $prj]]
open_project $prj

set_option -top_module            $name
set_option -output_base_name      $name
set_option -verilog_std           sysv2017
set_option -print_all_synthesis_warning 1
set_option -timing_driven         1
set_option -rpt_auto_place_io_info 1
set_option -bit_compress          1
# the I2S pins 54, 55, 56 are SSPI pins (loading the FPGA from a host); after
# the load they are ours
set_option -use_sspi_as_gpio      1
# i2s_master's pin flops go into the I/O blocks, at the pins
set_option -ireg_in_iob           1
set_option -oreg_in_iob           1
set_option -loading_rate          25.000 ;# MHz, bitstream load from the flash at power-up (default 2.5); above 30 MHz needs FASTRD_N low, the TangNano20K pulls it up

run all

#--- timing: the Total Negative Slack Summary has a row per clock and
# Setup or Hold: clock, type, TNS, failing endpoints. Every row must have
# 0, and the system clock (clk_108: fpga_pll's u_pll*/CLKOUT, timing.sdc)
# must be among them
set rpt [file join impl pnr ${name}_tr_content.html]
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
foreach c {clk_108} { set seen($c) 0 }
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
foreach c {clk_108} {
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
   foreach c {clk_108} {
      set j [lsearch -start $f -exact $cells $c]
      if {$j >= 0} {
         puts "Timing: $c, clock [lindex $cells [expr {$j + 1}]], Fmax [lindex $cells [expr {$j + 2}]]"
      }
   }
}
puts "run-gowin.tcl: $name built, timing met"
