#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Build lab 19, part 12, with Gowin EDA in batch mode (gw_sh; SUG100:
# Tcl commands). Run it in this folder:
#
#   gw_sh run-gowin.tcl
#
# It builds lab_19_12.gprj for the Tang Nano 20K (GW2AR-LV18QN88C8/I7) and
# fails when a clock misses its timing. Output: impl/pnr/lab_19_12.fs (load it
# with the Gowin Programmer or openFPGALoader); reports:
# impl/pnr/lab_19_12.rpt.txt (resources), lab_19_12_tr_content.html (timing). The
# IDE does the same: open lab_19_12.gprj, Run All.
#==========================================================================

open_project lab_19_12.gprj

set_option -top_module            lab_19_12
set_option -output_base_name      lab_19_12
set_option -verilog_std           sysv2017
# vgm_player.sv includes the music, opl3-test.INIT.vh
set_option -include_path          "[file normalize ../../0.common];[file normalize ../../../../2.rtl/1.lib/audio/opl3.CHILI]"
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
# 0, and the system clock (clk_108: opl3_pll_108's u_pll*/CLKOUT, timing.sdc)
# must be among them
set rpt [file join impl pnr lab_19_12_tr_content.html]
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
puts "run-gowin.tcl: lab_19_12 built, timing met"
