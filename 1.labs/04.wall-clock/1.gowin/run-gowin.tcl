#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Build lab 4, the wall clock, with Gowin EDA in batch mode (gw_sh; SUG100:
# Tcl commands). Run it in this folder:
#
#   gw_sh run-gowin.tcl        part 1 of the lab
#   gw_sh run-gowin.tcl 2      part 2: top's PIPE_CHECK = 1, a pipeline
#                              stage in clock_reader
#
# It builds lab_4.gprj for the Tang Nano 20K (GW2AR-LV18QN88C8/I7) and
# fails when a clock misses its timing. Output: impl/pnr/lab_4.fs (load it
# with the Gowin Programmer or openFPGALoader); reports:
# impl/pnr/lab_4.rpt.txt (resources), lab_4.tr (timing; the same as
# lab_4_tr_content.html). The IDE does the same: open lab_4.gprj, add src
# to the include path (Project > Configuration > Synthesize), Run All.
#
# Part 2: Gowin EDA has no option to set a parameter of the top. So the
# script makes the project impl/lab_4_part2/lab_4_part2.gprj with the files of
# lab_4.gprj, but top.sv a copy, impl/top_part2.sv, with PIPE_CHECK's default 1.
# Output: impl/lab_4_part2/impl/pnr/lab_4_part2.fs, .rpt.txt, .tr.
#==========================================================================

set part [expr {[llength $argv] > 0 ? [lindex $argv 0] : 1}]
set src  [file normalize src]

if {$part == 1} {
   open_project lab_4.gprj
   set base lab_4
   set pnr  [file join impl pnr]
} elseif {$part == 2} {
   set base lab_4_part2
   set dir  [file normalize impl]
   set pnr  [file join $dir $base impl pnr]
   file mkdir $dir
   # top.sv, part 2: PIPE_CHECK's default 1
   set fh [open [file join $src top.sv] r]
   set t  [read $fh]
   close $fh
   if {[regsub {(parameter\s+bit\s+PIPE_CHECK\s*=\s*)1'b0} $t {\11'b1} t] != 1} {
      puts "run-gowin.tcl: no PIPE_CHECK = 1'b0 in [file join $src top.sv]"
      exit 2
   }
   set fh [open [file join $dir top_part2.sv] w]
   puts -nonewline $fh $t
   close $fh
   # the files of lab_4.gprj, in its order (create_project moves into $dir)
   set fh [open lab_4.gprj r]
   set g  [read $fh]
   close $fh
   set files {}
   foreach {all f} [regexp -all -inline {<File path="([^"]*)"} $g] {
      set f [file normalize $f]
      if {$f eq [file join $src top.sv]} { set f [file join $dir top_part2.sv] }
      lappend files $f
   }
   create_project -name $base -dir $dir -pn GW2AR-LV18QN88C8/I7 -device_version C -force
   foreach f $files { add_file $f }
} else {
   puts "usage: gw_sh run-gowin.tcl \[1|2\]"
   exit 2
}

set_option -top_module            top
set_option -output_base_name      $base
set_option -verilog_std           sysv2017
set_option -include_path          $src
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
set rpt [file join $pnr ${base}_tr_content.html]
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
puts "run-gowin.tcl: $base built, timing met"
